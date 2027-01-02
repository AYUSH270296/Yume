//! What happens: playing, screens, keys and messages. How it looks is in draw.rs.
use crate::{art::{Art, Clip}, gfx::{Gpu, Tex}, keys, menu::{self, Menu}, mpv::{Event, Mpv, Value}, shows, system::{self, Awake, Places}, text::Text};
use serde_json::{json, Value as Json};
use std::ffi::c_void;
use std::path::PathBuf;
use std::process::Child;
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};
use winit::{application::ApplicationHandler, dpi::{LogicalSize, PhysicalPosition, PhysicalSize}, event::{ElementState, Ime, MouseScrollDelta, WindowEvent}, event_loop::{ActiveEventLoop, ControlFlow, EventLoopProxy}, keyboard::{Key, ModifiersState, NamedKey}, window::{Fullscreen, Icon, Window, WindowAttributes, WindowId, WindowLevel}};

#[derive(Debug, Clone, Copy)]
pub enum Wake { Events, Frame, Art }
pub static WAKE: OnceLock<EventLoopProxy<Wake>> = OnceLock::new();
fn wake(w: Wake) { if let Some(p) = WAKE.get() { let _ = p.send_event(w); } }
unsafe extern "C" fn on_events(_: *mut c_void) { wake(Wake::Events) }
unsafe extern "C" fn on_frame(_: *mut c_void) { wake(Wake::Frame) }

pub const ACTIONS: [(&str, &str); 4] = [("Open a video", "open"), ("Live TV and channels", "channels"), ("YouTube or web link", "link"), ("Subtitles and settings", "menu")];

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Screen { None, Start, Loading, Show }
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Act { Begin, End, Leave }
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum After { Nothing, Next, Close, Quit }
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Welcome { Bow, Over }

pub struct Guest { pub clip: Option<Clip>, pub since: Instant, pub words: Option<&'static str> } // no words: the one who winks
pub struct Side { pub name: String, pub over: bool }

/// Numbers about the picture, kept up to date by the engine.
#[derive(Default, Clone, Debug)]
pub struct Shape { pub w: f64, pub h: f64, pub ml: f64, pub mr: f64, pub mt: f64, pub mb: f64, pub pan: f64 }

pub struct App {
    pub places: Places, pub window: Option<Window>, pub gpu: Option<Gpu>, pub mpv: Option<Mpv>, pub art: Option<Art>, pub text: Option<Text>,
    core: Option<Child>, pub trouble: Option<String>, pub born: Instant, pub scale: f32, mods: ModifiersState, pub mouse: (f32, f32), awake: Awake,
    // the picture
    pace: (u32, f32), drawn: Instant, pub weak: bool, pub layers: [Tex; 3], pub hues: Tex, pub canvas: Tex, pub canvas_size: (u32, u32), pub small: Tex, pub soft: Tex, pub fresh: bool, pub shape: Shape, pub codec: String, pub room: bool, pub tube: [f32; 4], zoomed: bool, pub strain: u32, drops: f64, bad: u32, frame_mode: String, dirty: bool,
    // screens
    pub idle: bool, pub loading: bool, pub hold: bool, pub waiting: bool, pub act: Option<(Act, Instant, After)>, pub sel: usize, pub welcome: Welcome, files_given: bool, settled_in: bool, pub lift: [f32; 4], pub clacked: bool, clack: bool, pub scene_at: Option<Instant>, pub skipped: Option<Instant>, pub master: Option<Clip>,
    pub menu: Option<Menu>, trail: Vec<String>, chose: Option<(String, Instant)>, pub menu_at: Instant, pub menu_gone: Instant, pub still_at: Instant,
    pub period: bool, theme: String, cheeky: bool, guests: bool, pub guest: Option<Guest>, guest_due: Option<(Instant, Option<&'static str>)>, greeted: String, group: String, now: String, at: (f64, f64),
    pub sides: [Side; 2], pub sides_until: Instant, pub controls: bool,
    pub toast: Option<(String, Instant, Instant)>, pub note: String, pub fetch: String, load_at: Option<Instant>, title: String,
    we_paused: bool, resume: bool, at_top: bool, eof: bool, paused: bool, level: String,
    full: bool, cursor_at: Instant, cursor_on: bool, check_at: Instant, files: Vec<String>, saved: Json, quitting: bool, wheel: f32, shots: Vec<(f32, PathBuf)>, last_osc: bool, focused: bool, pressed: bool,
}

/// A value inside a list of options: its length keeps commas and equal signs in it harmless.
fn list(s: &str) -> String { format!("%{}%{s}", s.len()) }
fn soon(ms: u64) -> Instant { Instant::now() + Duration::from_millis(ms) }

impl App {
    pub fn new() -> App {
        let places = system::places();
        let set: Json = std::fs::read(places.data.join("settings.json")).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
        let saved: Json = std::fs::read(places.data.join("window.json")).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or(json!({}));
        let text = |k: &str, d: &str| set[k].as_str().filter(|s| !s.is_empty()).unwrap_or(d).to_string();
        let flag = |k: &str, d: bool| set[k].as_bool().unwrap_or(d);
        let now = Instant::now();
        let shots = std::env::var("YUME_SHOTS").unwrap_or_default().split(',').filter_map(|s| { let (t, f) = s.split_once('=')?; Some((t.parse().ok()?, PathBuf::from(f))) }).collect();
        App {
            places, window: None, gpu: None, mpv: None, art: None, text: None, core: None, trouble: None, born: now, scale: 1., mods: ModifiersState::empty(), mouse: (-1., -1.), awake: Awake::default(),
            pace: (0, 0.), drawn: now, weak: false, layers: [0; 3], hues: 0, canvas: 0, canvas_size: (0, 0), small: 0, soft: 0, fresh: false, shape: Shape::default(), codec: String::new(), room: false, tube: [0.; 4], zoomed: false, strain: 0, drops: 0., bad: 0, frame_mode: text("Frame", "auto"), dirty: true,
            idle: true, loading: false, hold: false, waiting: false, act: None, sel: 0, welcome: Welcome::Bow, files_given: false, settled_in: false, lift: [0.; 4], clacked: false, clack: !flag("Quiet", false), scene_at: None, skipped: None, master: None, menu: None, trail: vec![], chose: None, menu_at: now, menu_gone: now, still_at: soon(90_000),
            period: text("Theme", "auto") == "rakugo", theme: text("Theme", "auto"), cheeky: flag("Cheeky", true), guests: flag("Guests", true), guest: None, guest_due: None, greeted: String::new(), group: String::new(), now: String::new(), at: (1., 1.),
            sides: [Side { name: String::new(), over: false }, Side { name: String::new(), over: false }], sides_until: now, controls: false,
            toast: None, note: String::new(), fetch: String::new(), load_at: None, title: String::new(), we_paused: false, resume: false, at_top: flag("Top", false), eof: false, paused: false, level: String::new(),
            full: false, cursor_at: soon(2000), cursor_on: true, check_at: soon(5000), files: std::env::args().skip(1).collect(), saved, quitting: false, wheel: 0., shots, last_osc: true, focused: true, pressed: false,
        }
    }
    pub fn say(&self, args: &[&str]) { if let Some(m) = &self.mpv { let mut a = vec!["script-message", "yume"]; a.extend(args); m.command(&a); } }
    pub fn mpv(&self, args: &[&str]) { if let Some(m) = &self.mpv { m.command(args); } }
    fn set(&self, k: &str, v: &str) { if let Some(m) = &self.mpv { m.set(k, v); } }
    fn ask(&self, what: u64, names: &[&str]) { if let Some(m) = &self.mpv { m.ask(what, names); } }

    pub fn screen(&self) -> Screen {
        if self.act.is_some() { return Screen::Show; }
        if self.loading || (self.hold && !self.waiting) || (self.idle && self.files_given && self.born.elapsed().as_secs_f32() < 1.5) { return Screen::Loading; }
        if self.idle { Screen::Start } else { Screen::None }
    }

    // ---------- starting
    fn start(&mut self, el: &ActiveEventLoop) -> Result<(), String> {
        let n = |k: &str| self.saved[k].as_f64();
        let screen = el.primary_monitor().or_else(|| el.available_monitors().next());
        let mut a = WindowAttributes::default().with_title("Yume").with_min_inner_size(LogicalSize::new(480., 320.)).with_visible(false);
        // Large from the start, in the middle of the screen; later as it was left.
        if let Some(m) = &screen {
            let (ms, mp, f) = (m.size(), m.position(), m.scale_factor());
            let (mut w, mut h) = (ms.width as f64 * 0.88, ms.height as f64 * 0.84);
            if w / h > 1.85 { w = h * 1.7778 }
            if let (Some(sw), Some(sh)) = (n("w"), n("h")) { w = (sw * f).clamp(480., ms.width as f64); h = (sh * f).clamp(320., ms.height as f64); }
            let (mut x, mut y) = (mp.x as f64 + (ms.width as f64 - w) / 2., mp.y as f64 + (ms.height as f64 - h) * 0.42);
            if let (Some(sx), Some(sy)) = (n("x"), n("y")) { if el.available_monitors().any(|m| { let (p, s) = (m.position(), m.size()); sx > p.x as f64 - 50. && sy > p.y as f64 - 50. && sx < p.x as f64 + s.width as f64 - 200. && sy < p.y as f64 + s.height as f64 - 100. }) { x = sx; y = sy; } }
            a = a.with_inner_size(PhysicalSize::new(w as u32, h as u32)).with_position(PhysicalPosition::new(x as i32, y as i32));
        } else { a = a.with_inner_size(LogicalSize::new(1280., 800.)); }
        if self.saved["max"].as_bool() == Some(true) { a = a.with_maximized(true); }
        if let Some(r) = crate::art::read(&self.places.art.join("icon.png")) { a = a.with_window_icon(Icon::from_rgba(r.px, r.w, r.h).ok()); }
        let (gpu, window) = Gpu::new(el, a)?;
        self.scale = window.scale_factor() as f32;
        self.text = Some(Text::new(std::fs::read(self.places.art.join("pen.ttf")).map_err(|_| "Some of Yume's files are missing. Please install Yume again.".to_string())?));
        let mut art = Art::new(self.places.art.clone(), Arc::new(|| wake(Wake::Art)));
        for n in ["garden.jpg", "mask.png", "stall.webp", "plaques.webp", "yume.webp", "seal.webp", "stroke.webp", "bubble.webp"] { art.ask(n); }
        self.art = Some(art);
        self.weak = gpu.weak && std::env::var("YUME_RICH").is_err();
        if self.weak { self.strain = 2; }
        self.gpu = Some(gpu);
        self.window = Some(window);
        self.files_given = !self.files.is_empty();
        self.start_player()?;
        if self.files_given { self.welcome = Welcome::Over; }
        self.load_master();
        let w = self.window.as_ref().unwrap();
        w.set_visible(true);
        w.set_ime_allowed(false);
        w.request_redraw();
        Ok(())
    }
    fn load_master(&mut self) {
        let (Some(g), Some(a)) = (self.gpu.as_mut(), self.art.as_ref()) else { return };
        if let Some(m) = self.master.take() { m.close(g); }
        let w: Arc<dyn Fn() + Send + Sync> = Arc::new(|| wake(Wake::Art));
        self.master = Clip::open(&a.folder().join("master.pack"), g, if self.welcome == Welcome::Bow { 0 } else { usize::MAX }, w);
    }
    fn start_player(&mut self) -> Result<(), String> {
        let conf = self.places.data.join("player");
        let _ = std::fs::remove_file(conf.join("scripts/yume.lua")); // from Yume 1
        let ok = std::fs::create_dir_all(conf.join("scripts")).and_then(|_| {
            std::fs::write(conf.join("mpv.conf"), include_str!("../../assets/mpv.conf"))?;
            std::fs::write(conf.join("input.conf"), include_str!("../../assets/input.conf"))?;
            std::fs::write(conf.join("scripts/bars.lua"), include_str!("../../assets/bars.lua"))?;
            std::fs::write(conf.join("scripts/autocrop.lua"), include_str!("../../assets/autocrop.lua"))?;
            std::fs::OpenOptions::new().create(true).append(true).open(conf.join("user.conf")).map(|_| ())
        });
        ok.map_err(|e| format!("Yume could not write its settings to {}: {e}", conf.display()))?;
        for d in [std::env::var_os("LOCALAPPDATA").map(|d| PathBuf::from(d).join("mpv")), std::env::var_os("HOME").map(|d| PathBuf::from(d).join(".local/state/mpv"))].into_iter().flatten() { // where Yume 1 kept the list
            if !conf.join("watch_history.jsonl").exists() { let _ = std::fs::copy(d.join("watch_history.jsonl"), conf.join("watch_history.jsonl")); }
        }
        let pipe = system::pipe_name();
        let exe = if cfg!(windows) { ".exe" } else { "" };
        let tools = self.places.data.join("tools");
        let p = |p: PathBuf| p.to_string_lossy().into_owned();
        let mut o: Vec<(String, String)> = [
            ("config", "yes"), ("config-dir", &p(conf.clone())), ("watch-later-dir", &p(conf.join("watch_later"))), ("watch-history-path", &p(conf.join("watch_history.jsonl"))), ("input-ipc-server", &pipe), ("terminal", "no"), ("vo", "libmpv"), ("osc", "yes"), ("idle", "yes"), ("input-default-bindings", "yes"), ("input-vo-keyboard", "yes"), ("load-scripts", "yes"), ("ytdl", "yes"),
            ("video-timing-offset", "0"), ("background", "none"), ("background-color", "#00000000"), ("stop-playback-on-init-failure", "no"), ("resume-playback", "yes"),
            ("script-opts", &format!("ytdl_hook-ytdl_path={},yume-trim={}", list(&p(tools.join(format!("yt-dlp{exe}")))), if self.trims() { "yes" } else { "no" })),
            ("ytdl-raw-options", &format!("js-runtimes={}", list(&format!("deno:{}", p(tools.join(format!("deno{exe}"))))))), ("ytdl-format", "bestvideo[height<=1080]+bestaudio/best"),
        ].iter().map(|(a, b)| (a.to_string(), b.to_string())).collect();
        if let Some(f) = if cfg!(windows) { Some("Segoe UI Semibold") } else if cfg!(target_os = "macos") { Some("Avenir Next Demi Bold") } else { None } { o.push(("sub-font".into(), f.into())); o.push(("osd-font".into(), f.into())); }
        if cfg!(windows) { o.push(("media-controls".into(), "yes".into())); }
        if !cfg!(target_os = "linux") { o.push(("input-media-keys".into(), "yes".into())); }
        if std::env::var("YUME_LOG").is_ok() { o.push(("log-file".into(), p(self.places.data.join("player.log")))); o.push(("msg-level".into(), "all=v".into())); }
        for x in std::env::var("YUME_OPTIONS").unwrap_or_default().split(';') { if let Some((a, b)) = x.split_once('=') { o.push((a.into(), b.into())); } }
        let mut m = Mpv::new(&self.places.player, &o).map_err(|e| format!("The player engine is missing or damaged. Please install Yume again.\n\n{e}"))?;
        m.on_wakeup(on_events, std::ptr::null_mut());
        for (n, f) in [("idle-active", 3), ("pause", 3), ("eof-reached", 3), ("fullscreen", 3), ("ontop", 3), ("dwidth", 5), ("dheight", 5), ("panscan", 5), ("playlist-pos-1", 5), ("playlist-count", 5), ("osd-dimensions/ml", 5), ("osd-dimensions/mr", 5), ("osd-dimensions/mt", 5), ("osd-dimensions/mb", 5), ("media-title", 1), ("current-tracks/sub/codec", 1)] { m.observe(n, f); }
        self.gpu.as_ref().unwrap().player(&mut m, on_frame, std::ptr::null_mut())?;
        self.mpv = Some(m);
        self.place_subs();
        match system::start_core(&self.places.core, &pipe) { Ok(c) => self.core = Some(c), Err(e) => self.toast(&format!("Subtitles and channels did not start: {e}"), 15) }
        for (i, f) in std::mem::take(&mut self.files).iter().enumerate() { let f = std::fs::canonicalize(f).ok().filter(|_| !cfg!(windows)).map(p).unwrap_or(f.clone()); self.mpv(&["loadfile", &f, if i == 0 { "replace" } else { "append" }]); }
        Ok(())
    }
    fn trims(&self) -> bool { std::fs::read(self.places.data.join("settings.json")).ok().and_then(|b| serde_json::from_slice::<Json>(&b).ok()).and_then(|s| s["Trim"].as_bool()).unwrap_or(true) }

    // ---------- pausing for a screen or for subtitles
    fn update_pause(&mut self) {
        let want = !self.idle && (self.hold || matches!(self.act, Some((Act::Begin | Act::Leave, ..))));
        if want && !self.we_paused { self.resume = !self.paused; self.we_paused = true; self.set("pause", "yes"); }
        else if !want && self.we_paused { self.we_paused = false; if self.resume { self.set("pause", "no"); } }
    }
    /// Call after anything changed that decides what is on screen.
    pub fn refresh(&mut self) {
        self.update_pause();
        let s = self.screen();
        if s != Screen::Start { if let (Some(m), Some(g)) = (self.master.take(), self.gpu.as_mut()) { m.close(g); } self.scene_at = None; }
        else if self.master.is_none() { self.welcome = Welcome::Over; self.skipped = Some(self.born); self.load_master(); self.still_at = soon(90_000); }
        let osc = s == Screen::None;
        if osc != self.last_osc { self.last_osc = osc; self.mpv(&["script-message", "osc-visibility", if osc { "auto" } else { "never" }, "no-osd"]); }
        self.update_room();
        self.awake.set(!self.idle && !self.paused && !self.loading);
        self.dirty = true;
    }
    /// Everything that hints at what is playing: file, folder, channel and group.
    fn names(&self, a: &[String]) -> String {
        let s = |i: usize| a.get(i).map_or("", |s| s.as_str());
        let p = if s(0).contains("://") { s(0).to_string() } else { s(0).rsplit(['/', '\\']).take(2).collect::<Vec<&str>>().join(" ") };
        format!("{p} {} {} {}", s(1), s(2), self.group)
    }
    fn pick_theme(&mut self, name: Option<&str>) { self.period = self.theme == "rakugo" || (self.theme == "auto" && name.is_some_and(shows::period)); }
    fn stop_guest(&mut self) { self.guest_due = None; if let (Some(g), Some(gpu)) = (self.guest.take(), self.gpu.as_mut()) { if let Some(c) = g.clip { c.close(gpu); } self.place_subs(); } }
    fn greet(&mut self, all: &str, long: bool) {
        let (key, words) = match shows::greeting(all) {
            Some((i, w)) => (format!("{}{i}", self.group), w),
            None => (self.group.clone(), if long { "Movie night!\nTea and snacks ready?" } else { "Good evening!\nEnjoy your show." }),
        };
        if !self.group.is_empty() && self.greeted == key { return; } // no repeats while switching channels
        self.greeted = key;
        self.guest_due = Some((soon(1000), Some(words)));
    }
    pub fn end_act(&mut self) {
        let Some((_, _, after)) = self.act.take() else { return };
        match after { After::Nothing => {} After::Next => self.next_one(), After::Close => self.close_video(), After::Quit => self.quit_now() }
        self.refresh();
    }
    fn next_one(&self) { if self.at.0 < self.at.1 { self.mpv(&["playlist-next"]); } }
    fn close_video(&self) { self.forget_end(); self.mpv(&["stop"]); }
    fn forget_end(&self) { if self.eof { self.set("save-position-on-quit", "no"); self.mpv(&["delete-watch-later-config"]); } } // finished videos start from the beginning next time
    fn quit_now(&mut self) { self.forget_end(); self.quitting = true; self.mpv(&["quit"]); }
    fn leave(&mut self, quit: bool) {
        if matches!(self.act, Some((Act::Leave, ..))) || self.idle || self.eof || self.loading || !self.period { self.act = None; if quit { self.quit_now() } else { self.close_video() } return; }
        self.stop_guest();
        self.menu = None;
        self.act = Some((Act::Leave, Instant::now(), if quit { After::Quit } else { After::Close }));
        self.refresh();
    }

    // ---------- around the picture
    fn place_subs(&mut self) {
        let top = self.at_top || self.guest.is_some(); // she must never stand in front of a line
        self.set("sub-align-y", if top { "top" } else { "bottom" });
        self.set("sub-margin-y", if top { "34" } else { "40" });
        // A line that is already there keeps its place until its size changes.
        let size = if self.room { 0.74 } else { 1. } - if top { 0.03 } else { 0. };
        self.set("sub-scale", &format!("{size:.2}"));
    }
    pub fn room_rect(&self) -> [f32; 4] { // where the 16:9 picture of the room goes: it always fills the window
        let (w, h) = self.size();
        let k = (w / 16.).max(h / 9.);
        let (rw, rh) = (16. * k, 9. * k);
        [(w - rw) / 2., if rh > h { 0. } else { (h - rh) / 2. }, rw, rh]
    }
    pub const GLASS: [f32; 4] = [0.232, 0.055, 0.712, 0.695];
    fn update_room(&mut self) {
        let (w, h) = self.size();
        let s = if self.shape.h > 0. { self.shape.w / self.shape.h } else { 0. };
        let pictures = ["hdmv_pgs_subtitle", "dvd_subtitle", "dvb_subtitle"].contains(&self.codec.as_str());
        let want = s > 1.15 && s < 1.52 && // 1.5: copies of DVDs without a mark for their shape
             w / h > 1.45 && w / h < 2.1 && h >= 360. && !self.idle && (self.frame_mode == "auto" || self.frame_mode == "room") && !self.zoomed && !pictures && (self.strain == 0 || self.weak && self.frame_mode == "room");
        if want {
            let r = self.room_rect();
            let g = Self::GLASS;
            let px = [r[0] + g[0] * r[2], r[1] + g[1] * r[3], r[0] + g[2] * r[2], r[1] + g[3] * r[3]];
            // The glass is 4:3. A picture that is a little wider or taller goes on behind the cabinet.
            let (gw, gh) = (px[2] - px[0], px[3] - px[1]);
            let (vw, vh) = if s as f32 > gw / gh { (gh * s as f32, gh) } else { (gw, gw / s as f32) };
            let (cx, cy) = ((px[0] + px[2]) / 2., (px[1] + px[3]) / 2.);
            self.tube = [(cx - vw / 2.).max(0.), (cy - vh / 2.).max(0.), (cx + vw / 2.).min(w), (cy + vh / 2.).min(h)];
            let t = self.tube;
            for (k, v) in [("left", t[0] / w), ("right", 1. - t[2] / w), ("top", t[1] / h), ("bottom", 1. - t[3] / h)] { self.set(&format!("video-margin-ratio-{k}"), &format!("{:.5}", v.clamp(0., 0.9))); }
            if let Some(a) = self.art.as_mut() { a.ask("room.jpg"); a.ask("glow.jpg"); }
        }
        if want != self.room {
            self.room = want;
            if !want { for k in ["left", "right", "top", "bottom"] { self.set(&format!("video-margin-ratio-{k}"), "0"); } }
            self.place_subs();
            self.set("sub-ass-override", if want { "force" } else { "scale" });
            self.dirty = true;
        }
    }
    pub fn size(&self) -> (f32, f32) { self.gpu.as_ref().map_or((1280., 800.), |g| (g.size.0 as f32, g.size.1 as f32)) }
    pub fn glows(&self) -> bool { self.frame_mode != "black" && self.strain < 2 }
    fn power(&mut self, l: &str) {
        if l == self.level { return; }
        self.level = l.into();
        self.mpv(&["apply-profile", match l { _ if self.weak => "yume-light", "light" => "yume-light", "max" => "yume-max", _ => "yume-balanced" }]);
    }
    /// If the picture keeps stuttering badly, decoration goes, one step at a time.
    fn check_strain(&mut self, now: f64, fps: f64) {
        let lost = now - self.drops;
        self.drops = now;
        if self.screen() != Screen::None || self.paused || lost < 0. || self.strain >= 2 { self.bad = 0; return; }
        self.bad = if lost > fps * 5. * 0.3 { self.bad + 1 } else { 0 };
        if self.bad >= 8 {
            self.bad = 0;
            self.strain = if self.room { 1 } else { 2 };
            self.toast(if self.strain == 1 { "The room was put away, because the video was stuttering." } else { "The glow was put away, because the video was stuttering." }, 4);
            self.refresh();
        }
    }

    // ---------- messages
    pub fn toast(&mut self, t: &str, secs: u64) { if t.is_empty() { self.toast = None } else { let since = self.toast.as_ref().map_or(Instant::now(), |x| x.1); self.toast = Some((t.into(), since, soon(secs * 1000))); } self.dirty = true; }
    fn message(&mut self, a: &[String]) {
        let s = |i: usize| a.get(i).map_or("", |s| s.as_str());
        match s(0) {
            "yume" => match s(1) { "quit" => self.leave(true), "close" => self.leave(false), _ => {} },
            "show-menu-file" => if let Some(v) = std::fs::read(s(1)).ok().and_then(|b| serde_json::from_slice::<Json>(&b).ok()) { self.open_menu(Menu::read(&v)); },
            "ask-link" => self.open_menu(Menu::link(s(1))),
            "toast" => { let t = s(1).to_string(); self.toast(&t, 4) }
            "note" => self.note = s(1).into(),
            "fetch" => self.fetch = s(1).into(),
            "fetching" => if !self.idle { let t = s(1).to_string(); self.toast(&t, 4) },
            "group" => self.group = s(1).into(),
            "sides" => { self.sides[0].name = s(1).replace('\n', " "); self.sides[1].name = s(2).replace('\n', " "); }
            "hold" => { self.hold = s(1) != "no"; self.waiting = s(1) == "wait"; self.refresh(); }
            "place" => { self.at_top = s(1) == "yes"; self.place_subs(); }
            "frame" => { self.frame_mode = s(1).into(); self.refresh(); }
            "power" => { let l = s(1).to_string(); self.power(&l) }
            "config" => {
                self.theme = s(1).into(); self.cheeky = s(2) != "no"; self.guests = s(3) != "no";
                if !self.cheeky || !self.guests { self.stop_guest(); }
                let n = (!self.idle).then(|| self.now.clone());
                self.pick_theme(n.as_deref());
                self.refresh();
            }
            "scene" => self.own_picture(),
            _ => {}
        }
        self.dirty = true;
    }
    /// A picture of the viewer's own can take the place of the garden.
    fn own_picture(&mut self) {
        let own = ["start.png", "start.jpg"].iter().map(|n| self.places.data.join(n)).find(|p| p.exists());
        let f = own.unwrap_or(self.places.art.join("garden.jpg"));
        if let (Some(r), Some(a), Some(g)) = (crate::art::read(&f), self.art.as_mut(), self.gpu.as_mut()) { a.replace(g, "garden.jpg", r); }
    }
    fn open_menu(&mut self, m: Menu) {
        // A menu that was opened from another one can go back to it.
        if let Some((from, t)) = self.chose.take() { if t.elapsed().as_secs() < 3 && from != m.id { self.trail.push(from); } else if t.elapsed().as_secs() >= 3 { self.trail.clear(); } } else if self.menu.is_none() { self.trail.clear(); }
        if let Some(i) = self.trail.iter().position(|t| *t == m.id) { self.trail.truncate(i); }
        if self.menu.is_none() && self.menu_gone.elapsed().as_millis() > 400 { self.menu_at = Instant::now(); }
        if self.welcome != Welcome::Over { self.skip(); }
        if let Some(a) = self.art.as_mut() { a.ask("paper.jpg"); a.ask("stroke.webp"); }
        if let Some(w) = &self.window { w.set_ime_allowed(m.search || m.entry); w.set_cursor_visible(true); self.cursor_on = true; }
        self.menu = Some(m);
        self.dirty = true;
    }
    pub fn close_menu(&mut self) { self.menu = None; self.menu_gone = Instant::now(); if let Some(w) = &self.window { w.set_ime_allowed(false); } self.dirty = true; }
    fn back(&mut self) {
        self.close_menu();
        if let Some(to) = self.trail.pop() { self.chose = Some((to.clone(), Instant::now())); self.say(&["reopen", &to]); }
    }
    fn choose(&mut self) {
        let Some(m) = self.menu.as_mut() else { return };
        if m.entry { let t = m.typed.trim().to_string(); self.close_menu(); if !t.is_empty() { self.say(&["link-entered", &t]); } return; }
        let n = m.shown.len();
        if m.ticks() {
            if let Some(i) = m.chosen() { if let Some(t) = m.rows[i].tick.as_mut() { *t = !*t; } self.dirty = true; return; }
            if m.sel == n { // delete
                let keys: Vec<String> = m.rows.iter().filter(|r| r.tick == Some(true)).map(|r| r.key.clone()).collect();
                if keys.is_empty() { return; }
                let id = m.id.clone();
                self.close_menu();
                let mut a = vec!["ticked", id.as_str()];
                a.extend(keys.iter().map(|k| k.as_str()));
                self.say(&a);
                return;
            }
            self.back();
            return;
        }
        if let Some(i) = m.chosen() { let (id, i) = (m.id.clone(), (i + 1).to_string()); self.close_menu(); self.chose = Some((id.clone(), Instant::now())); self.say(&["pick", &id, &i]); }
    }
    /// The bow can always be skipped.
    fn skip(&mut self) -> bool {
        if self.act.is_some() { self.end_act(); return true; }
        // The key or click that opened Yume may still arrive here; it was not meant for the master.
        if self.welcome == Welcome::Bow && self.scene_at.is_none_or(|t| t.elapsed().as_secs_f32() < 0.7) { return self.screen() == Screen::Start; }
        if self.screen() == Screen::Start && self.welcome == Welcome::Bow && !self.welcomed() { self.welcome = Welcome::Over; self.skipped = Some(Instant::now()); self.dirty = true; return true; }
        false
    }
    pub fn welcomed(&self) -> bool { self.welcome != Welcome::Bow || self.scene_at.is_some_and(|t| t.elapsed().as_secs_f32() > 3.3) }

    // ---------- events from the player
    fn player_events(&mut self, el: &ActiveEventLoop) {
        while let Some(e) = self.mpv.as_ref().and_then(|m| m.next_event()) {
            match e {
                Event::Shutdown => { self.quitting = true; el.exit(); return; }
                Event::Message(a) => self.message(&a),
                Event::StartFile => {
                    (self.settled_in, self.idle) = (true, false);
                    (self.act, self.hold, self.waiting, self.strain, self.bad, self.drops, self.eof) = (None, false, false, if self.weak { 2 } else { 0 }, 0, 0., false);
                    self.update_pause();
                    self.stop_guest();
                    self.ask(1, &["path", "force-media-title"]);
                    self.load_at = Some(soon(300));
                }
                Event::FileLoaded => {
                    self.load_at = None; self.loading = false;
                    self.ask(2, &["path", "force-media-title", "media-title", "duration"]);
                    self.refresh();
                }
                Event::Answer(1, a) => { self.now = self.names(&a); let n = self.now.clone(); self.pick_theme(Some(&n)); self.dirty = true; }
                Event::Answer(2, a) => {
                    self.now = self.names(&a);
                    let all = self.now.clone();
                    self.pick_theme(Some(&all));
                    if self.period { self.act = Some((Act::Begin, Instant::now(), After::Nothing)); } // this also gives the subtitles a head start
                    if self.cheeky && shows::spicy(&all) { self.guest_due = Some((soon(if self.period { 900 } else { 500 }), None)); } else if self.guests && !self.period { self.greet(&all, a[3].parse().unwrap_or(0.) > 4200.); }
                    self.refresh();
                }
                Event::Answer(_, a) => self.check_strain(a[0].parse().unwrap_or(0.), a[1].parse().unwrap_or(24.)),
                Event::EndFile(_) => { (self.load_at, self.loading, self.hold, self.waiting, self.act) = (None, false, false, false, None); self.stop_guest(); self.refresh(); }
                Event::Property(n, v) => self.property(&n, v),
            }
        }
    }
    fn property(&mut self, n: &str, v: Value) {
        let (flag, num) = (v == Value::Flag(true), if let Value::Num(x) = v { x } else { 0. });
        match n {
            // While the player is still loading its parts it is "not idle", although no film is coming. Believed, that would end the bow.
            "idle-active" if !flag && !self.settled_in && !self.files_given => return,
            "idle-active" => { self.settled_in = true; self.idle = flag; if flag { self.pick_theme(None); self.hold = false; self.title.clear(); self.set_title(); } self.refresh(); }
            "pause" => {
                self.paused = flag;
                if !flag && self.we_paused { // the viewer pressed play: do as they say
                    self.we_paused = false;
                    if self.hold { self.hold = false; self.waiting = false; self.say(&["nowait"]); }
                    if matches!(self.act, Some((Act::Begin, ..))) { self.act = None; }
                }
                self.refresh();
            }
            "eof-reached" => {
                self.eof = flag;
                if !flag { if matches!(self.act, Some((Act::End, ..))) { self.act = None; self.refresh(); } return; }
                let last = self.at.0 >= self.at.1;
                if self.period { self.act = Some((Act::End, Instant::now(), After::Next)); self.refresh(); return; }
                if self.guests && last { self.stop_guest(); self.guest_due = Some((Instant::now(), Some("The end already?\nSweet dreams!"))); }
                self.next_one();
            }
            "fullscreen" => { self.full = flag; if let Some(w) = &self.window { w.set_fullscreen(flag.then_some(Fullscreen::Borderless(None))); } }
            "ontop" => if let Some(w) = &self.window { w.set_window_level(if flag { WindowLevel::AlwaysOnTop } else { WindowLevel::Normal }); },
            "dwidth" => { self.shape.w = num; self.refresh(); }
            "dheight" => { self.shape.h = num; self.refresh(); }
            "panscan" => { self.shape.pan = num; let z = num > 0.; if z != self.zoomed { self.zoomed = z; self.refresh(); } }
            "playlist-pos-1" => self.at.0 = num, "playlist-count" => self.at.1 = num,
            "osd-dimensions/ml" => self.shape.ml = num, "osd-dimensions/mr" => self.shape.mr = num, "osd-dimensions/mt" => self.shape.mt = num, "osd-dimensions/mb" => self.shape.mb = num,
            "media-title" => { if let Value::Str(s) = v { self.title = if self.idle { String::new() } else { s }; self.set_title(); } }
            "current-tracks/sub/codec" => { self.codec = if let Value::Str(s) = v { s } else { String::new() }; self.refresh(); }
            _ => {}
        }
        self.dirty = true;
    }
    fn set_title(&self) { if let Some(w) = &self.window { w.set_title(&if self.title.is_empty() { "Yume".to_string() } else { format!("{} - Yume", self.title) }); } }

    // ---------- keys and mouse
    fn key(&mut self, key: &Key, text: Option<&str>) {
        self.still_at = soon(90_000);
        self.dirty = true;
        let cmd = self.mods.control_key() || self.mods.super_key();
        if let Some(m) = self.menu.as_mut() {
            let typing = m.search || m.entry;
            match key {
                Key::Named(NamedKey::Escape) => { if m.search && !m.typed.is_empty() { m.typed.clear(); m.filter(); } else { self.back(); } }
                Key::Named(NamedKey::Backspace) | Key::Named(NamedKey::ArrowLeft) if !typing => self.back(),
                Key::Named(NamedKey::Enter) => self.choose(),
                Key::Named(NamedKey::ArrowUp) => m.step(-1, 1), Key::Named(NamedKey::ArrowDown) => m.step(1, 1),
                Key::Named(NamedKey::PageUp) => m.step(-1, 8), Key::Named(NamedKey::PageDown) => m.step(1, 8),
                Key::Named(NamedKey::Home) => m.step(-1, 1 << 20), Key::Named(NamedKey::End) => m.step(1, 1 << 20),
                Key::Named(NamedKey::Backspace) if typing => { if cmd { m.typed.clear(); } else { m.typed.pop(); } if m.search { m.filter(); } }
                Key::Named(NamedKey::Space) if m.ticks() => self.choose(),
                Key::Named(NamedKey::Delete) if m.ticks() => { m.sel = m.shown.len(); self.choose(); }
                Key::Character(c) if cmd && typing && c.eq_ignore_ascii_case("v") => { if let Ok(t) = arboard::Clipboard::new().and_then(|mut c| c.get_text()) { self.typed(&t.replace(['\n', '\r'], " ")); } }
                Key::Character(c) if cmd && c.eq_ignore_ascii_case("q") => self.say(&["quit"]),
                _ => if typing && !cmd { if let Some(t) = text { let t: String = t.chars().filter(|c| !c.is_control()).collect(); if !t.is_empty() { self.typed(&t); } } },
            }
            return;
        }
        let here = self.screen();
        if matches!(here, Screen::Start | Screen::Show) {
            match key {
                Key::Named(NamedKey::Enter) => { if !self.skip() && self.idle { self.say(&[ACTIONS[self.sel].1]); } return; }
                Key::Named(NamedKey::Space) | Key::Named(NamedKey::Escape) => { if !self.skip() && self.full && *key == Key::Named(NamedKey::Escape) { self.set("fullscreen", "no"); } return; }
                Key::Named(NamedKey::ArrowUp | NamedKey::ArrowLeft) => { if !self.skip() { self.sel = (self.sel + 3) % 4; } return; }
                Key::Named(NamedKey::ArrowDown | NamedKey::ArrowRight) => { if !self.skip() { self.sel = (self.sel + 1) % 4; } return; }
                _ => { if here == Screen::Start { self.skip(); } }
            }
        }
        if let Some(k) = keys::name(key, self.mods) { self.mpv(&["keypress", &k]); }
    }
    fn typed(&mut self, t: &str) { if let Some(m) = self.menu.as_mut() { m.typed.push_str(t); if m.search { m.filter(); } self.dirty = true; } }
    fn press(&mut self, down: bool) {
        self.still_at = soon(90_000);
        if !down { if self.pressed { self.pressed = false; self.mpv(&["keyup", "MBTN_LEFT"]); } return; }
        if self.menu.is_some() {
            match self.menu_hit() { Some(i) => { self.menu.as_mut().unwrap().sel = i; self.choose(); } None => if !self.in_menu() { self.close_menu(); } }
            self.dirty = true;
            return;
        }
        if matches!(self.screen(), Screen::Start | Screen::Show) {
            if self.skip() { return; }
            if let Some(i) = self.board_hit() { self.sel = i; self.say(&[ACTIONS[i].1]); self.dirty = true; }
            return;
        }
        for (i, n) in ["prev", "next"].iter().enumerate() { if self.sides[i].over { self.say(&[n]); return; } }
        self.pressed = true;
        self.mpv(&["keydown", "MBTN_LEFT"]);
    }
    fn moved(&mut self, x: f32, y: f32) {
        self.mouse = (x, y);
        self.cursor_at = soon(1500);
        if !self.cursor_on { self.cursor_on = true; if let Some(w) = &self.window { w.set_cursor_visible(true); } }
        if self.menu.is_some() { if let Some(i) = self.menu_hit() { let m = self.menu.as_mut().unwrap(); if m.sel != i { m.sel = i; self.dirty = true; } } return; }
        match self.screen() {
            Screen::Start => { if self.welcomed() { if let Some(i) = self.board_hit() { if i != self.sel { self.sel = i; self.dirty = true; } } } }
            Screen::None => { self.mpv(&["mouse", &format!("{}", x as i32), &format!("{}", y as i32)]); self.sides_until = soon(1400); if !self.controls { self.controls = true; } self.dirty = true; }
            _ => {}
        }
    }

    // ---------- time
    fn tick(&mut self) {
        let now = Instant::now();
        let due = |t: &Option<Instant>| t.is_some_and(|t| now >= t);
        if due(&self.load_at) { self.load_at = None; self.loading = true; self.refresh(); }
        if self.guest_due.as_ref().is_some_and(|g| now >= g.0) && self.screen() == Screen::None && self.menu.is_none() {
            let (_, words) = self.guest_due.take().unwrap();
            let f = self.places.art.join("lady.pack");
            let clip = self.gpu.as_mut().and_then(|g| Clip::open(&f, g, 0, Arc::new(|| wake(Wake::Art))));
            self.guest = Some(Guest { clip, since: now, words });
            self.place_subs();
        }
        if self.guest.as_ref().is_some_and(|g| g.since.elapsed().as_secs_f32() > if g.words.is_some() { 4.6 } else { 5.6 }) { self.stop_guest(); self.dirty = true; }
        if let Some((a, t, _)) = &self.act { if t.elapsed().as_secs_f32() > match a { Act::Begin => 4.8, Act::End => 6.5, Act::Leave => 3.4 } && !(*a == Act::Begin && self.hold) { self.end_act(); } }
        if self.toast.as_ref().is_some_and(|t| now >= t.2) { self.toast = None; self.dirty = true; }
        if self.controls && now >= self.sides_until { if self.sides.iter().any(|s| s.over) { self.sides_until = soon(700); } else { self.controls = false; self.dirty = true; } }
        if self.cursor_on && now >= self.cursor_at && self.screen() == Screen::None && self.menu.is_none() && self.focused { self.cursor_on = false; if let Some(w) = &self.window { w.set_cursor_visible(false); } }
        if now >= self.check_at { self.check_at = soon(5000); self.ask(3, &["frame-drop-count", "container-fps"]); }
    }
    /// Two pieces of hard wood, when the boards arrive.
    pub fn sound(&mut self) {
        if std::mem::replace(&mut self.clacked, true) || !self.clack { return; }
        let (lib, file) = (self.places.player.clone(), self.places.art.join("clack.wav"));
        std::thread::spawn(move || {
            let o: Vec<(String, String)> = [("vo", "null"), ("config", "no"), ("load-scripts", "no"), ("osc", "no"), ("volume", "60")].iter().map(|(a, b)| (a.to_string(), b.to_string())).collect();
            let Ok(mut m) = Mpv::new(&lib, &o) else { return };
            m.command(&["loadfile", &file.to_string_lossy()]);
            while !matches!(m.wait_event(5.), None | Some(Event::EndFile(_)) | Some(Event::Shutdown)) {}
            m.close();
        });
    }
    /// True while something on screen is moving.
    pub fn moving(&self) -> bool {
        let s = self.screen();
        if self.guest.is_some() && s == Screen::None { return true; }
        if (0..4).any(|i| (self.lift[i] - if i == self.sel { 1. } else { 0. }).abs() > 0.01) && s == Screen::Start { return true; }
        if self.menu_at.elapsed().as_secs_f32() < 0.35 || self.toast.as_ref().is_some_and(|t| t.1.elapsed().as_secs_f32() < 0.3) { return true; }
        if s == Screen::Start && self.menu.as_ref().is_some_and(|m| !m.entry && !m.search) && self.menu_at.elapsed().as_secs_f32() > 0.4 { return false; } // nothing moves behind a menu
        match s { Screen::Start | Screen::Loading => self.focused && Instant::now() < self.still_at || self.scene_at.is_none_or(|t| t.elapsed().as_secs_f32() < 5.), Screen::Show => true, Screen::None => false }
    }
    pub fn size_text(&self) -> Option<String> { self.menu.as_ref().filter(|m| m.ticks()).map(|m| { let (n, b) = m.ticked(); if n == 0 { "Tick what you want to delete".into() } else { format!("Delete {n}, frees {}", menu::size(b)) } }) }

    fn redraw(&mut self) {
        let (began, mut marks) = (Instant::now(), [0f32; 4]);
        let measure = self.pace.0 < 12 && std::env::var("YUME_PACE").is_ok();
        let size = self.gpu.as_ref().map(|g| g.size).unwrap_or((1, 1));
        if self.canvas_size != size { let g = self.gpu.as_mut().unwrap(); g.free(self.canvas); self.canvas = g.canvas(size.0, size.1); if self.small == 0 { self.small = g.canvas(96, 54); self.soft = g.canvas(96, 54); } self.canvas_size = size; self.fresh = true; self.repaint(); self.update_room(); }
        if let Some(m) = &self.mpv { if m.render_update() { self.fresh = true; } }
        if self.fresh { self.fresh = false; let (g, m) = (self.gpu.as_mut().unwrap(), self.mpv.as_ref().unwrap()); g.play(m, self.canvas); }
        if measure { self.gpu.as_ref().unwrap().finish(); marks[0] = began.elapsed().as_secs_f32(); }
        self.dirty = false;
        self.draw();
        if measure { self.gpu.as_ref().unwrap().finish(); marks[1] = began.elapsed().as_secs_f32(); }
        let t = self.born.elapsed().as_secs_f32();
        if let Some(i) = self.shots.iter().position(|s| t >= s.0) { // for checks: pictures of the window at certain times
            let (_, f) = self.shots.remove(i);
            let (g, s) = (self.gpu.as_ref().unwrap(), size);
            let _ = image::save_buffer(&f, &g.grab(), s.0, s.1, image::ExtendedColorType::Rgba8);
            if self.shots.is_empty() && std::env::var("YUME_SHOTS_END").is_ok() { self.quit_now(); }
        }
        if measure { marks[2] = began.elapsed().as_secs_f32(); }
        self.gpu.as_mut().unwrap().present();
        if measure { marks[3] = began.elapsed().as_secs_f32(); eprintln!("at {t:.1} s, {}: video {:.0} ms, drawing {:.0}, saving {:.0}, showing {:.0}", match self.screen() { Screen::Start => "start", Screen::Loading => "loading", Screen::Show => "show", Screen::None => "video" }, marks[0] * 1e3, (marks[1] - marks[0]) * 1e3, (marks[2] - marks[1]) * 1e3, (marks[3] - marks[2]) * 1e3); }
        if let Some(m) = &self.mpv { m.swapped(); }
        self.pace.0 += 1; self.pace.1 += began.elapsed().as_secs_f32(); self.drawn = Instant::now();
    }
    fn remember(&mut self) {
        if std::env::var("YUME_PACE").is_ok() { eprintln!("{} pictures, {:.1} ms each", self.pace.0, self.pace.1 * 1000. / self.pace.0.max(1) as f32); }
        let Some(w) = &self.window else { return };
        if !self.full {
            let max = w.is_maximized();
            self.saved["max"] = json!(max);
            if !max { let (s, f) = (w.inner_size(), w.scale_factor()); self.saved["w"] = json!(s.width as f64 / f); self.saved["h"] = json!(s.height as f64 / f); if let Ok(p) = w.outer_position() { self.saved["x"] = json!(p.x); self.saved["y"] = json!(p.y); } }
        }
        let _ = std::fs::write(self.places.data.join("window.json"), self.saved.to_string());
    }
    pub fn finish(&mut self) {
        if self.window.is_none() { return; }
        self.remember();
        if let Some(w) = &self.window { w.set_visible(false); }
        self.master = None; self.guest = None;
        if let Some(mut m) = self.mpv.take() { m.close(); }
        if let Some(mut c) = self.core.take() { // it notices by itself that the player is gone
            let end = soon(6000);
            while matches!(c.try_wait(), Ok(None)) && Instant::now() < end { std::thread::sleep(Duration::from_millis(50)); }
            let _ = c.kill();
        }
        self.gpu = None; self.window = None;
    }
}

impl ApplicationHandler<Wake> for App {
    fn resumed(&mut self, el: &ActiveEventLoop) {
        if self.window.is_some() { return; }
        if let Err(e) = self.start(el) { self.trouble = Some(e); el.exit(); }
        if self.places.data.join("start.png").exists() || self.places.data.join("start.jpg").exists() { self.own_picture(); }
    }
    fn user_event(&mut self, el: &ActiveEventLoop, e: Wake) {
        match e {
            Wake::Events => self.player_events(el),
            Wake::Frame => { if self.mpv.as_ref().is_some_and(|m| m.render_update()) { self.fresh = true; self.dirty = true; } }
            Wake::Art => self.dirty = true,
        }
    }
    fn exiting(&mut self, _: &ActiveEventLoop) { self.finish(); }
    fn window_event(&mut self, _: &ActiveEventLoop, _: WindowId, e: WindowEvent) {
        match e {
            WindowEvent::CloseRequested => { self.remember(); self.say(&["quit"]); }
            WindowEvent::Resized(s) => { if s.width > 0 && s.height > 0 { if let Some(g) = self.gpu.as_mut() { g.resize(s.width, s.height); } self.refresh(); } }
            WindowEvent::ScaleFactorChanged { scale_factor, .. } => { self.scale = scale_factor as f32; self.dirty = true; }
            WindowEvent::RedrawRequested => if self.gpu.is_some() { self.redraw() },
            WindowEvent::ModifiersChanged(m) => self.mods = m.state(),
            WindowEvent::KeyboardInput { event, is_synthetic: false, .. } => if event.state == ElementState::Pressed { let t = event.text.as_ref().map(|t| t.to_string()); self.key(&event.logical_key, t.as_deref()); },
            WindowEvent::Ime(Ime::Commit(t)) => self.typed(&t),
            WindowEvent::CursorMoved { position, .. } => self.moved(position.x as f32, position.y as f32),
            WindowEvent::CursorLeft { .. } => { self.controls = false; for s in &mut self.sides { s.over = false; } self.mpv(&["keypress", "MOUSE_LEAVE"]); self.dirty = true; }
            WindowEvent::MouseInput { state, button, .. } => {
                let down = state == ElementState::Pressed;
                if button == winit::event::MouseButton::Left { self.press(down); }
                else if down { if self.menu.is_some() { self.close_menu(); } else if let Some(b) = keys::mouse(button) { self.skip(); self.mpv(&["keypress", b]); } }
            }
            WindowEvent::MouseWheel { delta, .. } => {
                let d = match delta { MouseScrollDelta::LineDelta(_, y) => y, MouseScrollDelta::PixelDelta(p) => p.y as f32 / (40. * self.scale) };
                if self.menu.is_some() { self.wheel_menu(d); return; }
                self.wheel += d;
                while self.wheel.abs() >= 1. { let up = self.wheel > 0.; self.wheel -= self.wheel.signum(); if self.screen() == Screen::None { self.mpv(&["keypress", if up { "WHEEL_UP" } else { "WHEEL_DOWN" }]); } }
            }
            WindowEvent::DroppedFile(f) => { let f = f.to_string_lossy().into_owned(); if [".srt", ".ass", ".ssa", ".vtt", ".sub"].iter().any(|e| f.to_lowercase().ends_with(e)) && !self.idle { self.mpv(&["sub-add", &f, "select"]); } else { self.say(&["link-entered", &f]); } }
            WindowEvent::Focused(f) => { self.focused = f; self.still_at = soon(90_000); self.dirty = true; }
            _ => {}
        }
    }
    fn about_to_wait(&mut self, el: &ActiveEventLoop) {
        if self.gpu.is_none() { return; }
        self.tick();
        if let Some(c) = self.core.as_mut() { if let Ok(Some(s)) = c.try_wait() { self.core = None; if !self.quitting { self.toast(&format!("Subtitles and channels stopped working ({s}). Please start Yume again."), 20); } } }
        let Some(w) = &self.window else { return };
        // Without a graphics card, 20 pictures a second have to do; the video itself is not slowed down.
        // Once the master stands, only steam and water move: 30 are plenty, and the computer stays cool.
        let calm = self.screen() == Screen::Start && !self.dirty && self.scene_at.is_some_and(|t| t.elapsed().as_secs_f32() > 5.5) && self.menu_at.elapsed().as_secs_f32() > 0.4
            && (0..4).all(|i| (self.lift[i] - if i == self.sel { 1. } else { 0. }).abs() < 0.01);
        let pace = if self.weak && !self.fresh { 50 } else if calm { 32 } else { 0 };
        let rest = Duration::from_millis(pace).saturating_sub(self.drawn.elapsed());
        let more = self.dirty || self.moving() || !self.shots.is_empty();
        if more && rest.is_zero() { w.request_redraw(); }
        // wake up for the next thing that is due
        let mut at = soon(1000).min(self.check_at);
        for t in [self.load_at, self.guest_due.as_ref().map(|g| g.0), self.toast.as_ref().map(|t| t.2), self.controls.then_some(self.sides_until), self.cursor_on.then_some(self.cursor_at)].into_iter().flatten() { at = at.min(t); }
        if more && !rest.is_zero() { at = at.min(Instant::now() + rest); }
        el.set_control_flow(ControlFlow::WaitUntil(at.max(soon(5))));
    }
}
