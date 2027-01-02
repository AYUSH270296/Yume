//! What kind of show is it? The names decide who says hello.
const PERIOD: &[&str] = &["jidaigeki", "jidai geki", "samurai", "chanbara", "chambara", "zatoichi", "ronin", "shogun", "shinsengumi", "rakugo", "daimyo", "bushido", "yojimbo", "sanjuro", "harakiri",
    "hara kiri", "kagemusha", "lady snowblood", "lone wolf and cub", "rurouni kenshin", "shinobi", "mito komon", "onihei", "taiga drama", "hissatsu", "sword of doom", "13 assassins", "時代劇", "侍", "落語", "浪人", "将軍",
    "座頭市", "新選組", "新撰組", "忍者", "剣客", "水戸黄門", "鬼平", "大河ドラマ", "必殺", "用心棒", "寄席"];
const SPICY: &[&str] = &["city hunter", "cityhunter", "シティーハンター", "porn", "porno", "xxx", "nsfw", "adult", "adults", "erotic", "erotica", "hentai", "ecchi", "playboy", "pinku eiga", "アダルト", "ピンク映画"];
// Checked in this order.
const KINDS: &[(&str, &[&str])] = &[
    ("Whatever you do,\ndon't look back.", &["horror", "ghost", "haunted", "zombie", "nightmare", "conjuring", "ホラー", "怪談"]),
    ("Go team, go!\nGanbare!", &["sport", "sports", "football", "soccer", "cricket", "ipl", "nba", "nfl", "nhl", "tennis", "f1", "formula 1", "ufc", "wwe", "espn", "sumo", "baseball", "olympics", "world cup", "スポーツ", "相撲", "野球", "サッカー"]),
    ("Extra! Extra!\nHere's the news.", &["news", "cnn", "bbc news", "al jazeera", "ndtv", "aaj tak", "business", "ニュース"]),
    ("Yay, story time!\nSit close, now.", &["kids", "cartoon", "cartoons", "cartoon network", "disney", "nickelodeon", "pogo", "children", "peppa pig", "doraemon", "キッズ"]),
    ("Turn it up!\nLa la la...", &["music", "concert", "live tour", "mtv", "karaoke", "music video", "音楽", "コンサート"]),
    ("Next episode?\nIkuzo, let's go!", &["anime", "oishinbo", "美味しんぼ", "crunchyroll", "subsplease", "アニメ"]),
];

fn has(text: &str, words: &[&str]) -> bool {
    let mut plain = String::from(" ");
    for c in text.to_lowercase().chars() {
        if c.is_ascii() && !c.is_ascii_alphanumeric() { if !plain.ends_with(' ') { plain.push(' ') } } else { plain.push(c) }
    }
    plain.push(' ');
    words.iter().any(|w| if w.is_ascii() { plain.contains(&format!(" {w} ")) } else { plain.contains(w) })
}
pub fn period(text: &str) -> bool { has(text, PERIOD) }
pub fn spicy(text: &str) -> bool { has(text, SPICY) || text.contains("18+") }
pub fn greeting(text: &str) -> Option<(usize, &'static str)> { KINDS.iter().enumerate().find(|(_, k)| has(text, k.1)).map(|(i, k)| (i, k.0)) }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn names() {
        assert!(period("Zatoichi.1962.mkv") && period("水戸黄門 第3話") && !period("Ronina and friends"));
        assert!(spicy("City Hunter - 01") && spicy("Late Show 18+") && !spicy("Adulting 101"));
        assert_eq!(greeting("NHK News 7").map(|g| g.0), Some(2));
        assert_eq!(greeting("My holiday"), None);
    }
}
