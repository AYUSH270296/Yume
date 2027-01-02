//! Pictures and moving pictures from the art folder.
use crate::gfx::{Gpu, Tex};
use std::collections::{BTreeMap, HashMap};
use std::path::{Path, PathBuf};
use std::sync::{atomic::{AtomicUsize, Ordering}, mpsc::{channel, Receiver}, Arc, Condvar, Mutex};

pub struct Raw { pub w: u32, pub h: u32, pub px: Vec<u8> }

fn soak(px: &mut [u8]) { for p in px.chunks_exact_mut(4) { let a = p[3] as u32; if a < 255 { for c in &mut p[..3] { *c = ((*c as u32 * a + 127) / 255) as u8; } } } } // multiply with alpha

pub fn read(file: &Path) -> Option<Raw> {
    let mut i = image::open(file).ok()?.into_rgba8();
    let (w, h) = i.dimensions();
    soak(&mut i);
    Some(Raw { w, h, px: i.into_raw() })
}

/// Loads pictures in the background, so that the window is there at once.
pub struct Art { dir: PathBuf, have: HashMap<&'static str, (Tex, u32, u32)>, asked: HashMap<&'static str, Receiver<Option<Raw>>>, pub busy: bool, wake: Arc<dyn Fn() + Send + Sync> }

impl Art {
    pub fn new(dir: PathBuf, wake: Arc<dyn Fn() + Send + Sync>) -> Art { Art { dir, have: HashMap::new(), asked: HashMap::new(), busy: false, wake } }
    pub fn ask(&mut self, name: &'static str) {
        if self.have.contains_key(name) || self.asked.contains_key(name) { return; }
        let (tx, rx) = channel();
        let (f, wake) = (self.dir.join(name), self.wake.clone());
        std::thread::spawn(move || { let r = read(&f); if r.is_none() { eprintln!("missing picture {}", f.display()); } let _ = tx.send(r); wake(); });
        self.asked.insert(name, rx);
    }
    /// The picture, or nothing while it is still being read.
    pub fn get(&mut self, gpu: &mut Gpu, name: &'static str) -> Option<(Tex, f32, f32)> {
        if let Some(h) = self.have.get(name) { return (h.0 != 0).then_some((h.0, h.1 as f32, h.2 as f32)); }
        self.ask(name);
        let r = match self.asked[name].try_recv() { Ok(r) => r, Err(_) => { self.busy = true; return None } };
        self.asked.remove(name);
        let (t, w, h) = r.map_or((0, 0, 0), |r| (gpu.texture(r.w, r.h, &r.px, true), r.w, r.h));
        self.have.insert(name, (t, w, h));
        (t != 0).then_some((t, w as f32, h as f32))
    }
    pub fn replace(&mut self, gpu: &mut Gpu, name: &'static str, r: Raw) {
        let t = gpu.texture(r.w, r.h, &r.px, true);
        if let Some(o) = self.have.insert(name, (t, r.w, r.h)) { gpu.free(o.0); }
    }
    pub fn folder(&self) -> &Path { &self.dir }
}

// A moving picture: a small header, then one WebP picture after another.
struct Pack { data: Vec<u8>, at: Vec<(usize, usize)>, w: u32, h: u32 }
impl Pack {
    fn open(file: &Path) -> Option<Pack> {
        let data = std::fs::read(file).ok()?;
        let n = |i: usize| data.get(i..i + 4).map(|b| u32::from_le_bytes(b.try_into().unwrap()) as usize);
        if data.get(..4)? != b"YUM1" { return None; }
        let (w, h, count) = (n(4)?, n(8)?, n(12)?);
        let mut pos = 16 + count * 4;
        let mut at = vec![];
        for i in 0..count { let len = n(16 + i * 4)?; at.push((pos, len)); pos += len; }
        (pos <= data.len()).then_some(Pack { data, at, w: w as u32, h: h as u32 })
    }
    fn frame(&self, i: usize) -> Option<Vec<u8>> {
        let (p, l) = *self.at.get(i)?;
        let mut d = image_webp::WebPDecoder::new(std::io::Cursor::new(&self.data[p..p + l])).ok()?;
        let n = d.output_buffer_size()?;
        let mut b = vec![0; n];
        d.read_image(&mut b).ok()?;
        if !d.has_alpha() { b = b.chunks_exact(3).flat_map(|c| [c[0], c[1], c[2], 255]).collect(); }
        soak(&mut b);
        Some(b)
    }
}

struct Shared { ready: Mutex<BTreeMap<usize, Vec<u8>>>, room: Condvar, from: AtomicUsize, stop: AtomicUsize }

/// Plays a pack. Two helpers unpack the pictures ahead of time, so the window never waits for them.
pub struct Clip { count: usize, tex: Tex, shown: Option<usize>, s: Arc<Shared> }

const AHEAD: usize = 20;

impl Clip {
    pub fn open(file: &Path, gpu: &mut Gpu, first: usize, wake: Arc<dyn Fn() + Send + Sync>) -> Option<Clip> {
        let p = Arc::new(Pack::open(file)?);
        let first = first.min(p.at.len().saturating_sub(1));
        let s = Arc::new(Shared { ready: Mutex::new(BTreeMap::new()), room: Condvar::new(), from: AtomicUsize::new(first), stop: AtomicUsize::new(0) });
        let next = Arc::new(AtomicUsize::new(first));
        for _ in 0..2 {
            let (p, s, next, wake) = (p.clone(), s.clone(), next.clone(), wake.clone());
            std::thread::spawn(move || loop {
                let i = next.fetch_add(1, Ordering::SeqCst);
                if i >= p.at.len() { return; }
                let mut m = s.ready.lock().unwrap();
                while i > s.from.load(Ordering::SeqCst) + AHEAD && s.stop.load(Ordering::SeqCst) == 0 { m = s.room.wait(m).unwrap(); }
                drop(m);
                if s.stop.load(Ordering::SeqCst) != 0 { return; }
                if i + 1 < s.from.load(Ordering::SeqCst) { continue; } // too late for this one
                if let Some(f) = p.frame(i) { s.ready.lock().unwrap().insert(i, f); }
                if i == first { wake(); }
            });
        }
        Some(Clip { count: p.at.len(), tex: gpu.texture(p.w, p.h, &[], false), shown: None, s })
    }
    /// The picture for this moment; the one before it while the right one is not ready.
    pub fn at(&mut self, gpu: &mut Gpu, i: usize) -> Option<Tex> {
        let i = i.min(self.count - 1);
        if self.shown != Some(i) {
            let mut m = self.s.ready.lock().unwrap();
            let best = m.range(..=i).next_back().map(|(k, _)| *k);
            if let Some(k) = best { if self.shown.is_none_or(|s| k > s) { gpu.update(self.tex, &m[&k]); self.shown = Some(k); } }
            m.retain(|k, _| *k > i || *k + 1 > self.count - 1 && *k > self.shown.unwrap_or(0));
            self.s.from.store(i, Ordering::SeqCst);
            self.s.room.notify_all();
        }
        self.shown.map(|_| self.tex)
    }
    /// The same, for a few pictures that are shown again and again.
    pub fn loops(&mut self, gpu: &mut Gpu, i: usize) -> Option<Tex> {
        if self.shown != Some(i) {
            let m = self.s.ready.lock().unwrap();
            if let Some(f) = m.get(&i) { gpu.update(self.tex, f); self.shown = Some(i); }
            if self.s.from.load(Ordering::SeqCst) < AHEAD { self.s.from.store(AHEAD, Ordering::SeqCst); self.s.room.notify_all(); }
        }
        self.shown.map(|_| self.tex)
    }
    pub fn ready(&self) -> bool { self.shown.is_some() || !self.s.ready.lock().unwrap().is_empty() }
    pub fn close(self, gpu: &mut Gpu) { self.s.stop.store(1, Ordering::SeqCst); self.s.room.notify_all(); gpu.free(self.tex); }
}
impl Drop for Clip { fn drop(&mut self) { self.s.stop.store(1, Ordering::SeqCst); self.s.room.notify_all(); } }
