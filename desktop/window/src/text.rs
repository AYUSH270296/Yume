//! Writing. Yume's menus look as if they were written with a pen, so no two letters are quite the same.
use crate::gfx::{Gpu, Tex};
use cosmic_text::{fontdb, Attrs, Buffer, Family, FontSystem, Metrics, Shaping};
use std::collections::HashMap;
use std::sync::mpsc::Receiver;
use swash::{scale::{image::Content, Render, ScaleContext, Source, StrikeWith}, zeno::{Angle, Format, Transform, Vector}};

#[derive(Clone, Copy, Debug, Default)]
pub struct Label { pub tex: Tex, pub w: f32, pub h: f32, pub base: f32, pub pad: f32 }

struct Kept { label: Label, used: u64 }

pub struct Text { fonts: FontSystem, scale: ScaleContext, kept: HashMap<(String, u32, u32), Kept>, turn: u64, more: Option<Receiver<fontdb::Database>>, pen: Vec<u8> }

fn rand(seed: u32) -> f32 { let x = seed.wrapping_mul(2654435761) ^ (seed >> 7).wrapping_mul(0x9E3779B1); ((x ^ (x >> 15)) & 0xffff) as f32 / 65535.0 }

impl Text {
    pub fn new(pen: Vec<u8>) -> Text {
        // Yume's own letters are ready at once. The computer's other fonts take a moment and come later.
        let (tx, rx) = std::sync::mpsc::channel();
        let own = pen.clone();
        std::thread::spawn(move || { let mut db = fontdb::Database::new(); db.load_font_data(own); db.load_system_fonts(); let _ = tx.send(db); });
        Text { fonts: Self::system(&pen), scale: ScaleContext::new(), kept: HashMap::new(), turn: 0, more: Some(rx), pen }
    }
    fn system(pen: &[u8]) -> FontSystem { let mut db = fontdb::Database::new(); db.load_font_data(pen.to_vec()); FontSystem::new_with_locale_and_db("ja-JP".into(), db) }
    /// Call once for each picture of the window.
    pub fn tidy(&mut self, gpu: &mut Gpu) {
        self.turn += 1;
        if let Some(db) = self.more.as_ref().and_then(|r| r.try_recv().ok()) {
            self.fonts = FontSystem::new_with_locale_and_db("ja-JP".into(), db);
            self.more = None; self.pen = vec![];
            for (_, k) in self.kept.drain() { gpu.free(k.label.tex); }
        }
        if self.kept.len() > 400 { let t = self.turn; self.kept.retain(|_, k| { let keep = t - k.used < 120; if !keep { gpu.free(k.label.tex); } keep }); }
    }
    fn shape(&mut self, s: &str, size: f32) -> Buffer {
        let mut b = Buffer::new(&mut self.fonts, Metrics::new(size, size * 1.35));
        b.set_size(&mut self.fonts, None, None);
        b.set_text(&mut self.fonts, s, &Attrs::new().family(Family::Name("Zen Kurenaido")), Shaping::Advanced);
        b.shape_until_scroll(&mut self.fonts, false);
        b
    }
    pub fn width(&mut self, s: &str, size: f32) -> f32 { self.shape(s, size).layout_runs().map(|r| r.line_w).fold(0., f32::max) }
    /// Text that is at most `max` pixels wide, shortened with … when needed.
    pub fn fit(&mut self, gpu: &mut Gpu, s: &str, size: f32, heavy: f32, max: f32) -> Label {
        let l = self.label(gpu, s, size, heavy);
        if l.w <= max || s.chars().count() < 2 { return l; }
        let n = s.chars().count();
        let (mut lo, mut hi) = (1, n);
        while lo + 1 < hi { let m = (lo + hi) / 2; let t: String = s.chars().take(m).collect::<String>() + "…"; if self.width(&t, size) <= max { lo = m } else { hi = m } }
        let t = s.chars().take(lo).collect::<String>().trim_end().to_string() + "…";
        self.label(gpu, &t, size, heavy)
    }
    /// A line (or several, separated by \n) as a picture with white letters. `heavy` is how hard the pen was pressed.
    pub fn label(&mut self, gpu: &mut Gpu, s: &str, size: f32, heavy: f32) -> Label {
        let size = (size * 2.0).round() / 2.0;
        let key = (s.to_string(), size.to_bits(), heavy.to_bits());
        if let Some(k) = self.kept.get_mut(&key) { k.used = self.turn; return k.label; }
        let b = self.shape(s, size);
        let pad = (size * 0.25).ceil();
        let (mut w, mut h, mut base) = (0f32, 0f32, 0f32);
        for (i, r) in b.layout_runs().enumerate() { w = w.max(r.line_w); h = r.line_top + r.line_height; if i == 0 { base = r.line_y; } }
        let (tw, th) = (((w + pad * 2.0).ceil() as usize).clamp(1, 8192), ((h + pad * 2.0).ceil() as usize).clamp(1, 8192));
        let mut px = vec![0u8; tw * th * 4];
        let mut n = s.len() as u32;
        for r in b.layout_runs() {
            for g in r.glyphs {
                n = n.wrapping_add(1);
                let p = g.physical((pad, pad + r.line_y), 1.0);
                let Some(font) = self.fonts.get_font(p.cache_key.font_id) else { continue };
                let own = font.as_swash().attributes().weight().0 == 400 && g.w < size * 1.2;
                let (turn, grow) = if own { ((rand(n * 3) - 0.5) * 2.6, 0.975 + 0.055 * rand(n * 3 + 1)) } else { (0.0, 1.0) };
                let (cx, cy) = (g.w * 0.5, size * 0.3); // turned around the middle of the letter
                let t = Transform::translation(-cx, -cy).then(&Transform::scale(grow, grow)).then(&Transform::rotation(Angle::from_degrees(turn))).then(&Transform::translation(cx, cy));
                let mut scaler = self.scale.builder(font.as_swash()).size(size).hint(false).build();
                let Some(im) = Render::new(&[Source::ColorOutline(0), Source::ColorBitmap(StrikeWith::BestFit), Source::Outline]).format(Format::Alpha)
                    .offset(Vector::new(p.cache_key.x_bin.as_float(), p.cache_key.y_bin.as_float() + if own { (rand(n * 3 + 2) - 0.5) * size * 0.028 } else { 0.0 }))
                    .embolden(heavy * size * 0.021).transform(Some(t)).render(&mut scaler, p.cache_key.glyph_id) else { continue };
                let (gw, gh) = (im.placement.width as i32, im.placement.height as i32);
                for y in 0..gh { for x in 0..gw {
                    let (px_, py_) = (p.x + im.placement.left + x, p.y - im.placement.top + y);
                    if px_ < 0 || py_ < 0 || px_ >= tw as i32 || py_ >= th as i32 { continue; }
                    let o = (py_ as usize * tw + px_ as usize) * 4;
                    let c: [u8; 4] = match im.content {
                        Content::Color => { let i = ((y * gw + x) * 4) as usize; let a = im.data[i + 3] as u32; [(im.data[i] as u32 * a / 255) as u8, (im.data[i + 1] as u32 * a / 255) as u8, (im.data[i + 2] as u32 * a / 255) as u8, a as u8] }
                        _ => [im.data[(y * gw + x) as usize]; 4],
                    };
                    let k = 255 - c[3] as u32;
                    for j in 0..4 { px[o + j] = (c[j] as u32 + px[o + j] as u32 * k / 255).min(255) as u8; }
                } }
            }
        }
        let tex = gpu.texture(tw as u32, th as u32, &px, false);
        let label = Label { tex, w, h: th as f32, base: base + pad, pad };
        self.kept.insert(key, Kept { label, used: self.turn });
        label
    }
}
