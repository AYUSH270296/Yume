//! Drawing with the graphics card. Everything is a rectangle that runs one of the kinds in shader.txt.
#[cfg(not(windows))]
mod gl;
#[cfg(windows)]
mod d3d;
#[cfg(not(windows))]
pub use gl::Gpu;
#[cfg(windows)]
pub use d3d::Gpu;

const SHADER: &str = include_str!("shader.txt");

/// A picture on the graphics card. 0 is a white dot.
pub type Tex = usize;

#[derive(Clone, Copy, Debug)]
pub struct Quad {
    pub at: [f32; 4],   // x, y, width, height in pixels
    pub part: [f32; 4], // x, y, width, height of the picture, from 0 to 1
    pub tint: [f32; 4], // colour, already multiplied with its alpha
    pub a: [f32; 4],
    pub b: [f32; 4],
    pub c: [f32; 4],
    pub kind: u32,
    pub tex: [Tex; 3],
    pub clip: Option<[i32; 4]>, // x, y, width, height
}

impl Default for Quad {
    fn default() -> Self { Quad { at: [0.; 4], part: [0., 0., 1., 1.], tint: [1.; 4], a: [0.; 4], b: [0.; 4], c: [0.; 4], kind: 0, tex: [0; 3], clip: None } }
}

pub fn rgba(hex: u32, alpha: f32) -> [f32; 4] {
    let f = |s: u32| ((hex >> s) & 255) as f32 / 255.0 * alpha;
    [f(16), f(8), f(0), alpha]
}
