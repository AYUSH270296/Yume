//! The player engine (libmpv), loaded from the file next to the program.
use libloading::Library;
use std::ffi::{c_char, c_int, c_void, CStr, CString};
use std::path::Path;
use std::ptr::null_mut;

pub type Handle = *mut c_void;

macro_rules! api {
    ($($name:ident: fn($($a:ty),*) $(-> $r:ty)?;)*) => {
        #[allow(non_snake_case, dead_code)]
        struct Api { $($name: unsafe extern "C" fn($($a),*) $(-> $r)?,)* }
        impl Api {
            unsafe fn load(l: &Library) -> Result<Api, String> {
                Ok(Api { $($name: *l.get(stringify!($name).as_bytes()).map_err(|e| e.to_string())?,)* })
            }
        }
    };
}

api! {
    mpv_create: fn() -> Handle;
    mpv_initialize: fn(Handle) -> c_int;
    mpv_create_client: fn(Handle, *const c_char) -> Handle;
    mpv_destroy: fn(Handle);
    mpv_terminate_destroy: fn(Handle);
    mpv_set_option_string: fn(Handle, *const c_char, *const c_char) -> c_int;
    mpv_get_property_async: fn(Handle, u64, *const c_char, c_int) -> c_int;
    mpv_command: fn(Handle, *const *const c_char) -> c_int;
    mpv_command_async: fn(Handle, u64, *const *const c_char) -> c_int;
    mpv_observe_property: fn(Handle, u64, *const c_char, c_int) -> c_int;
    mpv_wait_event: fn(Handle, f64) -> *const RawEvent;
    mpv_set_wakeup_callback: fn(Handle, Option<unsafe extern "C" fn(*mut c_void)>, *mut c_void);
    mpv_error_string: fn(c_int) -> *const c_char;
    mpv_render_context_create: fn(*mut *mut c_void, Handle, *mut RenderParam) -> c_int;
    mpv_render_context_set_update_callback: fn(*mut c_void, Option<unsafe extern "C" fn(*mut c_void)>, *mut c_void);
    mpv_render_context_update: fn(*mut c_void) -> u64;
    mpv_render_context_render: fn(*mut c_void, *mut RenderParam) -> c_int;
    mpv_render_context_report_swap: fn(*mut c_void);
    mpv_render_context_free: fn(*mut c_void);
}

#[repr(C)]
struct RawEvent { id: c_int, error: c_int, userdata: u64, data: *mut c_void }
#[repr(C)]
struct RawProperty { name: *const c_char, format: c_int, data: *mut c_void }
#[repr(C)]
struct RawMessage { n: c_int, args: *const *const c_char }
#[repr(C)]
struct RawLog { prefix: *const c_char, level: *const c_char, text: *const c_char }

#[repr(C)]
pub struct RenderParam { pub kind: c_int, pub data: *mut c_void }

#[derive(Debug, Clone, PartialEq)]
pub enum Value { None, Flag(bool), Num(f64), Str(String) }

#[derive(Debug)]
#[allow(dead_code)]
pub enum Event { Shutdown, StartFile, FileLoaded, EndFile(bool), Message(Vec<String>), Property(String, Value), Answer(u64, Vec<String>) }

pub struct Mpv { api: Api, core: Handle, pub me: Handle, render: *mut c_void, answers: std::cell::RefCell<Vec<String>>, _lib: Library }

fn c(s: &str) -> CString { CString::new(s.replace('\0', "")).unwrap() }
unsafe fn text(p: *const c_char) -> String { if p.is_null() { String::new() } else { CStr::from_ptr(p).to_string_lossy().into_owned() } }

impl Mpv {
    /// Loads and configures the engine. Options that this version does not know are skipped.
    pub fn new(lib: &Path, options: &[(String, String)]) -> Result<Mpv, String> {
        unsafe {
            let l = Library::new(lib).map_err(|e| format!("{}: {e}", lib.display()))?;
            let api = Api::load(&l)?;
            let core = (api.mpv_create)();
            if core.is_null() { return Err("The player engine did not start.".into()); }
            for (k, v) in options {
                let e = (api.mpv_set_option_string)(core, c(k).as_ptr(), c(v).as_ptr());
                if e < 0 { eprintln!("option {k}={v}: {}", text((api.mpv_error_string)(e))); }
            }
            let e = (api.mpv_initialize)(core);
            if e < 0 { return Err(text((api.mpv_error_string)(e))); }
            if let Some((_, v)) = options.iter().find(|o| o.0 == "vo") { (api.mpv_set_option_string)(core, c("vo").as_ptr(), c(v).as_ptr()); } // whatever user.conf says: the picture belongs in this window
            let me = (api.mpv_create_client)(core, c("yume").as_ptr()); // messages to "yume" arrive here
            Ok(Mpv { api, core, me, render: null_mut(), answers: Default::default(), _lib: l })
        }
    }
    pub fn command(&self, args: &[&str]) -> bool {
        let own: Vec<CString> = args.iter().map(|a| c(a)).collect();
        let mut p: Vec<*const c_char> = own.iter().map(|a| a.as_ptr()).collect();
        p.push(std::ptr::null());
        unsafe { (self.api.mpv_command_async)(self.me, 0, p.as_ptr()) >= 0 }
    }
    /// Waits until the command is done. Never for the window: see `ask`.
    #[allow(dead_code)]
    pub fn command_now(&self, args: &[&str]) -> bool {
        let own: Vec<CString> = args.iter().map(|a| c(a)).collect();
        let mut p: Vec<*const c_char> = own.iter().map(|a| a.as_ptr()).collect();
        p.push(std::ptr::null());
        unsafe { (self.api.mpv_command)(self.me, p.as_ptr()) >= 0 }
    }
    pub fn set(&self, name: &str, value: &str) { self.command(&["set", name, value]); }
    /// Asks for some values. The answers come back together as one event, because whoever draws must never wait for the player.
    pub fn ask(&self, what: u64, names: &[&str]) { for (i, n) in names.iter().enumerate() { unsafe { (self.api.mpv_get_property_async)(self.me, what << 8 | (i as u64) << 4 | names.len() as u64, c(n).as_ptr(), 1); } } }
    pub fn observe(&self, name: &str, format: c_int) { unsafe { (self.api.mpv_observe_property)(self.me, 1, c(name).as_ptr(), format); } }
    /// `wake` is called from the engine's own threads and must only send a signal.
    pub fn on_wakeup(&self, f: unsafe extern "C" fn(*mut c_void), data: *mut c_void) { unsafe { (self.api.mpv_set_wakeup_callback)(self.me, Some(f), data) } }

    pub fn next_event(&self) -> Option<Event> { self.wait_event(0.) }
    pub fn wait_event(&self, seconds: f64) -> Option<Event> {
        loop {
            unsafe {
                let e = &*(self.api.mpv_wait_event)(self.me, seconds);
                return Some(match e.id {
                    0 => return None,
                    1 => Event::Shutdown,
                    2 => { let l = &*(e.data as *const RawLog); eprint!("[{}] {}", text(l.prefix), text(l.text)); continue }
                    6 => Event::StartFile,
                    7 => Event::EndFile(e.data.is_null() || *(e.data as *const c_int) != 4), // false: it could not be played
                    8 => Event::FileLoaded,
                    3 => {
                        let (what, i, n) = (e.userdata >> 8, (e.userdata >> 4 & 15) as usize, (e.userdata & 15) as usize);
                        let p = e.data as *const RawProperty;
                        let v = if e.error < 0 || p.is_null() || (*p).format != 1 { String::new() } else { text(*((*p).data as *const *const c_char)) };
                        let mut a = self.answers.borrow_mut();
                        if i == 0 { a.clear(); }
                        a.push(v);
                        if i + 1 < n { continue; }
                        Event::Answer(what, std::mem::take(&mut a))
                    }
                    16 => { let m = &*(e.data as *const RawMessage); Event::Message((0..m.n as usize).map(|i| text(*m.args.add(i))).collect()) }
                    22 => {
                        let p = &*(e.data as *const RawProperty);
                        Event::Property(text(p.name), match p.format {
                            1 => Value::Str(text(*(p.data as *const *const c_char))),
                            3 => Value::Flag(*(p.data as *const c_int) != 0),
                            5 => Value::Num(*(p.data as *const f64)),
                            _ => Value::None,
                        })
                    }
                    _ => continue,
                });
            }
        }
    }

    pub fn render_init(&mut self, params: &mut [RenderParam], f: unsafe extern "C" fn(*mut c_void), data: *mut c_void) -> Result<(), String> {
        unsafe {
            let e = (self.api.mpv_render_context_create)(&mut self.render, self.core, params.as_mut_ptr());
            if e < 0 { return Err(format!("The picture could not be set up: {}", text((self.api.mpv_error_string)(e)))); }
            (self.api.mpv_render_context_set_update_callback)(self.render, Some(f), data);
        }
        Ok(())
    }
    /// True when there is a new picture to draw.
    pub fn render_update(&self) -> bool { !self.render.is_null() && unsafe { (self.api.mpv_render_context_update)(self.render) & 1 != 0 } }
    pub fn render(&self, params: &mut [RenderParam]) { if !self.render.is_null() { unsafe { (self.api.mpv_render_context_render)(self.render, params.as_mut_ptr()); } } }
    pub fn swapped(&self) { if !self.render.is_null() { unsafe { (self.api.mpv_render_context_report_swap)(self.render) } } }
    /// Must run while the graphics are still there.
    pub fn close(&mut self) {
        unsafe {
            if !self.render.is_null() { (self.api.mpv_render_context_free)(self.render); self.render = null_mut(); }
            if !self.core.is_null() {
                (self.api.mpv_set_wakeup_callback)(self.me, None, null_mut());
                (self.api.mpv_destroy)(self.me); // it waits until everybody has left
                (self.api.mpv_terminate_destroy)(self.core);
                self.core = null_mut();
            }
        }
    }
}
