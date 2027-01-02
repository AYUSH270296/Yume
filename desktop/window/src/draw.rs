//! How it looks. The pictures were composed on a board of 1920 x 1200; `k` is how much larger or smaller they are now.
use crate::app::{Act, App, Screen, Welcome, ACTIONS};
use crate::gfx::{rgba, Quad, Tex};
use crate::menu::Menu;
use crate::text::Label;

const W: f32 = 1920.;
const H: f32 = 1200.;
const STALL: [f32; 4] = [24., 466., 1290., 734.];
const MASTER: [f32; 4] = [221., 509., 739., 523.];
const BOARD: [f32; 4] = [712., 524., 118., 388.]; // the first of four, each one 121 further to the right
const OPENING: [f32; 4] = [195.7, 519.6, 1022.8, 484.];
const INK: u32 = 0x111A12;
const PEN: u32 = 0x1A201E;

fn smooth(t: f32) -> f32 { let t = t.clamp(0., 1.); t * t * t * (t * (6. * t - 15.) + 10.) }

/// Where the parts of the start screen are in this window.
/// Pictures that are painted once and kept: the start screen, the garden out of focus behind a menu, the garden alone.
#[derive(Clone, Copy)]
enum Still { Stall, Blurred, Garden }

#[derive(Clone, Copy)]
struct Plan { k: f32, x: f32, y: f32, name_k: f32, name: (f32, f32) }

fn plan(w: f32, h: f32) -> Plan {
    if w / h < 1.15 { // a tall window: the name above, the stall below
        let k = w / 1330.;
        let y = h - 1200. * k;
        let free = y + STALL[1] * k;
        let name_k = (w / 620.).min(free * 0.84 / 490.);
        return Plan { k, x: 0., y, name_k, name: (w / 2., (free - 483. * name_k) * 0.45) };
    }
    let k = (w / W).min(h / 1100.);
    let spare = (w - W * k).max(0.);
    // The counter stands on the lower edge; its front may be cut a little.
    let y = h - H * k + ((H * k - h).max(0.)) * 0.45;
    Plan { k, x: spare * 0.22, y, name_k: k, name: (w - 330. * k - spare * 0.16, (40. * k).min(h * 0.05)) }
}

impl App {
    fn q(&mut self, q: Quad) { if let Some(g) = self.gpu.as_mut() { g.draw(&q); } }
    fn pic(&mut self, name: &'static str) -> Option<(Tex, f32, f32)> { let (a, g) = (self.art.as_mut()?, self.gpu.as_mut()?); a.get(g, name) }
    fn fill(&mut self, at: [f32; 4], tint: [f32; 4], round: f32, soft: f32) { self.q(Quad { at, tint, a: [round, soft, 0., 0.], kind: 1, ..Default::default() }); }
    fn write(&mut self, s: &str, x: f32, base: f32, size: f32, heavy: f32, color: u32, alpha: f32, align: f32, max: f32) -> Label {
        let (Some(t), Some(g)) = (self.text.as_mut(), self.gpu.as_mut()) else { return Label::default() };
        let l = t.fit(g, s, size, heavy, max);
        self.put(&l, x, base, color, alpha, align, [0.; 4], None);
        l
    }
    fn put(&mut self, l: &Label, x: f32, base: f32, color: u32, alpha: f32, align: f32, c: [f32; 4], clip: Option<[i32; 4]>) {
        let at = [(x - l.w * align - l.pad).round(), (base - l.base).round(), l.w.ceil() + l.pad * 2., l.h];
        let (tw, th) = ((l.w + l.pad * 2.).ceil(), l.h);
        self.q(Quad { at: [at[0], at[1], tw, th], tint: rgba(color, alpha), c, clip, tex: [l.tex, 0, 0, 0], ..Default::default() });
    }

    pub fn draw(&mut self) {
        let time = self.born.elapsed().as_secs_f32();
        if let (Some(t), Some(g)) = (self.text.as_mut(), self.gpu.as_mut()) { t.tidy(g); }
        if let Some(a) = self.art.as_mut() { a.busy = false; }
        // a small copy of the picture, for the glow around it
        let s = self.screen();
        let bars = self.shape.ml + self.shape.mr + self.shape.mt + self.shape.mb > 3.;
        let (w, h) = self.size();
        if s == Screen::None && bars && !self.settled() && self.glows() {
            let (canvas, small, soft) = (self.canvas, self.small, self.soft);
            let v = self.video_part();
            if let Some(g) = self.gpu.as_mut() { g.onto(Some(small)); g.draw(&Quad { at: [0., 0., 96., 54.], part: v, a: [v[2] / 384., v[3] / 216., 0., 0.], kind: 6, tex: [canvas, 0, 0, 0], ..Default::default() });
                for (from, to) in [(small, soft), (soft, small)] { g.onto(Some(to)); g.draw(&Quad { at: [0., 0., 96., 54.], a: [0.0104, 0.0185, 0., 0.], b: [0.005, 0.01, 0.995, 0.99], kind: 7, tex: [from, 0, 0, 0], ..Default::default() }); } }
        }
        if s == Screen::None && self.room && self.pic("room.jpg").is_some() {
            if self.hues == 0 { self.hues = self.gpu.as_mut().unwrap().canvas(3, 1); }
            let (hues, canvas, b) = (self.hues, self.canvas, self.glass(w, h).1);
            if let Some(g) = self.gpu.as_mut() { g.onto(Some(hues)); g.draw(&Quad { at: [0., 0., 3., 1.], b, kind: 11, tex: [canvas, 0, 0, 0], ..Default::default() }); }
        }
        if s == Screen::None && !self.weak { self.repaint(); } // the video needs the memory more
        let covered = self.menu.is_some() && self.menu_at.elapsed().as_secs_f32() > 0.4; // a menu hides the garden behind it
        match s { Screen::Start => { if covered { self.still(Still::Blurred, w, h); } else { self.still(Still::Stall, w, h); if self.menu.is_some() { self.still(Still::Blurred, w, h); } } } Screen::Loading if !self.period => { self.still(Still::Garden, w, h); } _ => {} }
        self.gpu.as_mut().unwrap().begin(time);
        match s {
            Screen::None => self.picture(w, h),
            Screen::Start if covered => {}
            Screen::Start => self.start_screen(w, h),
            Screen::Loading => self.loading(w, h, time),
            Screen::Show => self.stage(w, h),
        }
        if s == Screen::None && self.menu.is_none() { self.visitor(w, h); self.side_buttons(w, h); }
        if self.menu.is_some() { self.paper_menu(w, h, s == Screen::Start); }
        self.messages(w, h);
    }

    // ---------- the video
    fn video_part(&self) -> [f32; 4] {
        let (w, h) = (self.canvas_size.0 as f32, self.canvas_size.1 as f32);
        let s = &self.shape;
        [s.ml as f32 / w, s.mt as f32 / h, ((w - (s.ml + s.mr) as f32) / w).max(0.01), ((h - (s.mt + s.mb) as f32) / h).max(0.01)]
    }
    /// The room is shown once the player has really moved the video onto the old television.
    fn settled(&self) -> bool {
        let (s, v, w, h) = (&self.shape, self.tube, self.canvas_size.0 as f32, self.canvas_size.1 as f32);
        self.room && [(s.ml as f32, v[0]), (s.mt as f32, v[1]), (s.mr as f32, w - v[2]), (s.mb as f32, h - v[3])].iter().all(|(a, b)| a - b > -4.)
    }
    fn picture(&mut self, w: f32, h: f32) {
        let canvas = self.canvas;
        if self.settled() {
            if let (Some(r), Some(g), Some(_)) = (self.pic("room.jpg"), self.pic("glow.jpg"), Some(())) {
                let (at, t, hues) = (self.room_rect(), App::GLASS, self.hues);
                let (px, b) = self.glass(w, h);
                self.q(Quad { at, a: t, b, c: [0.807, 0.738, 0., 0.], kind: 8, tex: [canvas, r.0, g.0, hues], ..Default::default() });
                // the controls lie over the room, but not over the picture
                let v = self.tube;
                let (x0, y0, x1, y1) = (v[0].min(px[0]).floor() as i32 - 1, v[1].min(px[1]).floor() as i32 - 1, v[2].max(px[0] + px[2]).ceil() as i32 + 1, v[3].max(px[1] + px[3]).ceil() as i32 + 1);
                for clip in [[0, 0, w as i32, y0], [0, y1, w as i32, h as i32 - y1], [0, y0, x0, y1 - y0], [x1, y0, w as i32 - x1, y1 - y0]] { self.q(Quad { at: [0., 0., w, h], clip: Some(clip), tex: [canvas, 0, 0, 0], ..Default::default() }); }
                return;
            }
        }
        if self.shape.ml + self.shape.mr + self.shape.mt + self.shape.mb > 3. && self.glows() && self.shape.w > 0. {
            let small = self.small;
            let (l, t, r, b) = (self.shape.ml.ceil() as i32 + 2, self.shape.mt.ceil() as i32 + 2, self.shape.mr.ceil() as i32 + 2, self.shape.mb.ceil() as i32 + 2);
            let (iw, ih) = (w as i32, h as i32);
            for c in [[0, 0, iw, t], [0, ih - b, iw, b], [0, t, l, ih - t - b], [iw - r, t, r, ih - t - b]] { // only the bars can be seen
                if c[2] <= 2 || c[3] <= 2 { continue; }
                self.q(Quad { at: [0., 0., w, h], part: [0.06, 0.06, 0.88, 0.88], tint: [0.62, 0.62, 0.62, 1.], a: [0.0125, 0.022, 0., 0.], b: [0.005, 0.01, 0.995, 0.99], kind: 7, clip: Some(c), tex: [small, 0, 0, 0], ..Default::default() });
            }
        } else { self.fill([0., 0., w, h], [0., 0., 0., 1.], 0., 0.); }
        self.q(Quad { at: [0., 0., w, h], tex: [canvas, 0, 0, 0], ..Default::default() });
    }

    /// The glass of the old television: in pixels, and as a part of the window.
    fn glass(&self, w: f32, h: f32) -> ([f32; 4], [f32; 4]) {
        let (at, t) = (self.room_rect(), App::GLASS);
        let px = [at[0] + t[0] * at[2], at[1] + t[1] * at[3], (t[2] - t[0]) * at[2], (t[3] - t[1]) * at[3]];
        (px, [px[0] / w, px[1] / h, px[2] / w, px[3] / h])
    }

    // ---------- the garden
    /// Everything that stands still is painted once and kept. Call it before the window's own picture is begun.
    fn still(&mut self, what: Still, w: f32, h: f32) {
        if self.layers[what as usize] != 0 || self.pic("garden.jpg").is_none() || self.pic("yume.webp").is_none() || self.pic("seal.webp").is_none() { return; }
        let g = self.gpu.as_mut().unwrap();
        let t = g.canvas(w as u32, h as u32);
        g.onto(Some(t));
        match what {
            Still::Garden => self.garden(w, h, None, 0., 0.),
            Still::Blurred => self.garden(w, h, None, 0., 3.0),
            Still::Stall => {
                let p = plan(w, h);
                let Plan { k, x, y, .. } = p;
                self.garden(w, h, None, 0., 0.);
                self.name(&p);
                self.fill([x - 60. * k, y + 1075. * k, 1390. * k, 190. * k], rgba(0x081608, 0.55), 0., 80. * k); // the shadow on the grass
                let o = [x + OPENING[0] * k, y + OPENING[1] * k, OPENING[2] * k, OPENING[3] * k];
                self.garden(w, h, Some(o), 0.52, 3.2); // it is shady under the roof
                self.fill([o[0] - 20. * k, o[1] + 10. * k, 620. * k, o[3]], rgba(0xF0BE6E, 0.14), 0., 230. * k); // a lamp under the roof
                self.fill([o[0], o[1], o[2], 26. * k], rgba(0x0A0F08, 0.45), 0., 18. * k);
            }
        }
        self.layers[what as usize] = t;
    }
    /// Forgets what was painted, because the window has another size or a video needs the memory.
    pub fn repaint(&mut self) { for i in 0..3 { let t = std::mem::take(&mut self.layers[i]); if let (true, Some(g)) = (t != 0, self.gpu.as_mut()) { g.free(t); } } }
    fn layer(&mut self, what: Still, w: f32, h: f32, tint: [f32; 4]) -> bool {
        let t = self.layers[what as usize];
        if t != 0 { self.q(Quad { at: [0., 0., w, h], tint, tex: [t, 0, 0, 0], ..Default::default() }); }
        t != 0
    }
    /// The pond, which ripples, to the right of x.
    fn pond(&mut self, w: f32, h: f32, x: f32) {
        if self.weak { return; }
        let Some(g) = self.pic("garden.jpg") else { return };
        let (k, at) = self.garden_at(w, h, g.1, g.2);
        let (x0, x1) = ((at.0 + 0.288 * g.1 * k).max(x).max(0.), (at.0 + 0.967 * g.1 * k).min(w));
        let (y0, y1) = ((at.1 + 0.590 * g.2 * k).max(0.), (at.1 + 0.716 * g.2 * k).min(h));
        if x1 - x0 > 1. && y1 - y0 > 1. { self.garden(w, h, Some([x0.round(), y0.round(), (x1 - x0).round(), (y1 - y0).round()]), 0., 0.); }
    }
    /// How large the garden is drawn, and where its corner lies.
    fn garden_at(&self, w: f32, h: f32, pw: f32, ph: f32) -> (f32, (f32, f32)) {
        let k = (w / pw).max(h / ph);
        (k, ((w - pw * k) * if w / h < 1.15 { 0.60 } else { 0.5 }, (h - ph * k) * 0.30))
    }
    fn garden(&mut self, w: f32, h: f32, clip: Option<[f32; 4]>, dark: f32, blur: f32) {
        let (Some(g), m) = (self.pic("garden.jpg"), self.pic("mask.png").map_or(0, |m| m.0)) else { return };
        let (pw, ph) = (g.1, g.2);
        let k = (w / pw).max(h / ph);
        let (vw, vh) = (w / k / pw, h / k / ph); // the part of the picture that fits the window
        let (u, v) = (((1. - vw) * if w / h < 1.15 { 0.60 } else { 0.5 }).max(0.), (1. - vh) * 0.30);
        let at = clip.unwrap_or([0., 0., w, h]);
        let part = [u + at[0] / w * vw, v + at[1] / h * vh, at[2] / w * vw, at[3] / h * vh];
        self.q(Quad { at, part, a: [0., dark, blur, 0.], kind: 2, tex: [g.0, m, 0, 0], ..Default::default() });
    }
    fn name(&mut self, p: &Plan) {
        let (k, (x, y)) = (p.name_k, p.name);
        self.fill([x - 330. * k, y - 150. * k, 660. * k, 760. * k], rgba(0xE2EED6, 0.30), 0., 240. * k);
        if let Some(t) = self.pic("yume.webp") {
            let (w, h) = (261. * k, 483. * k);
            let at = [x - w / 2., y, w, h];
            for (o, a) in [(3.0, 0.07), (1.5, 0.07)] { self.q(Quad { at: [at[0] - o * k, at[1] - o * k, w + 2. * o * k, h + 2. * o * k], tint: rgba(INK, a), tex: [t.0, 0, 0, 0], ..Default::default() }); } // the paper drinks a little ink
            self.q(Quad { at, tint: rgba(INK, 1.), tex: [t.0, 0, 0, 0], ..Default::default() });
        }
        if let Some(t) = self.pic("seal.webp") { self.q(Quad { at: [x + 160. * k, y + 434. * k, 46. * k, 46. * k], tex: [t.0, 0, 0, 0], ..Default::default() }); }
    }

    /// Which of the four boards is under the mouse.
    pub fn board_hit(&self) -> Option<usize> {
        let (w, h) = self.size();
        (0..4).find(|i| { let r = board(&plan(w, h), *i); let (x, y) = self.mouse; x >= r[0] && x <= r[0] + r[2] && y >= r[1] && y <= r[1] + r[3] })
    }

    fn start_screen(&mut self, w: f32, h: f32) {
        let p = plan(w, h);
        let Plan { k, x, y, .. } = p;
        let at = |r: [f32; 4]| [x + r[0] * k, y + r[1] * k, r[2] * k, r[3] * k];
        if !self.layer(Still::Stall, w, h, [1.; 4]) { return; }
        self.pond(w, h, x + 1340. * k);
        // Everything has to be here before he begins.
        let here = self.master.as_ref().is_none_or(|m| m.ready()) & self.pic("garden.jpg").is_some() & self.pic("bubble.webp").is_some();
        let (Some(stall), Some(boards), true) = (self.pic("stall.webp"), self.pic("plaques.webp"), here) else { return };
        if self.scene_at.is_none() { self.scene_at = Some(std::time::Instant::now()); }
        let t = self.scene_at.unwrap().elapsed().as_secs_f32();
        let bow = self.welcome == Welcome::Bow;

        // the boards come down one after another, swing a little and stay
        let since = if bow { t - 2.3 } else { self.skipped.map_or(9., |s| s.elapsed().as_secs_f32()) };
        let clip = Some([0, (y + 522. * k) as i32, w as i32, h as i32]);
        if since > 0.34 && (bow || since < 2.) { self.sound(); }
        for i in 0..4 {
            let goal = if i == self.sel { 1. } else { 0. };
            self.lift[i] += (goal - self.lift[i]) * 0.22;
            let (s, up) = (since - i as f32 * 0.085, self.lift[i]);
            if s <= 0. { continue; }
            let u = 1. - (-7.5 * s).exp() * ((6.5 * s).cos() + 1.1 * (6.5 * s).sin());
            let swing = 0.050 * (-2.3 * s).exp() * (7.2 * s + i as f32 * 0.9).sin();
            let mut r = at([BOARD[0] + 121. * i as f32, BOARD[1], BOARD[2], BOARD[3]]);
            r[1] += (-BOARD[3] * 1.05 * (1. - u) + 12. * up) * k;
            let c = [0., r[0] + r[2] / 2., y + 524. * k, swing];
            self.q(Quad { at: [r[0] + 6. * k, r[1] + 62. * k, r[2] - 6. * k, r[3] - 54. * k], tint: rgba(0x060804, 0.42), a: [0., 13. * k, 0., 0.], c, clip, kind: 1, ..Default::default() });
            let part = |row: f32| [i as f32 / 4., row, 0.25, 0.5];
            self.q(Quad { at: r, part: part(0.), c, clip, tex: [boards.0, 0, 0, 0], ..Default::default() });
            if up > 0.01 { self.q(Quad { at: r, part: part(0.5), tint: [up; 4], c, clip, tex: [boards.0, 0, 0, 0], ..Default::default() }); }
        }
        let a = smooth((since - 0.75) / 0.5);
        if a > 0. { // what the chosen board does
            let c = at([744., 936., 430., 58.]);
            if let Some(s) = self.pic("stroke.webp") { self.q(Quad { at: c, tint: rgba(0xACCE5C, 0.95 * a), tex: [s.0, 0, 0, 0], ..Default::default() }); }
            let s = ACTIONS[self.sel].0;
            self.write(s, c[0] + c[2] / 2., y + 977. * k, 36. * k, 1.15, 0x16220E, a, 0.5, 9999.);
        }
        self.q(Quad { at: at(STALL), tex: [stall.0, 0, 0, 0], ..Default::default() });
        // the master himself
        let frame = if bow { ((t - 0.45).max(0.) * 60.) as usize } else { usize::MAX };
        if let (Some(m), Some(g)) = (self.master.as_mut(), self.gpu.as_mut()) {
            if let Some(tex) = m.at(g, frame) {
                let calm = if bow { smooth((t - 3.6) / 2.) } else { 1. }; // he breathes once he stands
                let breath = (t * std::f32::consts::TAU / 4.2).sin() * 0.0042 * calm;
                self.q(Quad { at: at(MASTER), a: [0., breath, 0., 0.], b: [0.40, 0.42, 0.46, 0.66], kind: 4, tex: [tex, 0, 0, 0], ..Default::default() });
            }
        }
        self.q(Quad { at: [x + 541. * k, y + 650. * k, 180. * k, 285. * k], tint: rgba(0xFAFAF0, 0.50), kind: 9, ..Default::default() }); // steam
        // what he says, for a moment
        if bow && t > 0.62 && t < 2.5 {
            if let Some(b) = self.pic("bubble.webp") {
                let (s, gone) = (t - 0.62, smooth((t - 2.12) / 0.3));
                let size = (1. - (-9. * s).exp() * ((9. * s).cos() + 0.5 * (9. * s).sin())) * (1. - 0.06 * gone);
                let a = smooth(s / 0.14) * (1. - gone);
                let (px, py) = (568., 749.); // it grows out of his mouth
                let r = |o: f32| at([px - 8. * size, py - 189. * size + o, 640. * size, 270. * size]);
                self.q(Quad { at: r(9.), tint: [0., 0., 0., 0.30 * a], tex: [b.0, 0, 0, 0], ..Default::default() });
                self.q(Quad { at: r(0.), tint: [a; 4], tex: [b.0, 0, 0, 0], ..Default::default() });
            }
        }
    }

    fn loading(&mut self, w: f32, h: f32, time: f32) {
        if self.period { self.stage_picture(w, h, 0.45); } else { self.layer(Still::Garden, w, h, [1.; 4]); self.pond(w, h, 0.); }
        let p = plan(w, h);
        if !self.period { self.name(&p); }
        let (x, y, k) = (if self.period { w / 2. } else { p.name.0 }, if w / h < 1.15 { h * 0.80 } else { h - 290. * p.k }, p.name_k);
        self.fill([x - 330. * k, y - 90. * k, 660. * k, 200. * k], rgba(0x081608, 0.30), 0., 120. * k);
        self.write("One moment, please", x, y, 42. * k, 0.9, 0xF2F7E6, 1., 0.5, w * 0.9);
        let (lx, lw, ly) = (x - 200. * k, 400. * k, y + 46. * k);
        self.fill([lx, ly, lw, (2. * k).max(1.)], rgba(0xA0B68C, 0.8), 0., 0.);
        // a stroke that wanders along the line
        let u = (time * 0.55).fract();
        let (a, b) = (smooth(u * 1.35 - 0.35), smooth(u * 1.35));
        self.fill([lx + lw * a, ly - 1.5 * k, lw * (b - a), (5. * k).max(2.)], rgba(0xD6EC8C, 1.), 2., 0.);
    }

    // ---------- the story stage
    fn stage_picture(&mut self, w: f32, h: f32, light: f32) {
        if let Some(s) = self.pic("stage.jpg") {
            let k = (w / s.1).max(h / s.2);
            let (vw, vh) = (w / k / s.1, h / k / s.2);
            self.q(Quad { at: [0., 0., w, h], part: [(1. - vw) * 0.5, (1. - vh) * 0.45, vw, vh], tint: [light, light, light, 1.], kind: 10, tex: [s.0, 0, 0, 0], ..Default::default() });
        }
    }
    fn stage(&mut self, w: f32, h: f32) {
        let Some((act, t, _)) = self.act else { return };
        let t = t.elapsed().as_secs_f32();
        let light = match act { Act::Begin => smooth(t / 0.9), Act::End => smooth(t / 0.9), Act::Leave => 1. - smooth((t - 2.4) / 1.0) };
        self.stage_picture(w, h, light);
        let lines: &[&str] = match act { Act::Begin => &["Gather round...", "your story is about to begin!"], Act::End => &["And that, my friends,", "is how the story ends."], Act::Leave => &["Leaving already?", "Come back soon!"] };
        let a = smooth((t - 0.8) / 0.45) * light;
        let k = (w / W).min(h / 1080.).max(0.35);
        let x = (w * 0.53).min(w - 680. * k);
        self.slip(lines, x, h * 0.08, 50. * k, -0.021, a);
    }

    /// A slip of paper with something written on it.
    fn slip(&mut self, lines: &[&str], x: f32, y: f32, size: f32, turn: f32, a: f32) {
        if a <= 0. { return; }
        let paper = self.pic("paper.jpg").map_or(0, |p| p.0);
        let (Some(t), Some(g)) = (self.text.as_mut(), self.gpu.as_mut()) else { return };
        let ls: Vec<Label> = lines.iter().map(|l| t.label(g, l, size, 1.)).collect();
        let (pad, row) = (size * 0.62, size * 1.32);
        let (w, h) = (ls.iter().map(|l| l.w).fold(0., f32::max) + pad * 2., row * ls.len() as f32 + pad * 0.95);
        let y = y + (1. - a) * size * 0.5;
        let c = [0., x + w / 2., y + h / 2., turn];
        self.q(Quad { at: [x - 8., y - 2., w + 16., h + 20.], tint: rgba(0x06100A, 0.42 * a), a: [0., 16., 0., 0.], c, kind: 1, ..Default::default() });
        self.q(Quad { at: [x, y, w, h], part: [0.1, 0.1, (w / 1100.).min(0.85), (h / 1300.).min(0.85)], tint: [a; 4], c, tex: [paper, 0, 0, 0], ..Default::default() });
        for (i, l) in ls.iter().enumerate() { self.put(l, x + w / 2., y + pad * 0.42 + row * i as f32 + size * 1.02, INK, a, 0.5, c, None); }
    }

    // ---------- the lady of the house
    fn visitor(&mut self, w: f32, h: f32) {
        let Some(v) = self.guest.as_ref() else { return };
        let (t, words) = (v.since.elapsed().as_secs_f32(), v.words);
        let end = if words.is_some() { 4.1 } else { 5.05 };
        let inside = smooth((t - 0.1) / 0.75) * (1. - smooth((t - end) / 0.5));
        let gh = (h * 0.66).min(w * 0.55);
        let gw = gh * 4. / 3.;
        // Without a wink she only smiles and sways: the first moments, there and back.
        let f = if words.is_some() { let p = (t * 24.) % 72.; if p < 36. { p } else { 72. - p } } else { (t * 60. - 24.).max(0.) } as usize;
        let tex = { let (Some(g), Some(c)) = (self.gpu.as_mut(), self.guest.as_mut().and_then(|g| g.clip.as_mut())) else { return }; if words.is_some() { c.loops(g, f) } else { c.at(g, f) } };
        let Some(tex) = tex else { return };
        let x = -gw * 0.03 - gw * 0.80 * (1. - inside);
        if inside <= 0. { return; }
        self.fill([x - gw * 0.05, h - gh * 0.75, gw * 0.95, gh], rgba(0x020A08, 0.30 * inside), 0., gh * 0.25);
        self.q(Quad { at: [x, h - gh, gw, gh], tint: [1.0, 0.97, 0.94, 1.], tex: [tex, 0, 0, 0], ..Default::default() });
        let (sx, sy, size) = (x + gw * 0.725, h - gh * 0.96, gh * 0.088);
        let on = |from: f32, to: f32| smooth((t - from) / 0.28) * (1. - smooth((t - to) / 0.28));
        match words {
            Some(s) => { let l: Vec<&str> = s.split('\n').collect(); self.slip(&l, sx, sy, size * 0.86, -0.02, on(0.7, 3.9)); }
            None => { self.slip(&["Ohohoho~"], sx, sy, size * 1.15, -0.05, on(2.2, 3.95)); self.slip(&["Enjoy!"], sx, sy, size * 1.3, 0.04, on(4.15, 5.0)); }
        }
    }

    // ---------- to the next channel or video
    fn side_buttons(&mut self, w: f32, h: f32) {
        if !self.controls || h < 200. { for s in &mut self.sides { s.over = false; } return; }
        let r = (h * 0.045).max(20.);
        for i in 0..2 {
            if self.sides[i].name.is_empty() { self.sides[i].over = false; continue; }
            let (x, y) = (if i == 0 { r * 1.7 } else { w - r * 1.7 }, h / 2.);
            let over = (self.mouse.0 - x).powi(2) + (self.mouse.1 - y).powi(2) < (r * 1.25).powi(2);
            self.sides[i].over = over;
            self.fill([x - r * 1.04, y - r * 1.04, r * 2.08, r * 2.08], rgba(0xF4EFD8, 0.6), r * 1.04, 0.5);
            self.fill([x - r, y - r, r * 2., r * 2.], rgba(if over { 0x2F6B3A } else { 0x12261A }, if over { 0.95 } else { 0.72 }), r, 0.5);
            let d = if i == 0 { -1. } else { 1. };
            for s in [-1., 1.] { // the arrow: two strokes
                let (cx, cy) = (x + d * r * 0.05, y + s * r * 0.20);
                self.q(Quad { at: [cx - r * 0.34, cy - r * 0.055, r * 0.68, r * 0.11], tint: rgba(0xF6F8EA, 1.), a: [r * 0.05, 0.5, 0., 0.], c: [0., cx, cy, -d * s * 0.80], kind: 1, ..Default::default() });
            }
            if over {
                let n = self.sides[i].name.clone();
                let (Some(t), Some(g)) = (self.text.as_mut(), self.gpu.as_mut()) else { return };
                let lw = t.fit(g, &n, r * 0.72, 0.9, w * 0.5).w;
                let pw = lw + r * 0.9;
                let px = if i == 0 { x + r * 1.35 } else { x - r * 1.35 - pw };
                self.paper([px, y - r * 0.62, pw, r * 1.24], 1.);
                self.write(&n, px + pw / 2., y + r * 0.24, r * 0.72, 0.9, INK, 1., 0.5, w * 0.5);
            }
        }
    }
    fn paper(&mut self, at: [f32; 4], a: f32) {
        self.fill([at[0] - 6., at[1], at[2] + 12., at[3] + 12.], rgba(0x06100A, 0.40 * a), 2., 14.);
        let p = self.pic("paper.jpg").map_or(0, |p| p.0);
        self.q(Quad { at, part: [0., 0., (at[2] / 1100.).min(1.), (at[3] / 1300.).min(1.)], tint: if p == 0 { rgba(0xF6F7EC, a) } else { [a; 4] }, tex: [p, 0, 0, 0], ..Default::default() });
    }

    // ---------- menus
    fn measure(&self, m: &Menu, w: f32, h: f32) -> Sheet {
        let u = (h / 1200.).min(w / 1100.).max(0.42);
        let pw = (960. * u).min(w - 32.);
        let n = m.shown.len();
        let row = (if m.rows.len() > 8 { 84. } else if m.ticks() { 112. } else { 106. } * u).max(34.);
        let head = (if m.note.is_empty() && !m.search { 150. } else { 196. }) * u;
        let foot = if m.ticks() { 236. * u } else if m.entry { 130. * u } else { 30. * u };
        let max = h - 120. * u;
        let ph = (head + foot + row * n.max(1) as f32).min(max);
        let ph = if m.search { max.min(head + foot + row * m.rows.len().max(1) as f32) } else if m.entry { 400. * u } else { ph };
        let x = if w - pw < 400. * u { (w - pw) / 2. } else { w - pw - 80. * u };
        Sheet { u, x, y: ((h - ph) / 2.).min(70. * u).max(12.), w: pw, h: ph, row, head, foot }
    }
    pub fn in_menu(&self) -> bool {
        let (w, h) = self.size();
        self.menu.as_ref().is_some_and(|m| { let s = self.measure(m, w, h); let (x, y) = self.mouse; x >= s.x && x <= s.x + s.w && y >= s.y && y <= s.y + s.h })
    }
    /// The row under the mouse.
    pub fn menu_hit(&self) -> Option<usize> {
        let (w, h) = self.size();
        let m = self.menu.as_ref()?;
        let s = self.measure(m, w, h);
        let (x, y) = self.mouse;
        if x < s.x || x > s.x + s.w { return None; }
        if m.ticks() {
            let b = s.y + s.h - 186. * s.u;
            if y >= b && y <= b + 104. * s.u { return Some(m.shown.len() + if x > s.x + s.w * 0.79 { 1 } else { 0 }); }
        }
        let top = s.y + s.head;
        if y < top || y > s.y + s.h - s.foot { return None; }
        let i = ((y - top + m.scroll.max(0.)) / s.row) as usize;
        (i < m.shown.len()).then_some(i)
    }
    pub fn wheel_menu(&mut self, d: f32) {
        let (w, h) = self.size();
        let Some(m) = self.menu.as_ref() else { return };
        let s = self.measure(m, w, h);
        let most = (s.row * m.shown.len() as f32 - (s.h - s.head - s.foot)).max(0.);
        let m = self.menu.as_mut().unwrap();
        m.scroll = (m.scroll - d * s.row * 1.5).clamp(0., most);
        if let Some(i) = self.menu_hit() { self.menu.as_mut().unwrap().sel = i; } else { let m = self.menu.as_mut().unwrap(); let first = (m.scroll / s.row).ceil() as usize; let last = ((m.scroll + s.h - s.head - s.foot) / s.row) as usize; m.sel = m.sel.clamp(first, last.max(first + 1) - 1); }
        self.still_at = std::time::Instant::now() + std::time::Duration::from_secs(90);
        if let Some(w) = &self.window { w.request_redraw(); }
    }
    fn paper_menu(&mut self, w: f32, h: f32, garden: bool) {
        let a = smooth(self.menu_at.elapsed().as_secs_f32() / 0.26);
        if garden { let f = a * (1. - 0.28 * a); self.layer(Still::Blurred, w, h, [f, f, f, a]); } else { self.fill([0., 0., w, h], rgba(0x04100A, 0.45 * a), 0., 0.); }
        let m = self.menu.take().unwrap();
        let s = self.measure(&m, w, h);
        let u = s.u;
        let y0 = s.y + (1. - a) * 26. * u;
        self.fill([s.x - 20. * u, y0 - 4. * u, s.w + 40. * u, s.h + 46. * u], rgba(0x041006, 0.55 * a), 0., 44. * u);
        let p = self.pic("paper.jpg").map_or(0, |p| p.0);
        self.q(Quad { at: [s.x, y0, s.w, s.h], tint: if p == 0 { rgba(0xF6F7EC, a) } else { [a; 4] }, tex: [p, 0, 0, 0], ..Default::default() });
        let (l, r) = (s.x + 62. * u, s.x + s.w - 60. * u);
        let green = 0x34602A;
        let soft = 0x708270;
        let kw = if m.kana.is_empty() { 0. } else { self.write(&m.kana, r, y0 + 98. * u, 46. * u, 0.8, soft, a, 1., s.w * 0.4).w };
        self.write(&m.title, l, y0 + 100. * u, 58. * u, 1.25, PEN, a, 0., r - l - kw - 30. * u);
        let note = if m.search { if m.typed.is_empty() { if m.note.is_empty() { "Type to search".to_string() } else { m.note.clone() } } else { format!("{}_   {} found", m.typed, m.shown.len()) } } else { m.note.clone() };
        if !note.is_empty() { self.write(&note, l, y0 + 158. * u, 34. * u, if m.typed.is_empty() { 0.6 } else { 1. }, if m.typed.is_empty() { soft } else { green }, a, 0., r - l); }
        let (top, bottom) = (y0 + s.head, y0 + s.h - s.foot);
        let line = |me: &mut App, y: f32, clip: Option<[i32; 4]>| me.q(Quad { at: [s.x, y.round(), s.w, (2. * u).max(1.)], tint: rgba(0xB0C6BA, a), a: [0.; 4], kind: 1, clip, ..Default::default() });
        line(self, top, None);
        let mut m = m;
        if m.entry {
            let (size, by) = (42. * u, top + 92. * u);
            let shown = { let (t, max) = (self.text.as_mut().unwrap(), r - l - 20. * u); let mut s: String = m.typed.clone(); while t.width(&s, size) > max && s.chars().count() > 3 { let cut = (s.chars().count() / 12).max(1); s = s.chars().skip(cut).collect(); } s };
            let lw = if shown.is_empty() { 0. } else { self.write(&shown, l, by, size, 0.9, PEN, a, 0., 99999.).w };
            self.fill([l + lw + 4. * u, by - 36. * u, 3. * u, 46. * u], rgba(green, a * if (self.born.elapsed().as_millis() / 530) % 2 == 0 { 1. } else { 0.25 }), 0., 0.);
            line(self, by + 26. * u, None);
            self.write("Enter opens it, Esc goes back", l, y0 + s.h - 36. * u, 32. * u, 0.6, soft, a, 0., r - l);
            self.menu = Some(m);
            return;
        }
        // the chosen row stays in sight
        let (view, all) = (bottom - top, s.row * m.shown.len() as f32);
        let most = (all - view).max(0.);
        if m.scroll < 0. { m.scroll = (m.sel as f32 * s.row - view * 0.4).clamp(0., most); }
        if m.sel < m.shown.len() { let y = m.sel as f32 * s.row; m.scroll = m.scroll.max(y + s.row - view).min(y); }
        m.scroll = m.scroll.clamp(0., most);
        let clip = Some([s.x as i32, top as i32 + 1, s.w as i32, (bottom - top) as i32]);
        let size = (s.row * 0.395).min(43. * u).max(15.);
        let stroke = self.pic("stroke.webp").map_or(0, |p| p.0);
        for (i, ri) in m.shown.iter().enumerate() {
            let y = top + i as f32 * s.row - m.scroll;
            if y + s.row < top || y > bottom { continue; }
            let row = &m.rows[*ri];
            let base = y + s.row * 0.5 + size * 0.34;
            if i == m.sel { self.q(Quad { at: [s.x + 16. * u, y + s.row * 0.11, s.w - 32. * u, s.row * 0.80], tint: rgba(0xBEDC78, 0.9 * a), clip, tex: [stroke, 0, 0, 0], ..Default::default() }); }
            let mut x = l;
            if m.ticks() {
                if let Some(on) = row.tick {
                    let (b, c) = (42. * u, y + s.row * 0.5);
                    self.q(Quad { at: [l, c - b / 2., b, b], tint: rgba(0x465C4A, a), a: [8. * u, 0., 0., 0.], clip, kind: 1, ..Default::default() });
                    self.q(Quad { at: [l + 3. * u, c - b / 2. + 3. * u, b - 6. * u, b - 6. * u], tint: rgba(0xF6F7EC, a), a: [6. * u, 0., 0., 0.], clip, kind: 1, ..Default::default() });
                    if on { for (x0, y0, x1, y1) in [(4., -4., 20., 14.), (20., 14., 58., -38.)] {
                        let (ax, ay, bx, by) = (l + x0 * u, c + y0 * u, l + x1 * u, c + y1 * u);
                        let len = ((bx - ax).powi(2) + (by - ay).powi(2)).sqrt() + 7. * u;
                        let (mx, my) = ((ax + bx) / 2., (ay + by) / 2.);
                        self.q(Quad { at: [mx - len / 2., my - 4. * u, len, 8. * u], tint: rgba(0xAA241E, a), a: [3.5 * u, 0.6, 0., 0.], c: [0., mx, my, (by - ay).atan2(bx - ax)], clip, kind: 1, ..Default::default() });
                    } }
                }
                x += 74. * u;
            }
            let (Some(t), Some(g)) = (self.text.as_mut(), self.gpu.as_mut()) else { break };
            let value = (!row.value.is_empty()).then(|| t.fit(g, &row.value, size, 0.9, (r - l) * 0.46));
            let room = r - x - value.as_ref().map_or(0., |v| v.w + 30. * u);
            let main = t.fit(g, &row.text, size, 0.95, room);
            let kana = (!row.kana.is_empty()).then(|| t.label(g, &row.kana, size * 0.69, 0.7)).filter(|k| main.w + 26. * u + k.w < room);
            self.put(&main, x, base, PEN, a, 0., [0.; 4], clip);
            if let Some(k) = kana { self.put(&k, x + main.w + 26. * u, base, if row.tick.is_none() && m.ticks() { green } else if i == m.sel { 0x546F46 } else { soft }, a, 0., [0.; 4], clip); }
            if let Some(v) = value { self.put(&v, r, base, if m.ticks() { PEN } else { green }, a, 1., [0.; 4], clip); }
            if y + s.row < bottom - 2. || m.ticks() { line(self, y + s.row, clip); }
        }
        if m.shown.is_empty() { self.write(if m.rows.is_empty() { "Nothing here yet" } else { "Nothing found" }, l, top + s.row * 0.5 + size * 0.34, size, 0.8, soft, a, 0., r - l); }
        if most > 3. { // how far down the list we are
            let (th, tw) = ((view * view / all).max(40. * u), 7. * u);
            self.fill([s.x + s.w - 18. * u, top + 8. * u + (view - th - 16. * u) * m.scroll / most, tw, th], rgba(0x8FB04E, 0.9 * a), tw / 2., 0.5);
        }
        self.menu = Some(m);
        if let Some(t) = self.size_text() {
            let m = self.menu.as_ref().unwrap();
            let (n, sel, by) = (m.shown.len(), m.sel, y0 + s.h - 186. * u);
            let on = m.ticked().0 > 0;
            self.fill([s.x + 40. * u, by, s.w * 0.74, 100. * u], rgba(if on { if sel == n { 0xBC2C22 } else { 0xA4261F } } else { 0xC9CDBE }, a), 14. * u, 1.);
            self.write(&t, s.x + 92. * u, by + 65. * u, 43. * u, 1.1, if on { 0xFFFAEE } else { 0x5C6A5C }, a, 0., s.w * 0.68);
            self.write("Back", r, by + 65. * u, 42. * u, if sel == n + 1 { 1.3 } else { 0.9 }, if sel == n + 1 { green } else { PEN }, a, 1., s.w * 0.2);
            self.write("You can download any of them again later.", l, y0 + s.h - 38. * u, 31. * u, 0.6, soft, a, 0., r - l);
        }
    }

    // ---------- messages
    fn messages(&mut self, w: f32, h: f32) {
        let (text, since) = match &self.toast { Some(t) => (t.0.clone(), t.1.elapsed().as_secs_f32()), None if !self.note.is_empty() => (self.note.clone(), 9.), None if self.idle && !self.fetch.is_empty() => (self.fetch.clone(), 9.), _ => return };
        let a = smooth(since / 0.2);
        let wide = match &self.menu { Some(m) => self.measure(m, w, h).x - 40., None => w * 0.66 }; // never over a menu
        if wide < 220. { return; }
        let size = (30. * (h / 1200.).min(w / 1500.)).max(17.);
        let pad = size * 0.8;
        let (Some(t), Some(g)) = (self.text.as_mut(), self.gpu.as_mut()) else { return };
        let mut lines: Vec<String> = vec![];
        for l in text.lines() { // long lines are broken between words
            let mut now = String::new();
            for word in l.split(' ') {
                let next = if now.is_empty() { word.to_string() } else { format!("{now} {word}") };
                if t.width(&next, size) > wide - size * 2.6 && !now.is_empty() { lines.push(std::mem::replace(&mut now, word.to_string())); } else { now = next; }
            }
            lines.push(now);
        }
        let ls: Vec<Label> = lines.iter().take(6).map(|l| t.fit(g, l, size, 0.9, wide)).collect();
        let (pw, ph) = (ls.iter().map(|l| l.w).fold(0., f32::max) + pad * 2., ls.len() as f32 * size * 1.35 + pad * 0.9);
        let low = self.idle && self.menu.is_none() && w / h < 1.15; // the name is up there
        let (x, y) = (size * 0.9, if low { h - ph - size * 0.9 } else { size * 0.9 - (1. - a) * 10. });
        self.paper([x, y, pw, ph], a);
        for (i, l) in ls.iter().enumerate() { self.put(l, x + pad, y + pad * 0.38 + size * (1.06 + 1.35 * i as f32), INK, a, 0., [0.; 4], None); }
    }
}

struct Sheet { u: f32, x: f32, y: f32, w: f32, h: f32, row: f32, head: f32, foot: f32 }

fn board(p: &Plan, i: usize) -> [f32; 4] { [p.x + (716. + 121. * i as f32) * p.k, p.y + 580. * p.k, 110. * p.k, 337. * p.k] }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn fits_every_window() {
        for (w, h) in [(1920., 1080.), (1920., 1200.), (1366., 768.), (2560., 1080.), (3840., 2160.), (1280., 960.), (860., 1864.), (480., 320.), (1000., 1000.), (900., 1000.)] {
            let p = plan(w, h);
            let b = [board(&p, 0), board(&p, 3)];
            for r in b { assert!(r[0] >= 0. && r[0] + r[2] <= w + 1. && r[1] >= 0. && r[1] + r[3] <= h + 1., "{w}x{h}: {r:?}"); }
            let (nx, ny) = p.name; // the name is complete and does not touch the stall
            assert!(ny >= 0. && nx + 210. * p.name_k <= w + 1. && nx - 131. * p.name_k >= 0., "{w}x{h}: name {ny}");
            let stall = [p.x + STALL[0] * p.k, p.y + STALL[1] * p.k, p.x + (STALL[0] + STALL[2]) * p.k];
            assert!(nx - 131. * p.name_k > stall[2] || ny + 483. * p.name_k < stall[1], "{w}x{h}: the name is over the stall");
            assert!(p.y + 1002. * p.k < h, "{w}x{h}: the counter is not in sight");
        }
    }
}
