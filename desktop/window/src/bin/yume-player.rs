//! A player without a window. Yume's subtitle part uses it to read the sound and single pictures of a video.
//! It understands the same words as mpv: --name=value, --name, --no-name, and then -- and a file.
#![cfg_attr(windows, windows_subsystem = "windows")]
#[allow(dead_code)]
#[path = "../mpv.rs"]
mod mpv;
#[allow(dead_code)]
#[path = "../system.rs"]
mod system;

fn main() {
    let (mut options, mut files, mut rest) = (vec![("idle".to_string(), "yes".to_string()), ("vo".into(), "null".into()), ("config".into(), "no".into()), ("load-scripts".into(), "no".into()), ("osc".into(), "no".into())], vec![], false);
    for a in std::env::args().skip(1) {
        match a.strip_prefix("--").filter(|_| !rest) {
            Some("") => rest = true,
            Some(o) => options.push(match o.split_once('=') { Some((k, v)) => (k.into(), v.into()), None => match o.strip_prefix("no-") { Some(k) => (k.into(), "no".into()), None => (o.into(), "yes".into()) } }),
            None => files.push(a),
        }
    }
    let Some(file) = files.first() else { std::process::exit(1) };
    let mut m = match mpv::Mpv::new(&system::places_beside().player, &options) { Ok(m) => m, Err(e) => { eprintln!("{e}"); std::process::exit(1) } };
    m.command_now(&["loadfile", file]);
    let ok = loop {
        match m.wait_event(60.) { Some(mpv::Event::EndFile(good)) => break good, Some(mpv::Event::Shutdown) => break true, _ => {} }
    };
    m.close(); // this also finishes the file with the sound
    std::process::exit(if ok { 0 } else { 2 });
}
