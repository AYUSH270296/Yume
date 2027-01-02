//! Small things that differ between Windows and the Mac.
use std::path::{Path, PathBuf};
use std::process::{Child, Command};

pub struct Places { pub data: PathBuf, pub art: PathBuf, pub player: PathBuf, pub core: PathBuf }

fn env(n: &str) -> Option<PathBuf> { std::env::var_os(n).map(PathBuf::from) }

/// For programs in the engine folder: the player library is beside them.
#[allow(dead_code)]
pub fn places_beside() -> Places {
    let mut p = places();
    if cfg!(windows) && std::env::var_os("YUME_PLAYER").is_none() { p.player = std::env::current_exe().unwrap_or_default().with_file_name("libmpv-2.dll"); }
    p
}

pub fn places() -> Places {
    let exe = std::env::current_exe().and_then(|e| e.canonicalize()).unwrap_or_default();
    let dir = exe.parent().unwrap_or(Path::new(".")).to_path_buf();
    #[cfg(windows)]
    let mut p = Places { data: env("LOCALAPPDATA").unwrap_or_else(std::env::temp_dir).join("Yume"), art: dir.join("art"), player: dir.join("engine").join("libmpv-2.dll"), core: dir.join("engine").join("yume-core.exe") };
    #[cfg(target_os = "macos")]
    let mut p = Places { data: env("HOME").unwrap_or_default().join("Library/Application Support/Yume"), art: dir.join("../Resources/art"), player: dir.join("libmpv.dylib"), core: dir.join("yume-core") };
    #[cfg(not(any(windows, target_os = "macos")))]
    let mut p = Places { data: env("HOME").unwrap_or_default().join(".config/Yume"), art: dir.join("art"), player: PathBuf::from("libmpv.so.2"), core: dir.join("engine/yume-core") };
    for (v, t) in [("YUME_DATA", &mut p.data), ("YUME_ART", &mut p.art), ("YUME_PLAYER", &mut p.player), ("YUME_CORE", &mut p.core)] { if let Some(e) = env(v) { *t = e; } } // for trying things out
    p
}

pub fn pipe_name() -> String {
    let id = format!("{:x}{:x}", std::process::id(), std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.subsec_nanos()).unwrap_or(0));
    if cfg!(windows) { format!(r"\\.\pipe\yume-{id}") } else { std::env::temp_dir().join(format!("yume-{id}")).to_string_lossy().into_owned() }
}

pub fn start_core(exe: &Path, pipe: &str) -> std::io::Result<Child> {
    let mut c = Command::new(exe);
    c.arg("--pipe").arg(pipe);
    #[cfg(windows)]
    { use std::os::windows::process::CommandExt; c.creation_flags(0x08000000); } // no console window
    c.spawn()
}

/// Shows a message when there is no window to show it in.
pub fn alert(text: &str) {
    eprintln!("{text}");
    #[cfg(windows)]
    unsafe {
        use windows::{core::HSTRING, Win32::UI::WindowsAndMessaging::{MessageBoxW, MB_ICONERROR}};
        MessageBoxW(None, &HSTRING::from(text), &HSTRING::from("Yume"), MB_ICONERROR);
    }
    #[cfg(target_os = "macos")]
    { let _ = Command::new("osascript").args(["-e", "on run argv", "-e", "display alert \"Yume\" message (item 1 of argv)", "-e", "end run", text]).status(); }
}

/// Keeps the screen on while a video is playing.
#[derive(Default)]
pub struct Awake { on: bool, #[cfg(target_os = "macos")] child: Option<Child> }
impl Awake {
    pub fn set(&mut self, on: bool) {
        if on == self.on { return; }
        self.on = on;
        #[cfg(windows)]
        unsafe { use windows::Win32::System::Power::*; SetThreadExecutionState(if on { ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED } else { ES_CONTINUOUS }); }
        #[cfg(target_os = "macos")]
        { if let Some(mut c) = self.child.take() { let _ = c.kill(); let _ = c.wait(); } if on { self.child = Command::new("/usr/bin/caffeinate").args(["-d", "-w", &std::process::id().to_string()]).spawn().ok(); } }
    }
}
impl Drop for Awake { fn drop(&mut self) { self.set(false); } }
