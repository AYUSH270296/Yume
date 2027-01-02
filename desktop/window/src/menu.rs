//! A menu on ruled paper.
use serde_json::Value;

#[derive(Clone, Default, Debug)]
pub struct Row { pub text: String, pub kana: String, pub value: String, pub tick: Option<bool>, pub bytes: f64, pub key: String }

#[derive(Default, Debug)]
pub struct Menu {
    pub id: String, pub title: String, pub kana: String, pub note: String, pub rows: Vec<Row>,
    pub shown: Vec<usize>, // the rows that fit what was typed
    pub sel: usize, pub typed: String, pub scroll: f32, pub search: bool,
    pub entry: bool, // a line to write on, for links
    pub low: Vec<String>,
}

impl Menu {
    pub fn read(v: &Value) -> Menu {
        let s = |v: &Value, k: &str| v[k].as_str().unwrap_or("").to_string();
        let rows: Vec<Row> = v["items"].as_array().map(|a| a.iter().map(|i| match i {
            Value::String(t) => Row { text: t.clone(), ..Default::default() },
            i => Row { text: s(i, "t"), kana: s(i, "j"), value: s(i, "v"), tick: i["c"].as_bool(), bytes: i["b"].as_f64().unwrap_or(0.), key: s(i, "k") },
        }).collect()).unwrap_or_default();
        let mut m = Menu { id: s(v, "id"), title: s(v, "title"), kana: s(v, "jp"), note: s(v, "note"), search: v["search"].as_bool().unwrap_or(false), low: rows.iter().map(|r| r.text.to_lowercase()).collect(), rows, ..Default::default() };
        m.filter();
        m.sel = (v["default"].as_u64().unwrap_or(1).max(1) as usize - 1).min(m.shown.len().saturating_sub(1));
        m.scroll = -1.0; // look for the chosen row
        m
    }
    pub fn link(text: &str) -> Menu { Menu { id: "link".into(), title: "Open a link".into(), kana: "リンク".into(), note: "Paste a YouTube, web or IPTV playlist link, then press Enter".into(), typed: text.into(), entry: true, ..Default::default() } }
    pub fn ticks(&self) -> bool { self.rows.iter().any(|r| r.tick.is_some()) }
    /// How many are ticked, and how much space they take.
    pub fn ticked(&self) -> (usize, f64) { self.rows.iter().filter(|r| r.tick == Some(true)).fold((0, 0.), |(n, b), r| (n + 1, b + r.bytes)) }
    pub fn filter(&mut self) {
        let words: Vec<String> = self.typed.to_lowercase().split_whitespace().map(|w| w.to_string()).collect();
        self.shown = (0..self.rows.len()).filter(|i| words.iter().all(|w| self.low[*i].contains(w))).collect();
        if !words.is_empty() { let w = &words[0]; self.shown.sort_by_key(|i| !self.low[*i].starts_with(w.as_str())); }
        self.sel = 0;
        self.scroll = 0.0;
    }
    /// Rows below the list that can also be chosen: the delete button and Back.
    pub fn extra(&self) -> usize { if self.ticks() { 2 } else { 0 } }
    pub fn step(&mut self, d: i32, page: usize) {
        let n = self.shown.len() + self.extra();
        if n == 0 { return; }
        let d = d * page as i32;
        self.sel = if page == 1 { (self.sel as i32 + d).rem_euclid(n as i32) as usize } else { (self.sel as i32 + d).clamp(0, n as i32 - 1) as usize };
    }
    pub fn chosen(&self) -> Option<usize> { self.shown.get(self.sel).copied() }
}

pub fn size(b: f64) -> String { if b >= 1e9 { format!("{:.1} GB", b / 1e9) } else { format!("{:.0} MB", b / 1e6) } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn finds_and_steps() {
        let mut m = Menu::read(&serde_json::json!({"id":"x","title":"Channels","items":["NHK G","Fuji TV",{"t":"Tokyo MX","j":"東京","v":"On"}],"default":2}));
        assert_eq!((m.sel, m.rows[2].value.as_str()), (1, "On"));
        m.typed = "t".into(); m.filter();
        assert_eq!(m.shown, [2, 1]); // names that begin with it come first
        m.step(-1, 1);
        assert_eq!(m.chosen(), Some(1));
        m.typed = "zzz".into(); m.filter(); m.step(1, 1);
        assert_eq!(m.chosen(), None);
    }
    #[test]
    fn adds_up_what_is_ticked() {
        let m = Menu::read(&serde_json::json!({"id":"clean","title":"","items":[{"t":"a","c":true,"b":78e6},{"t":"b","c":false,"b":5e8},{"t":"c","c":true,"b":1.1e9}]}));
        assert_eq!(m.ticked(), (2, 1.178e9));
        assert_eq!((size(1.178e9), size(78e6)), ("1.2 GB".to_string(), "78 MB".to_string()));
    }
}
