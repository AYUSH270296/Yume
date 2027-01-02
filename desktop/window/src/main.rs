//! Yume: one window for the garden, the menus and the video.
#![cfg_attr(windows, windows_subsystem = "windows")]
mod app;
mod art;
mod draw;
mod gfx;
mod keys;
mod menu;
mod mpv;
mod shows;
mod system;
mod text;

fn main() {
    let events = match winit::event_loop::EventLoop::<app::Wake>::with_user_event().build() { Ok(e) => e, Err(e) => return system::alert(&format!("Yume could not open a window: {e}")) };
    app::WAKE.set(events.create_proxy()).ok();
    let mut app = app::App::new();
    if let Err(e) = events.run_app(&mut app) { system::alert(&format!("Yume stopped: {e}")); }
    app.finish();
    if let Some(e) = app.trouble.take() { system::alert(&e); std::process::exit(1); }
}
