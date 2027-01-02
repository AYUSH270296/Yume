//! OpenGL, for the Mac (and for trying things on Linux).
use super::{Quad, Tex, SHADER};
use crate::mpv::{Mpv, RenderParam};
use glow::HasContext;
use glutin::{config::ConfigTemplateBuilder, context::{ContextApi, ContextAttributesBuilder, GlProfile, PossiblyCurrentContext, Version}, display::GetGlDisplay, prelude::*, surface::{Surface, SwapInterval, WindowSurface}};
use glutin_winit::{DisplayBuilder, GlWindow};
use std::ffi::{c_char, c_int, c_void, CStr, CString};
use std::num::NonZeroU32;
use winit::{event_loop::ActiveEventLoop, raw_window_handle::HasWindowHandle, window::{Window, WindowAttributes}};

#[derive(Clone, Copy)]
struct Program { id: glow::Program, u: glow::UniformLocation, flip: glow::UniformLocation }

struct Pic { id: glow::Texture, fbo: Option<glow::Framebuffer>, w: u32, h: u32, mip: bool }

pub struct Gpu {
    gl: glow::Context, surface: Surface<WindowSurface>, context: PossiblyCurrentContext,
    programs: [Option<Program>; 12], vao: glow::VertexArray, pics: Vec<Option<Pic>>, pub size: (u32, u32), target: Option<Tex>, time: f32,
    /// There is no graphics card: the processor draws everything.
    pub weak: bool,
}

const HEAD: &str = "#version 150\nuniform vec4 U[7]; uniform sampler2D T0; uniform sampler2D T1; uniform sampler2D T2; uniform sampler2D T3;\n#define TEX(t,p) texture(t, p)\n#define TEXL(t,p) textureLod(t, p, 0.0)\n#define TEXM(t,p,l) textureLod(t, p, l)\n";
const VERTEX: &str = "#version 150\nuniform vec4 U[7]; uniform float flip; out vec2 uv; out vec2 at;\nvoid main() { at = vec2(float(gl_VertexID & 1), float(gl_VertexID >> 1)); uv = U[1].xy + at * U[1].zw;\n vec2 q = U[0].xy + at * U[0].zw - U[5].yz; float s = sin(U[5].w), c = cos(U[5].w); if (s != 0.0) q = vec2(q.x * c - q.y * s, q.x * s + q.y * c);\n vec2 p = (q + U[5].yz) / U[6].xy * 2.0 - 1.0; gl_Position = vec4(p.x, p.y * flip, 0.0, 1.0); }";

#[repr(C)]
struct GlInit { get: unsafe extern "C" fn(*mut c_void, *const c_char) -> *mut c_void, ctx: *mut c_void }
#[repr(C)]
struct GlFbo { fbo: c_int, w: c_int, h: c_int, format: c_int }

unsafe extern "C" fn proc(ctx: *mut c_void, name: *const c_char) -> *mut c_void {
    (*(ctx as *const PossiblyCurrentContext)).display().get_proc_address(CStr::from_ptr(name)) as *mut c_void
}

impl Gpu {
    pub fn new(el: &ActiveEventLoop, attrs: WindowAttributes) -> Result<(Gpu, Window), String> {
        let e = |x: &dyn std::fmt::Display| format!("The graphics could not be started: {x}");
        let (window, config) = DisplayBuilder::new().with_window_attributes(Some(attrs))
            .build(el, ConfigTemplateBuilder::new().with_alpha_size(0), |mut c| c.next().unwrap()).map_err(|x| e(&x))?;
        let window = window.ok_or("no window")?;
        let raw = window.window_handle().map_err(|x| e(&x))?.as_raw();
        let display = config.display();
        let ca = ContextAttributesBuilder::new().with_profile(GlProfile::Core).with_context_api(ContextApi::OpenGl(Some(Version::new(3, 2)))).build(Some(raw));
        let context = unsafe { display.create_context(&config, &ca) }.map_err(|x| e(&x))?;
        let sa = window.build_surface_attributes(Default::default()).map_err(|x| e(&x))?;
        let surface = unsafe { display.create_window_surface(&config, &sa) }.map_err(|x| e(&x))?;
        let context = context.make_current(&surface).map_err(|x| e(&x))?;
        let _ = surface.set_swap_interval(&context, SwapInterval::Wait(NonZeroU32::MIN));
        let gl = unsafe { glow::Context::from_loader_function_cstr(|s| display.get_proc_address(s)) };
        let s = window.inner_size();
        unsafe {
            let name = gl.get_parameter_string(glow::RENDERER).to_lowercase();
            let weak = ["software", "llvmpipe", "swiftshader"].iter().any(|n| name.contains(n));
            let vao = gl.create_vertex_array().map_err(|x| e(&x))?;
            gl.bind_vertex_array(Some(vao));
            let mut g = Gpu { gl, surface, context, programs: [None; 12], vao, pics: vec![], size: (s.width, s.height), target: None, time: 0., weak };
            g.texture(1, 1, &[255; 4], false);
            for k in [0, 1, 2, 4, 9] { g.program(k)?; } // what the start screen needs
            Ok((g, window))
        }
    }
    fn program(&mut self, kind: usize) -> Result<Program, String> {
        if let Some(p) = self.programs[kind] { return Ok(p); }
        let gl = &self.gl;
        let p = unsafe {
            let id = gl.create_program()?;
            let frag = format!("{HEAD}#define KIND {kind}\nin vec2 uv; in vec2 at; out vec4 color;\n{SHADER}\nvoid main() {{ color = paint(uv, at); }}");
            for (what, src) in [(glow::VERTEX_SHADER, VERTEX), (glow::FRAGMENT_SHADER, frag.as_str())] {
                let sh = gl.create_shader(what)?;
                gl.shader_source(sh, src); gl.compile_shader(sh);
                if !gl.get_shader_compile_status(sh) { return Err(gl.get_shader_info_log(sh)); }
                gl.attach_shader(id, sh);
            }
            gl.link_program(id);
            if !gl.get_program_link_status(id) { return Err(gl.get_program_info_log(id)); }
            gl.use_program(Some(id));
            for (i, n) in ["T0", "T1", "T2", "T3"].iter().enumerate() { gl.uniform_1_i32(gl.get_uniform_location(id, n).as_ref(), i as i32); }
            Program { id, u: gl.get_uniform_location(id, "U").ok_or("no U")?, flip: gl.get_uniform_location(id, "flip").ok_or("no flip")? }
        };
        self.programs[kind] = Some(p);
        Ok(p)
    }
    fn put(&mut self, p: Pic) -> Tex {
        if let Some(i) = self.pics.iter().skip(1).position(|x| x.is_none()) { self.pics[i + 1] = Some(p); return i + 1; }
        self.pics.push(Some(p));
        self.pics.len() - 1
    }
    /// A new picture from colours that are already multiplied with their alpha.
    pub fn texture(&mut self, w: u32, h: u32, data: &[u8], mip: bool) -> Tex {
        unsafe {
            let id = self.gl.create_texture().unwrap();
            let gl = &self.gl;
            gl.bind_texture(glow::TEXTURE_2D, Some(id));
            gl.tex_image_2d(glow::TEXTURE_2D, 0, glow::RGBA8 as i32, w as i32, h as i32, 0, glow::RGBA, glow::UNSIGNED_BYTE, glow::PixelUnpackData::Slice((!data.is_empty()).then_some(data)));
            gl.tex_parameter_i32(glow::TEXTURE_2D, glow::TEXTURE_MIN_FILTER, if mip { glow::LINEAR_MIPMAP_LINEAR } else { glow::LINEAR } as i32);
            gl.tex_parameter_i32(glow::TEXTURE_2D, glow::TEXTURE_MAG_FILTER, glow::LINEAR as i32);
            gl.tex_parameter_i32(glow::TEXTURE_2D, glow::TEXTURE_WRAP_S, glow::CLAMP_TO_EDGE as i32);
            gl.tex_parameter_i32(glow::TEXTURE_2D, glow::TEXTURE_WRAP_T, glow::CLAMP_TO_EDGE as i32);
            if mip { gl.generate_mipmap(glow::TEXTURE_2D); }
            self.put(Pic { id, fbo: None, w, h, mip })
        }
    }
    pub fn update(&mut self, t: Tex, data: &[u8]) {
        let Some(Some(p)) = self.pics.get(t) else { return };
        unsafe {
            self.gl.bind_texture(glow::TEXTURE_2D, Some(p.id));
            self.gl.tex_sub_image_2d(glow::TEXTURE_2D, 0, 0, 0, p.w as i32, p.h as i32, glow::RGBA, glow::UNSIGNED_BYTE, glow::PixelUnpackData::Slice(Some(data)));
            if p.mip { self.gl.generate_mipmap(glow::TEXTURE_2D); }
        }
    }
    /// A picture that can be drawn into.
    pub fn canvas(&mut self, w: u32, h: u32) -> Tex {
        let t = self.texture(w.max(1), h.max(1), &[], false);
        unsafe {
            let f = self.gl.create_framebuffer().unwrap();
            self.gl.bind_framebuffer(glow::FRAMEBUFFER, Some(f));
            self.gl.framebuffer_texture_2d(glow::FRAMEBUFFER, glow::COLOR_ATTACHMENT0, glow::TEXTURE_2D, self.pics[t].as_ref().map(|p| p.id), 0);
            self.pics[t].as_mut().unwrap().fbo = Some(f);
            self.gl.disable(glow::SCISSOR_TEST); self.gl.clear_color(0., 0., 0., 0.); self.gl.clear(glow::COLOR_BUFFER_BIT); // new memory holds noise
        }
        t
    }
    pub fn free(&mut self, t: Tex) {
        if t == 0 { return; }
        if let Some(p) = self.pics.get_mut(t).and_then(|p| p.take()) { unsafe { if let Some(f) = p.fbo { self.gl.delete_framebuffer(f); } self.gl.delete_texture(p.id); } }
    }
    pub fn resize(&mut self, w: u32, h: u32) {
        self.size = (w.max(1), h.max(1));
        self.surface.resize(&self.context, NonZeroU32::new(self.size.0).unwrap(), NonZeroU32::new(self.size.1).unwrap());
    }
    pub fn player(&self, mpv: &mut Mpv, f: unsafe extern "C" fn(*mut c_void), data: *mut c_void) -> Result<(), String> {
        let api = CString::new("opengl").unwrap();
        let mut init = GlInit { get: proc, ctx: &self.context as *const _ as *mut c_void };
        let mut adv: c_int = 1;
        mpv.render_init(&mut [RenderParam { kind: 1, data: api.as_ptr() as *mut c_void }, RenderParam { kind: 2, data: &mut init as *mut _ as *mut c_void },
            RenderParam { kind: 10, data: &mut adv as *mut _ as *mut c_void }, RenderParam { kind: 0, data: std::ptr::null_mut() }], f, data)
    }
    pub fn play(&mut self, mpv: &Mpv, t: Tex) {
        let Some(Some(p)) = self.pics.get(t) else { return };
        let (mut fbo, mut flip, mut block) = (GlFbo { fbo: p.fbo.map_or(0, |f| f.0.get() as c_int), w: p.w as c_int, h: p.h as c_int, format: 0 }, 0 as c_int, 0 as c_int);
        mpv.render(&mut [RenderParam { kind: 3, data: &mut fbo as *mut _ as *mut c_void }, RenderParam { kind: 4, data: &mut flip as *mut _ as *mut c_void },
            RenderParam { kind: 12, data: &mut block as *mut _ as *mut c_void }, RenderParam { kind: 0, data: std::ptr::null_mut() }]);
    }
    /// Starts a new picture of the window.
    pub fn begin(&mut self, time: f32) { self.time = time; self.onto(None); unsafe { self.gl.clear_color(0.02, 0.05, 0.03, 1.0); self.gl.clear(glow::COLOR_BUFFER_BIT); } }
    pub fn onto(&mut self, t: Option<Tex>) {
        self.target = t;
        unsafe {
            let gl = &self.gl;
            let (f, w, h) = match t.and_then(|t| self.pics[t].as_ref()) { Some(p) => (p.fbo, p.w, p.h), None => (None, self.size.0, self.size.1) };
            gl.bind_framebuffer(glow::FRAMEBUFFER, f);
            gl.viewport(0, 0, w as i32, h as i32);
            gl.bind_vertex_array(Some(self.vao)); // the player leaves its own behind
            gl.disable(glow::DEPTH_TEST); gl.disable(glow::CULL_FACE); gl.disable(glow::SCISSOR_TEST); gl.disable(glow::FRAMEBUFFER_SRGB);
            gl.color_mask(true, true, true, true);
            gl.enable(glow::BLEND); gl.blend_equation(glow::FUNC_ADD); gl.blend_func(glow::ONE, glow::ONE_MINUS_SRC_ALPHA);
        }
    }
    pub fn draw(&mut self, q: &Quad) {
        let Ok(p) = self.program(q.kind as usize) else { return };
        unsafe {
            let gl = &self.gl;
            gl.use_program(Some(p.id));
            let (w, h) = match self.target.and_then(|t| self.pics[t].as_ref()) { Some(p) => (p.w, p.h), None => self.size };
            for (i, t) in q.tex.iter().enumerate() {
                gl.active_texture(glow::TEXTURE0 + i as u32);
                gl.bind_sampler(i as u32, None);
                gl.bind_texture(glow::TEXTURE_2D, self.pics.get(*t).and_then(|p| p.as_ref()).map(|p| p.id));
            }
            gl.active_texture(glow::TEXTURE0);
            match q.clip {
                Some([x, y, cw, ch]) => { gl.enable(glow::SCISSOR_TEST); gl.scissor(x, if self.target.is_none() { h as i32 - y - ch } else { y }, cw.max(0), ch.max(0)); }
                None => gl.disable(glow::SCISSOR_TEST),
            }
            let mut u = [0f32; 28];
            for (i, v) in [q.at, q.part, q.tint, q.a, q.b, q.c, [w as f32, h as f32, self.time, q.kind as f32]].iter().enumerate() { u[i * 4..i * 4 + 4].copy_from_slice(v); }
            gl.uniform_4_f32_slice(Some(&p.u), &u);
            gl.uniform_1_f32(Some(&p.flip), if self.target.is_none() { -1.0 } else { 1.0 });
            gl.draw_arrays(glow::TRIANGLE_STRIP, 0, 4);
        }
    }
    /// Waits until everything is really drawn, for measuring.
    pub fn finish(&self) { unsafe { self.gl.finish(); } }
    pub fn present(&mut self) { let _ = self.surface.swap_buffers(&self.context); }
    /// The window as it looks now, for checks.
    pub fn grab(&self) -> Vec<u8> {
        let (w, h) = self.size;
        let mut b = vec![0u8; (w * h * 4) as usize];
        unsafe { self.gl.bind_framebuffer(glow::FRAMEBUFFER, None); self.gl.read_pixels(0, 0, w as i32, h as i32, glow::RGBA, glow::UNSIGNED_BYTE, glow::PixelPackData::Slice(Some(&mut b))); }
        (0..h as usize).rev().flat_map(|y| b[y * w as usize * 4..(y + 1) * w as usize * 4].to_vec()).collect()
    }
}
