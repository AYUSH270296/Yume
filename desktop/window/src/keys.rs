//! Names of keys as the player engine knows them.
use winit::{event::MouseButton, keyboard::{Key, ModifiersState, NamedKey}};

pub fn name(key: &Key, m: ModifiersState) -> Option<String> {
    let (mut base, mut shift) = (String::new(), m.shift_key());
    match key {
        Key::Character(c) => { base.push_str(match c.as_str() { "#" => "SHARP", "+" => "PLUS", c => c }); shift = false; }
        Key::Named(n) => base.push_str(match n {
            NamedKey::Space => "SPACE", NamedKey::Enter => "ENTER", NamedKey::Tab => "TAB", NamedKey::Backspace => "BS", NamedKey::Delete => "DEL", NamedKey::Insert => "INS", NamedKey::Home => "HOME", NamedKey::End => "END",
            NamedKey::PageUp => "PGUP", NamedKey::PageDown => "PGDWN", NamedKey::Escape => "ESC", NamedKey::ArrowLeft => "LEFT", NamedKey::ArrowRight => "RIGHT", NamedKey::ArrowUp => "UP", NamedKey::ArrowDown => "DOWN",
            NamedKey::F1 => "F1", NamedKey::F2 => "F2", NamedKey::F3 => "F3", NamedKey::F4 => "F4", NamedKey::F5 => "F5", NamedKey::F6 => "F6", NamedKey::F7 => "F7", NamedKey::F8 => "F8", NamedKey::F9 => "F9", NamedKey::F10 => "F10", NamedKey::F11 => "F11", NamedKey::F12 => "F12",
            NamedKey::ContextMenu => "MENU", NamedKey::PrintScreen => "PRINT", NamedKey::MediaPlay => "PLAY", NamedKey::MediaPause => "PAUSE", NamedKey::MediaPlayPause => "PLAYPAUSE", NamedKey::MediaStop => "STOP", NamedKey::MediaFastForward => "FORWARD", NamedKey::MediaRewind => "REWIND",
            NamedKey::MediaTrackNext => "NEXT", NamedKey::MediaTrackPrevious => "PREV", NamedKey::AudioVolumeMute => "MUTE",
            _ => return None,
        }),
        _ => return None,
    }
    let mut s = String::new();
    if shift { s += "Shift+" }
    if m.control_key() { s += "Ctrl+" }
    if m.alt_key() { s += "Alt+" }
    if m.super_key() { s += "Meta+" }
    Some(s + &base)
}

pub fn mouse(b: MouseButton) -> Option<&'static str> {
    Some(match b { MouseButton::Left => "MBTN_LEFT", MouseButton::Right => "MBTN_RIGHT", MouseButton::Middle => "MBTN_MID", MouseButton::Back => "MBTN_BACK", MouseButton::Forward => "MBTN_FORWARD", _ => return None })
}
