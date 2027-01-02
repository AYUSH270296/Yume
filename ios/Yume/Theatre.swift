import SwiftUI

/// The lady of the house looks in. It depends on the title, and she tells nobody.
enum Guest: Equatable { case wink, says(String) }

enum Shows {
    private static let period = ["jidaigeki", "jidai geki", "samurai", "chanbara", "chambara", "zatoichi", "ronin", "shogun", "shinsengumi", "rakugo", "daimyo", "bushido", "yojimbo",
        "sanjuro", "harakiri", "hara kiri", "kagemusha", "lady snowblood", "lone wolf and cub", "rurouni kenshin", "shinobi", "mito komon", "onihei", "taiga drama", "hissatsu", "sword of doom", "13 assassins", "時代劇", "侍", "落語", "浪人", "将軍", "座頭市", "新選組", "新撰組", "忍者", "剣客", "水戸黄門", "鬼平", "大河ドラマ", "必殺",
        "用心棒", "寄席"]
    private static let naughty = ["city hunter", "cityhunter", "シティーハンター", "porn", "porno", "xxx", "nsfw", "adult", "adults", "erotic", "erotica", "hentai", "ecchi", "playboy", "pinku eiga", "アダルト", "ピンク映画"]
    /// What she says, and the words that make her say it; checked in this order.
    private static let kinds: [(String, [String])] = [
        ("Whatever you do,\ndon't look back.", ["horror", "ghost", "haunted", "zombie", "nightmare", "conjuring", "ホラー", "怪談"]),
        ("Go team, go!\nGanbare!", ["sport", "sports", "football", "soccer", "cricket", "ipl", "nba", "nfl", "nhl", "tennis", "f1", "formula 1", "ufc", "wwe", "espn", "sumo",
        "baseball", "olympics", "world cup", "スポーツ", "相撲", "野球", "サッカー"]),
        ("Extra! Extra!\nHere's the news.", ["news", "cnn", "bbc news", "al jazeera", "ndtv", "aaj tak", "business", "ニュース"]),
        ("Yay, story time!\nSit close, now.", ["kids", "cartoon", "cartoons", "cartoon network", "disney", "nickelodeon", "pogo", "children", "peppa pig", "doraemon", "キッズ"]),
        ("Turn it up!\nLa la la...", ["music", "concert", "live tour", "mtv", "karaoke", "music video", "音楽", "コンサート"]),
        ("Next episode?\nIkuzo, let's go!", ["anime", "oishinbo", "美味しんぼ", "crunchyroll", "subsplease", "アニメ"])]
    private static var greeted = ""

    private static func matches(_ text: String, _ words: [String]) -> Bool {
        let plain = " " + text.lowercased().replacingOccurrences(of: #"[\p{P}\p{S}\s]+"#, with: " ", options: .regularExpression) + " "
        return words.contains { w in plain.contains(w.allSatisfy { $0.isASCII } ? " \(w) " : w) }
    }
    static func isPeriod(_ item: Item) -> Bool { matches(item.title + " " + item.group, period) }

    static func guest(for item: Item, duration: Double) -> Guest? {
        let text = item.title + " " + item.group
        if matches(text, naughty) || text.contains("18+") { return .wink }
        let kind = kinds.first { matches(text, $0.1) }
        let key = item.group + (kind?.0 ?? "")
        if !item.group.isEmpty && greeted == key { return nil } // no repeats while zapping through channels
        greeted = key
        return .says(kind?.0 ?? (duration > 4200 ? "Movie night!\nTea and snacks ready?" : "Good evening!\nEnjoy your show."))
    }
}

/// She slides in from the corner, and is gone after a few seconds.
struct GuestView: View {
    let guest: Guest
    let done: () -> Void
    @State private var began = Date()
    @State private var here = false
    @State private var words: String?
    private static let clip = Clip("lady")
    var body: some View {
        GeometryReader { g in
            let h = min(g.size.height * 0.66, g.size.width * 0.62), w = h * 4 / 3
            ZStack(alignment: .topLeading) {
                ClipView(clip: GuestView.clip, began: began, picture: { t in
                    guard guest != .wink else { return Int(max(0, t * 60 - 24)) }
                    return min(Int(t * 24), 36) // she only smiles
                }, done: { $0 > 5.6 }).frame(width: w, height: h).offset(x: here ? -w * 0.03 : -w * 0.85, y: g.size.height - h)
                if let words { Slip(text: words, size: max(15, h * 0.075), turn: -2).fixedSize().offset(x: w * 0.70, y: g.size.height - h * 0.97).transition(.scale(scale: 0.8, anchor: .bottomLeading).combined(with: .opacity)).id(words) }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task {
            func wait(_ s: Double) async -> Bool { try? await Task.sleep(for: .seconds(s)); return !Task.isCancelled }
            func say(_ t: String?) { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { words = t } }
            withAnimation(.easeInOut(duration: 0.75).delay(0.1)) { here = true }
            if case .says(let t) = guest {
                guard await wait(0.8) else { return }; say(t); guard await wait(3.1) else { return }; say(nil); guard await wait(0.2) else { return }
            } else {
                guard await wait(2.2) else { return }; say("Ohohoho~"); guard await wait(1.8) else { return }; say(nil)
                guard await wait(0.2) else { return }; say("Enjoy!"); guard await wait(0.85) else { return }; say(nil)
            }
            withAnimation(.easeInOut(duration: 0.5)) { here = false }
            if await wait(0.55) { done() }
        }
    }
}

/// The story stage: the master tells stories at night.
struct TheatreView: View {
    enum Scene: Int { case begin, end, leave; var time: Double { [4.8, 6.5, 3.4][rawValue] }; var words: String { ["Gather round...\nyour story is about to begin!", "And that, my friends,\nis how the story ends.", "Leaving already?\nCome back soon!"][rawValue] } }
    let scene: Scene
    let done: () -> Void
    @State private var light = false
    @State private var speaks = false
    var body: some View {
        GeometryReader { g in
            let tall = g.size.height > g.size.width
            ZStack {
                Look.stage.resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped().opacity(light ? 1 : 0)
                Slip(text: scene.words, size: tall ? 24 : min(30, g.size.height * 0.066)).opacity(speaks ? 1 : 0).offset(y: speaks ? 0 : 14)
                    .position(x: g.size.width * (tall ? 0.5 : 0.70), y: g.size.height * (tall ? 0.20 : 0.16))
            }
        }
        .background(Look.night).contentShape(.rect).onTapGesture(perform: done)
        .accessibilityElement().accessibilityLabel(scene.words)
        .task {
            withAnimation(.easeInOut(duration: 0.9)) { light = true }
            withAnimation(.easeOut(duration: 0.45).delay(0.8)) { speaks = true }
            try? await Task.sleep(for: .seconds(scene.time)); if !Task.isCancelled { done() }
        }
    }
}
