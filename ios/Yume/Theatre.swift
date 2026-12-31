import SwiftUI

/// The little theatre: who says hello, and to which kind of show. It only looks at the title, and tells nobody.
enum Guest: Equatable {
    case cheeky, hostess(Int), cast(actor: Int, line: Int)
    var time: Int { switch self { case .cheeky: 53; case .hostess(let l): l == 2 ? 40 : 38; case .cast: 36 } } // tenths of a second
}

enum Shows {
    private static let period = ["jidaigeki", "jidai geki", "samurai", "chanbara", "chambara", "zatoichi", "ronin", "shogun", "shinsengumi", "rakugo", "daimyo", "bushido", "yojimbo",
        "sanjuro", "harakiri", "hara kiri", "kagemusha", "lady snowblood", "lone wolf and cub", "rurouni kenshin", "shinobi", "mito komon", "onihei", "taiga drama", "hissatsu", "sword of doom", "13 assassins", "時代劇", "侍", "落語", "浪人", "将軍", "座頭市", "新選組", "新撰組", "忍者", "剣客", "水戸黄門", "鬼平", "大河ドラマ", "必殺",
        "用心棒", "寄席"]
    private static let naughty = ["city hunter", "cityhunter", "シティーハンター", "porn", "porno", "xxx", "nsfw", "adult", "adults", "erotic", "erotica", "hentai", "ecchi", "playboy", "pinku eiga", "アダルト", "ピンク映画"]
    /// Line, actor, words; checked in this order.
    private static let kinds: [(Int, Int, [String])] = [
        (5, 3, ["horror", "ghost", "haunted", "zombie", "nightmare", "conjuring", "ホラー", "怪談"]),
        (1, 1, ["sport", "sports", "football", "soccer", "cricket", "ipl", "nba", "nfl", "nhl", "tennis", "f1", "formula 1", "ufc", "wwe", "espn", "sumo",
        "baseball", "olympics", "world cup", "スポーツ", "相撲", "野球", "サッカー"]),
        (2, 0, ["news", "cnn", "bbc news", "al jazeera", "ndtv", "aaj tak", "business", "ニュース"]),
        (3, 2, ["kids", "cartoon", "cartoons", "cartoon network", "disney", "nickelodeon", "pogo", "children", "peppa pig", "doraemon", "キッズ"]),
        (4, 5, ["music", "concert", "live tour", "mtv", "karaoke", "music video", "音楽", "コンサート"]),
        (6, 2, ["anime", "oishinbo", "美味しんぼ", "crunchyroll", "subsplease", "アニメ"])]
    private static var greeted = ""

    private static func matches(_ text: String, _ words: [String]) -> Bool {
        let plain = " " + text.lowercased().replacingOccurrences(of: #"[\p{P}\p{S}\s]+"#, with: " ", options: .regularExpression) + " "
        return words.contains { w in plain.contains(w.allSatisfy { $0.isASCII } ? " \(w) " : w) }
    }
    static func isPeriod(_ item: Item) -> Bool { matches(item.title + " " + item.group, period) }

    static func guest(for item: Item, duration: Double) -> Guest? {
        let text = item.title + " " + item.group
        if matches(text, naughty) || text.contains("18+") { return .cheeky }
        let kind = kinds.first { matches(text, $0.2) }
        let key = item.group + "\(kind?.0 ?? 0)"
        if !item.group.isEmpty && greeted == key { return nil } // no repeats while zapping through channels
        greeted = key
        if let kind { return .cast(actor: kind.1, line: kind.0 - 1) }
        return .hostess(duration > 4200 ? 1 : 0)
    }
}

/// Pixel art with several pictures below each other in one file.
@MainActor
struct Sprites {
    let frames: [Image], size: CGSize
    init(_ file: String, _ w: Int, _ h: Int) {
        let all = UIImage(named: file)?.cgImage
        frames = (0 ..< max(1, (all?.height ?? h) / h)).compactMap { i in
            all?.cropping(to: CGRect(x: 0, y: i * h, width: w, height: h)).map { Image(decorative: $0, scale: 1).interpolation(.none) }
        }
        size = CGSize(width: w, height: h)
    }
    static let cameo = Sprites("cameo.png", 220, 104), cast = Sprites("cast.png", 72, 80), notes = Sprites("notes.png", 118, 34)
    static let bubbles = Sprites("bubbles.png", 170, 46), stage = Sprites("stage.png", 320, 180), curtain = Sprites("curtain.png", 160, 133)

    func draw(_ i: Int, at p: CGPoint, scale k: CGFloat, squeeze: CGFloat = 1, in c: GraphicsContext) {
        guard frames.indices.contains(i) else { return }
        c.draw(frames[i], in: CGRect(x: p.x, y: p.y, width: size.width * k * squeeze, height: size.height * k))
    }
}

/// Someone looks in from the corner, says a line and disappears in a puff of smoke.
struct GuestView: View {
    let guest: Guest
    let done: () -> Void
    @State private var began = Date()
    var body: some View {
        TimelineView(.periodic(from: began, by: 0.1)) { now in
            let t = Int(now.date.timeIntervalSince(began) * 10)
            Canvas { c, s in
                guard t < guest.time else { return }
                let slide = min(1, CGFloat(t) / 5), left = guest.time - t
                let k = min(s.height * (guest == .cheeky ? 0.42 : 0.32), 190) / 104
                func at(_ p: Sprites, _ i: Int, _ x: CGFloat, _ y: CGFloat) {
                    p.draw(i, at: CGPoint(x: s.width * 0.02 + (x - (1 - slide) * 90) * k, y: s.height * 0.82 + (y - 104) * k), scale: k, in: c)
                }
                if left <= 5 { at(.cameo, left > 2 ? 4 : 5, 0, 0); return }
                switch guest {
                case .cheeky: at(.cameo, t < 10 ? 0 : t < 28 ? 1 : 2 + t / 2 % 2, 0, 0)
                case .hostess(let line): at(.cameo, 6 + line * 2 + (t > 18 ? 1 : 0), 0, 0)
                case .cast(let actor, let line):
                    at(.cast, actor * 2 + (t < 16 && t % 4 < 2 ? 1 : 0), 6, 24)
                    at(.notes, line, 80, 20)
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task { try? await Task.sleep(for: .milliseconds(guest.time * 100)); if !Task.isCancelled { done() } }
    }
}

/// The rakugo theatre: the curtain opens, the storyteller speaks.
struct TheatreView: View {
    enum Scene: Int { case begin, end, leave; var time: Int { [48, 65, 34][rawValue] } }
    let scene: Scene, actor: Int
    let done: () -> Void
    @State private var began = Date()
    var body: some View {
        TimelineView(.periodic(from: began, by: 0.1)) { now in
            let t = Int(now.date.timeIntervalSince(began) * 10)
            Canvas { c, s in
                let k = min(s.width / 320, s.height / 180), x = (s.width - 320 * k) / 2, y = (s.height - 180 * k) / 2
                func ease(_ v: Double) -> Double { let v = max(0, min(1, v)); return v * v * (3 - 2 * v) }
                let open = scene == .begin ? ease(Double(t - 3) / 14) : ease(Double(scene.time - 2 - t) / 12)
                let speak = scene == .begin ? t - 13 : t
                Sprites.stage.draw(0, at: CGPoint(x: x, y: y), scale: k, in: c)
                Sprites.cast.draw(actor * 2 + (speak > 0 && speak < 14 && t % 4 < 2 ? 1 : 0), at: CGPoint(x: x + 61 * k, y: y + 76 * k), scale: k, in: c)
                if speak > 0 && open > 0.6 { Sprites.bubbles.draw(scene.rawValue * 5 + min(4, speak / 2), at: CGPoint(x: x + 130 * k, y: y + 48 * k), scale: k, in: c) }
                let w = 160 - 136 * open // the two halves gather into folds at the sides
                Sprites.curtain.draw(0, at: CGPoint(x: x, y: y + 19 * k), scale: k, squeeze: w / 160, in: c)
                Sprites.curtain.draw(0, at: CGPoint(x: x + (320 - w) * k, y: y + 19 * k), scale: k, squeeze: w / 160, in: c)
            }
        }
        .background(Look.night).contentShape(.rect).onTapGesture(perform: done)
        .accessibilityLabel(["Welcome! Your show is about to begin.", "We hope you enjoyed the show.", "Leaving already? Please do visit again!"][scene.rawValue])
        .task { try? await Task.sleep(for: .milliseconds(scene.time * 100)); if !Task.isCancelled { done() } }
    }
}
