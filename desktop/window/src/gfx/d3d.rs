//! Direct3D 11, for Windows. The video stays on the graphics chip from decoding to the screen.
use super::{Quad, Tex, SHADER};
use crate::mpv::{Mpv, RenderParam};
use std::ffi::{c_int, c_void, CString};
use windows::{core::{Interface, PCSTR}, Win32::{Foundation::{HMODULE, HWND}, Graphics::{Direct3D::{Fxc::D3DCompile, *}, Direct3D11::*, Dxgi::{Common::*, *}}}};
use winit::{event_loop::ActiveEventLoop, raw_window_handle::{HasWindowHandle, RawWindowHandle}, window::{Window, WindowAttributes}};

struct Pic { tex: ID3D11Texture2D, srv: ID3D11ShaderResourceView, rtv: Option<ID3D11RenderTargetView>, w: u32, h: u32, mip: bool }

pub struct Gpu {
    dev: ID3D11Device, ctx: ID3D11DeviceContext, swap: IDXGISwapChain1, back: Option<ID3D11RenderTargetView>,
    vs: ID3D11VertexShader, ps: [Option<ID3D11PixelShader>; 12], cb: ID3D11Buffer, blend: ID3D11BlendState, raster: ID3D11RasterizerState, sampler: ID3D11SamplerState,
    pics: Vec<Option<Pic>>, pub size: (u32, u32), target: Option<Tex>, time: f32,
    /// There is no graphics card: the processor draws everything.
    pub weak: bool,
}

const HEAD: &str = "cbuffer P : register(b0) { float4 U[7]; };\nTexture2D T0 : register(t0); Texture2D T1 : register(t1); Texture2D T2 : register(t2); Texture2D T3 : register(t3); SamplerState S : register(s0);\n\
#define vec2 float2\n#define vec3 float3\n#define vec4 float4\n#define mix lerp\n#define fract frac\n#define TEX(t,p) t.Sample(S, p)\n#define TEXL(t,p) t.SampleLevel(S, p, 0.0)\n#define TEXM(t,p,l) t.SampleLevel(S, p, l)\n\
struct V { float4 pos : SV_Position; float2 uv : TEXCOORD0; float2 at : TEXCOORD1; };\n";
const MAINS: &str = "\nV vs(uint i : SV_VertexID) { V o; o.at = float2(float(i & 1), float(i >> 1)); o.uv = U[1].xy + o.at * U[1].zw;\n float2 q = U[0].xy + o.at * U[0].zw - U[5].yz; float s = sin(U[5].w), c = cos(U[5].w); if (s != 0.0) q = float2(q.x * c - q.y * s, q.x * s + q.y * c);\n float2 p = (q + U[5].yz) / U[6].xy * 2.0 - 1.0; o.pos = float4(p.x, -p.y, 0.0, 1.0); return o; }\n\
float4 ps(V v) : SV_Target { return paint(v.uv, v.at); }\n";

#[repr(C)]
struct D3dInit { device: *mut c_void }
#[repr(C)]
struct D3dFbo { tex: *mut c_void }

fn compile(entry: &str, target: &str, kind: usize) -> Result<ID3DBlob, String> {
    let src = format!("{HEAD}#define KIND {kind}\n{SHADER}{MAINS}");
    let (e, t) = (CString::new(entry).unwrap(), CString::new(target).unwrap());
    let (mut code, mut msg) = (None, None);
    let r = unsafe { D3DCompile(src.as_ptr() as *const c_void, src.len(), PCSTR::null(), None, None, PCSTR(e.as_ptr() as *const u8), PCSTR(t.as_ptr() as *const u8), 1 << 15, 0, &mut code, Some(&mut msg)) };
    match (r, code) {
        (Ok(()), Some(c)) => Ok(c),
        (r, _) => Err(msg.map(|m: ID3DBlob| unsafe { String::from_utf8_lossy(std::slice::from_raw_parts(m.GetBufferPointer() as *const u8, m.GetBufferSize())).into_owned() }).unwrap_or_else(|| format!("{r:?}"))),
    }
}
fn bytes(b: &ID3DBlob) -> &[u8] { unsafe { std::slice::from_raw_parts(b.GetBufferPointer() as *const u8, b.GetBufferSize()) } }

impl Gpu {
    pub fn new(el: &ActiveEventLoop, attrs: WindowAttributes) -> Result<(Gpu, Window), String> {
        let window = el.create_window(attrs).map_err(|e| e.to_string())?;
        let hwnd = match window.window_handle().map_err(|e| e.to_string())?.as_raw() { RawWindowHandle::Win32(h) => HWND(h.hwnd.get() as *mut c_void), _ => return Err("no window".into()) };
        let s = window.inner_size();
        let g = unsafe { Self::start(hwnd, s.width.max(1), s.height.max(1)) }.map_err(|e| format!("The graphics could not be started: {e}"))?;
        Ok((g, window))
    }
    unsafe fn start(hwnd: HWND, w: u32, h: u32) -> Result<Gpu, String> {
        let er = |e: windows::core::Error| e.to_string();
        let (mut dev, mut ctx) = (None, None);
        let levels = [D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0, D3D_FEATURE_LEVEL_10_1, D3D_FEATURE_LEVEL_10_0];
        let (mut last, mut weak) = (Ok(()), false);
        for (kind, flags) in [(D3D_DRIVER_TYPE_HARDWARE, D3D11_CREATE_DEVICE_BGRA_SUPPORT | D3D11_CREATE_DEVICE_VIDEO_SUPPORT), (D3D_DRIVER_TYPE_HARDWARE, D3D11_CREATE_DEVICE_BGRA_SUPPORT), (D3D_DRIVER_TYPE_WARP, D3D11_CREATE_DEVICE_BGRA_SUPPORT)] {
            last = D3D11CreateDevice(None, kind, HMODULE::default(), flags, Some(&levels), D3D11_SDK_VERSION, Some(&mut dev), None, Some(&mut ctx)).map_err(er);
            weak = kind == D3D_DRIVER_TYPE_WARP;
            if last.is_ok() { break; }
        }
        last?;
        let (dev, ctx): (ID3D11Device, ID3D11DeviceContext) = (dev.ok_or("no device")?, ctx.ok_or("no device")?);
        let dxgi: IDXGIDevice1 = dev.cast().map_err(er)?;
        let _ = dxgi.SetMaximumFrameLatency(1);
        let factory: IDXGIFactory2 = dxgi.GetAdapter().map_err(er)?.GetParent().map_err(er)?;
        let mut d = DXGI_SWAP_CHAIN_DESC1 { Width: w, Height: h, Format: DXGI_FORMAT_B8G8R8A8_UNORM, SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 }, BufferUsage: DXGI_USAGE_RENDER_TARGET_OUTPUT, BufferCount: 2,
            Scaling: DXGI_SCALING_NONE, SwapEffect: DXGI_SWAP_EFFECT_FLIP_DISCARD, AlphaMode: DXGI_ALPHA_MODE_IGNORE, ..Default::default() };
        let swap = factory.CreateSwapChainForHwnd(&dev, hwnd, &d, None, None).or_else(|_| {
            d.SwapEffect = DXGI_SWAP_EFFECT_DISCARD; d.Scaling = DXGI_SCALING_STRETCH; d.AlphaMode = DXGI_ALPHA_MODE_UNSPECIFIED; d.BufferCount = 1;
            factory.CreateSwapChainForHwnd(&dev, hwnd, &d, None, None)
        }).map_err(er)?;
        let _ = factory.MakeWindowAssociation(hwnd, DXGI_MWA_NO_ALT_ENTER | DXGI_MWA_NO_WINDOW_CHANGES);
        let v = compile("vs", "vs_4_0", 0)?;
        let (mut vs, mut cb, mut blend, mut raster, mut sampler) = (None, None, None, None, None);
        dev.CreateVertexShader(bytes(&v), None, Some(&mut vs)).map_err(er)?;
        dev.CreateBuffer(&D3D11_BUFFER_DESC { ByteWidth: 112, Usage: D3D11_USAGE_DYNAMIC, BindFlags: D3D11_BIND_CONSTANT_BUFFER.0 as u32, CPUAccessFlags: D3D11_CPU_ACCESS_WRITE.0 as u32, ..Default::default() }, None, Some(&mut cb)).map_err(er)?;
        let mut b = D3D11_BLEND_DESC::default();
        b.RenderTarget[0] = D3D11_RENDER_TARGET_BLEND_DESC { BlendEnable: true.into(), SrcBlend: D3D11_BLEND_ONE, DestBlend: D3D11_BLEND_INV_SRC_ALPHA, BlendOp: D3D11_BLEND_OP_ADD, SrcBlendAlpha: D3D11_BLEND_ONE, DestBlendAlpha: D3D11_BLEND_INV_SRC_ALPHA, BlendOpAlpha: D3D11_BLEND_OP_ADD, RenderTargetWriteMask: 15 };
        dev.CreateBlendState(&b, Some(&mut blend)).map_err(er)?;
        dev.CreateRasterizerState(&D3D11_RASTERIZER_DESC { FillMode: D3D11_FILL_SOLID, CullMode: D3D11_CULL_NONE, ScissorEnable: true.into(), DepthClipEnable: true.into(), ..Default::default() }, Some(&mut raster)).map_err(er)?;
        dev.CreateSamplerState(&D3D11_SAMPLER_DESC { Filter: D3D11_FILTER_MIN_MAG_MIP_LINEAR, AddressU: D3D11_TEXTURE_ADDRESS_CLAMP, AddressV: D3D11_TEXTURE_ADDRESS_CLAMP, AddressW: D3D11_TEXTURE_ADDRESS_CLAMP, MaxLOD: f32::MAX, ..Default::default() }, Some(&mut sampler)).map_err(er)?;
        let mut g = Gpu { dev, ctx, swap, back: None, vs: vs.unwrap(), ps: [const { None }; 12], cb: cb.unwrap(), blend: blend.unwrap(), raster: raster.unwrap(), sampler: sampler.unwrap(), pics: vec![], size: (w, h), target: None, weak, time: 0. };
        g.texture(1, 1, &[255; 4], false);
        for k in [0, 1, 2, 4, 9] { g.shader(k)?; } // what the start screen needs
        Ok(g)
    }
    fn shader(&mut self, kind: usize) -> Result<ID3D11PixelShader, String> {
        if self.ps[kind].is_none() {
            let b = compile("ps", "ps_4_0", kind)?;
            unsafe { self.dev.CreatePixelShader(bytes(&b), None, Some(&mut self.ps[kind])) }.map_err(|e| e.to_string())?;
        }
        self.ps[kind].clone().ok_or("no shader".into())
    }
    fn make(&mut self, w: u32, h: u32, data: &[u8], mip: bool, canvas: bool) -> Tex {
        unsafe {
            let bind = D3D11_BIND_SHADER_RESOURCE.0 | if mip || canvas { D3D11_BIND_RENDER_TARGET.0 } else { 0 };
            let d = D3D11_TEXTURE2D_DESC { Width: w, Height: h, MipLevels: if mip { 0 } else { 1 }, ArraySize: 1, Format: DXGI_FORMAT_R8G8B8A8_UNORM, SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 }, Usage: D3D11_USAGE_DEFAULT,
                BindFlags: bind as u32, CPUAccessFlags: 0, MiscFlags: if mip { D3D11_RESOURCE_MISC_GENERATE_MIPS.0 as u32 } else { 0 } };
            let (mut tex, mut srv, mut rtv) = (None, None, None);
            if self.dev.CreateTexture2D(&d, None, Some(&mut tex)).is_err() { return 0; }
            let tex: ID3D11Texture2D = tex.unwrap();
            let _ = self.dev.CreateShaderResourceView(&tex, None, Some(&mut srv));
            if canvas { let _ = self.dev.CreateRenderTargetView(&tex, None, Some(&mut rtv)); }
            let Some(srv) = srv else { return 0 };
            let p = Pic { tex, srv, rtv, w, h, mip };
            let t = match self.pics.iter().skip(1).position(|x| x.is_none()) { Some(i) => { self.pics[i + 1] = Some(p); i + 1 } None => { self.pics.push(Some(p)); self.pics.len() - 1 } };
            if !data.is_empty() { self.update(t, data); }
            t
        }
    }
    pub fn texture(&mut self, w: u32, h: u32, data: &[u8], mip: bool) -> Tex { self.make(w, h, data, mip, false) }
    pub fn canvas(&mut self, w: u32, h: u32) -> Tex { self.make(w.max(1), h.max(1), &[], false, true) }
    pub fn update(&mut self, t: Tex, data: &[u8]) {
        let Some(Some(p)) = self.pics.get(t) else { return };
        unsafe { self.ctx.UpdateSubresource(&p.tex, 0, None, data.as_ptr() as *const c_void, p.w * 4, 0); if p.mip { self.ctx.GenerateMips(&p.srv); } }
    }
    pub fn free(&mut self, t: Tex) { if t != 0 { if let Some(p) = self.pics.get_mut(t) { *p = None; } } }
    pub fn resize(&mut self, w: u32, h: u32) {
        if (w, h) == self.size || w == 0 || h == 0 { return; }
        self.size = (w, h);
        self.back = None;
        unsafe { self.ctx.OMSetRenderTargets(None, None); self.ctx.ClearState(); let _ = self.swap.ResizeBuffers(0, w, h, DXGI_FORMAT_UNKNOWN, DXGI_SWAP_CHAIN_FLAG(0)); }
    }
    pub fn player(&self, mpv: &mut Mpv, f: unsafe extern "C" fn(*mut c_void), data: *mut c_void) -> Result<(), String> {
        let api = CString::new("d3d11").unwrap();
        let mut init = D3dInit { device: self.dev.as_raw() };
        let mut adv: c_int = 1;
        mpv.render_init(&mut [RenderParam { kind: 1, data: api.as_ptr() as *mut c_void }, RenderParam { kind: 21, data: &mut init as *mut _ as *mut c_void },
            RenderParam { kind: 10, data: &mut adv as *mut _ as *mut c_void }, RenderParam { kind: 0, data: std::ptr::null_mut() }], f, data)
    }
    pub fn play(&mut self, mpv: &Mpv, t: Tex) {
        let Some(Some(p)) = self.pics.get(t) else { return };
        unsafe { self.ctx.ClearState(); }
        let (mut fbo, mut block) = (D3dFbo { tex: p.tex.as_raw() }, 0 as c_int);
        mpv.render(&mut [RenderParam { kind: 22, data: &mut fbo as *mut _ as *mut c_void }, RenderParam { kind: 12, data: &mut block as *mut _ as *mut c_void }, RenderParam { kind: 0, data: std::ptr::null_mut() }]);
    }
    pub fn begin(&mut self, time: f32) {
        self.time = time;
        unsafe {
            if self.back.is_none() { if let Ok(b) = self.swap.GetBuffer::<ID3D11Texture2D>(0) { let _ = self.dev.CreateRenderTargetView(&b, None, Some(&mut self.back)); } }
            self.onto(None);
            if let Some(b) = &self.back { self.ctx.ClearRenderTargetView(b, &[0.02, 0.05, 0.03, 1.0]); }
        }
    }
    pub fn onto(&mut self, t: Option<Tex>) {
        self.target = t;
        unsafe {
            let c = &self.ctx;
            c.ClearState();
            let (v, w, h) = match t.and_then(|t| self.pics[t].as_ref()) { Some(p) => (p.rtv.clone(), p.w, p.h), None => (self.back.clone(), self.size.0, self.size.1) };
            c.OMSetRenderTargets(Some(&[v]), None);
            c.OMSetBlendState(&self.blend, None, u32::MAX);
            c.RSSetState(&self.raster);
            c.RSSetViewports(Some(&[D3D11_VIEWPORT { Width: w as f32, Height: h as f32, MaxDepth: 1.0, ..Default::default() }]));
            c.IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP);
            c.VSSetShader(&self.vs, None);
            c.VSSetConstantBuffers(0, Some(&[Some(self.cb.clone())])); c.PSSetConstantBuffers(0, Some(&[Some(self.cb.clone())]));
            c.PSSetSamplers(0, Some(&[Some(self.sampler.clone())]));
        }
    }
    pub fn draw(&mut self, q: &Quad) {
        let Ok(p) = self.shader(q.kind as usize) else { return };
        unsafe {
            self.ctx.PSSetShader(&p, None);
            let (w, h) = match self.target.and_then(|t| self.pics[t].as_ref()) { Some(p) => (p.w, p.h), None => self.size };
            let views: Vec<_> = q.tex.iter().map(|t| self.pics.get(*t).and_then(|p| p.as_ref()).map(|p| p.srv.clone())).collect();
            self.ctx.PSSetShaderResources(0, Some(&views));
            let [x, y, cw, ch] = q.clip.unwrap_or([0, 0, w as i32, h as i32]);
            self.ctx.RSSetScissorRects(Some(&[windows::Win32::Foundation::RECT { left: x, top: y, right: x + cw.max(0), bottom: y + ch.max(0) }]));
            let mut m = D3D11_MAPPED_SUBRESOURCE::default();
            if self.ctx.Map(&self.cb, 0, D3D11_MAP_WRITE_DISCARD, 0, Some(&mut m)).is_ok() {
                let u = [q.at, q.part, q.tint, q.a, q.b, q.c, [w as f32, h as f32, self.time, q.kind as f32]];
                std::ptr::copy_nonoverlapping(u.as_ptr() as *const u8, m.pData as *mut u8, 112);
                self.ctx.Unmap(&self.cb, 0);
            }
            self.ctx.Draw(4, 0);
        }
    }
    pub fn finish(&self) {}
    pub fn present(&mut self) { unsafe { let _ = self.swap.Present(1, DXGI_PRESENT(0)); } }
    /// The window as it looks now, for checks. Call it before present.
    pub fn grab(&self) -> Vec<u8> {
        unsafe {
            let (w, h) = self.size;
            let mut out = vec![0u8; (w * h * 4) as usize];
            let Ok(b) = self.swap.GetBuffer::<ID3D11Texture2D>(0) else { return out };
            let mut d = D3D11_TEXTURE2D_DESC::default();
            b.GetDesc(&mut d);
            d.Usage = D3D11_USAGE_STAGING; d.BindFlags = 0; d.CPUAccessFlags = D3D11_CPU_ACCESS_READ.0 as u32; d.MiscFlags = 0;
            let mut s = None;
            if self.dev.CreateTexture2D(&d, None, Some(&mut s)).is_err() { return out; }
            let s: ID3D11Texture2D = s.unwrap();
            self.ctx.CopyResource(&s, &b);
            let mut m = D3D11_MAPPED_SUBRESOURCE::default();
            if self.ctx.Map(&s, 0, D3D11_MAP_READ, 0, Some(&mut m)).is_ok() {
                for y in 0..h as usize {
                    let row = std::slice::from_raw_parts((m.pData as *const u8).add(y * m.RowPitch as usize), w as usize * 4);
                    for x in 0..w as usize { let i = (y * w as usize + x) * 4; out[i] = row[x * 4 + 2]; out[i + 1] = row[x * 4 + 1]; out[i + 2] = row[x * 4]; out[i + 3] = 255; }
                }
                self.ctx.Unmap(&s, 0);
            }
            out
        }
    }
}
