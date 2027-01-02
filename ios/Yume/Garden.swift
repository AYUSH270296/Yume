import AVFoundation
import SwiftUI

/// Yume's colours, paper and pen.
enum Look {
    static func picture(_ n: String) -> Image { Image(uiImage: UIImage(named: n) ?? UIImage()) }
    static let room = picture("room.jpg"), stage = picture("stage.jpg"), garden = picture("garden.jpg"), paper = picture("paper.jpg")
    static let night = Color(red: 0.04, green: 0.10, blue: 0.06), panel = Color(red: 0.07, green: 0.16, blue: 0.10)
    static let pale = Color(red: 0.93, green: 0.96, blue: 0.86), leaf = Color(red: 0.71, green: 0.85, blue: 0.42), red = Color(red: 0.66, green: 0.15, blue: 0.12)
    static let ink = Color(red: 0.07, green: 0.10, blue: 0.07), green = Color(red: 0.20, green: 0.38, blue: 0.16), soft = Color(red: 0.44, green: 0.51, blue: 0.44)
    static func pen(_ size: CGFloat, _ style: Font.TextStyle = .body) -> Font { .custom("ZenKurenaido-Regular", size: size, relativeTo: style) }
}

extension View {
    /// A page of ruled paper for menus. They stay ordinary lists, so everything works as people know it.
    func onPaper() -> some View {
        scrollContentBackground(.hidden).background { Look.paper.resizable().scaledToFill().ignoresSafeArea() }
            .environment(\.colorScheme, .light).tint(Look.green).foregroundStyle(Look.ink).font(Look.pen(20))
            .toolbarBackground(.hidden, for: .navigationBar)
    }
}

/// A slip of paper with something written on it.
struct Slip: View {
    let text: String
    var size: CGFloat = 20, turn: Double = -1.2
    var body: some View {
        Text(text).font(Look.pen(size)).foregroundStyle(Look.ink).multilineTextAlignment(.center)
            .padding(.horizontal, size * 0.7).padding(.vertical, size * 0.4)
            .background { Look.paper.resizable().scaledToFill() }.clipped()
            .shadow(color: .black.opacity(0.4), radius: 7, y: 4).rotationEffect(.degrees(turn))
    }
}

/// The boards of an izakaya, one for each thing Yume does.
enum Board: Int, CaseIterable {
    case video, channels, link, subtitles
    var name: String { ["Open a video", "Live TV and channels", "YouTube or web link", "Subtitles and more"][rawValue] }
    private static let all = UIImage(named: "plaques.webp")?.cgImage
    /// Width by height of the wood alone.
    static let slim: CGFloat = all.map { CGFloat($0.width) / 4 * 0.890 / (CGFloat($0.height) / 2 * 0.768) } ?? 0.35
    /// With its cord, or only the wood.
    func picture(cord: Bool) -> Image {
        guard let a = Board.all else { return Image(uiImage: UIImage()) }
        let w = CGFloat(a.width) / 4, h = CGFloat(a.height) / 2
        let r = cord ? CGRect(x: w * CGFloat(rawValue), y: 0, width: w, height: h) : CGRect(x: w * (CGFloat(rawValue) + 0.055), y: h * 0.206, width: w * 0.890, height: h * 0.768)
        return a.cropping(to: r).map { Image(decorative: $0, scale: 1) } ?? Image(uiImage: UIImage())
    }
}

/// The start screen: a bow, a word of welcome, and the boards come down.
struct GardenView: View {
    let open: (Board) -> Void
    private static var bowed = false // once each time Yume is opened
    @State private var bow = !GardenView.bowed
    @State private var began = Date()
    @State private var boards = GardenView.bowed
    @State private var says = false
    @State private var pressed: Board?
    @AppStorage("clack") private var clack = true
    @State private var wood: AVAudioPlayer?
    private let clip: (tall: Clip?, wide: Clip?) = (Clip("master-phone"), Clip("master"))

    var body: some View {
        GeometryReader { g in
            if g.size.width > g.size.height { wide(g) } else { tall(g) }
        }
        .contentShape(.rect)
        .onTapGesture { if bow && !boards { skip() } }
        .task { await welcome() }
    }

    private func welcome() async {
        guard bow else { return }
        GardenView.bowed = true
        began = Date()
        func wait(_ s: Double) async -> Bool { try? await Task.sleep(for: .seconds(s)); return !Task.isCancelled && !boards }
        guard await wait(0.62) else { return }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) { says = true }
        guard await wait(1.5) else { return }
        withAnimation(.easeIn(duration: 0.28)) { says = false }
        guard await wait(0.18) else { return }
        show()
    }
    private func skip() { withAnimation(.easeOut(duration: 0.15)) { says = false }; began = .distantPast; show() }
    private func show() {
        boards = true
        guard clack, let u = Bundle.main.url(forResource: "clack", withExtension: "wav") else { return }
        if !AVAudioSession.sharedInstance().isOtherAudioPlaying { try? AVAudioSession.sharedInstance().setCategory(.ambient) } // silent when the phone is
        wood = try? AVAudioPlayer(contentsOf: u); wood?.volume = 0.7; wood?.play(atTime: (wood?.deviceCurrentTime ?? 0) + 0.28)
    }

    private func master(_ c: Clip?) -> some View {
        ClipView(clip: c, began: bow ? began : .distantPast, picture: { Int(max(0, min($0 - 0.45, 60)) * 60) }, done: { $0 > 4 }).accessibilityHidden(true)
    }
    private func name(_ h: CGFloat) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Look.picture("yume.webp").renderingMode(.template).resizable().aspectRatio(261 / 483, contentMode: .fit).frame(height: h).foregroundStyle(Look.ink)
            Look.picture("seal.webp").resizable().frame(width: h * 0.09, height: h * 0.09).offset(x: h * 0.16, y: h * 0.01)
        }.accessibilityElement().accessibilityLabel("Yume").accessibilityAddTraits(.isHeader)
    }
    private func board(_ b: Board, cord: Bool, _ w: CGFloat, _ h: CGFloat) -> some View {
        Button { open(b) } label: { b.picture(cord: cord).resizable().frame(width: w, height: h).clipShape(.rect(cornerRadius: cord ? 0 : w * 0.035)).overlay(alignment: .top) { if !cord { Circle().fill(Color(red: 0.2, green: 0.18, blue: 0.16)).frame(width: w * 0.065).padding(.top, w * 0.08) } }.shadow(color: .black.opacity(0.45), radius: w * 0.05, y: w * 0.04) }
            .buttonStyle(Sink()).accessibilityLabel(b.name)
            .offset(y: boards ? 0 : -h * 1.25).rotationEffect(.degrees(boards ? 0 : 5 - Double(b.rawValue) * 2), anchor: .top)
            .animation(.spring(response: 0.52, dampingFraction: 0.60).delay(Double(b.rawValue) * 0.075), value: boards)
    }
    private struct Sink: ButtonStyle { // a board gives way a little under the finger
        func makeBody(configuration c: Configuration) -> some View { c.label.brightness(c.isPressed ? 0.06 : 0).offset(y: c.isPressed ? 5 : 0).animation(.spring(response: 0.25, dampingFraction: 0.6), value: c.isPressed) }
    }
    private func bubble(_ w: CGFloat) -> some View {
        Look.picture("bubble.webp").resizable().aspectRatio(640 / 270, contentMode: .fit).frame(width: w).shadow(color: .black.opacity(0.3), radius: 8, y: 5)
            .scaleEffect(says ? 1 : 0.6, anchor: UnitPoint(x: 0.01, y: 0.70)).opacity(says ? 1 : 0).accessibilityLabel("Irasshaimase! Welcome, come on in!").accessibilityHidden(!says)
    }

    /// Upright: the name in the mist, the master at his counter, the boards where the thumb is. Drawn on 860 x 1864.
    private func tall(_ g: GeometryProxy) -> some View {
        let s = g.size, k = min(s.width / 860, s.height / 1500), x0 = (s.width - 860 * k) / 2, y0 = s.height - 1864 * k
        let head = y0 + 765 * k, top = max(g.safeAreaInsets.top, 20) + 12 * k // the name has the room above his head
        let nameHeight = min(483 * k, (head - top) * 0.86)
        let low = max(g.safeAreaInsets.bottom, 14)
        let bh = min(186 * k / Board.slim, s.height - (y0 + 1300 * k) - low - 8), bw = bh * Board.slim // never stretched
        return ZStack(alignment: .topLeading) {
            Look.garden.resizable().scaledToFill().frame(width: s.width, height: s.height, alignment: .init(horizontal: .center, vertical: .center)).offset(x: -s.height * 1.6 * 0.10 * 0.8).frame(width: s.width, height: s.height).clipped()
                .accessibilityHidden(true)
            name(nameHeight).position(x: s.width / 2, y: top + (head - top) * 0.47)
            Look.picture("counter.jpg").resizable().frame(width: max(s.width, 860 * k), height: 640 * k).offset(x: min(0, x0), y: y0 + 1224 * k).accessibilityHidden(true)
            master(clip.tall).frame(width: 627.8 * k, height: 587.2 * k).offset(x: x0 + 172 * k, y: y0 + (531.2 + 196) * k)
            bubble(520 * k).offset(x: x0 + 318 * k, y: y0 + 570 * k)
            HStack(alignment: .top, spacing: 18 * k) { ForEach(Board.allCases, id: \.self) { board($0, cord: false, bw, bh) } }
                .padding(.bottom, low * 0.5).frame(width: s.width, height: s.height - (y0 + 1262 * k), alignment: .center).clipped().offset(y: y0 + 1262 * k) // cut first, then move: the other way round nothing is left
        }.frame(width: s.width, height: s.height, alignment: .topLeading).clipped()
    }

    /// Sideways: the whole stall, as on the computer. Drawn on 1920 x 1200.
    private func wide(_ g: GeometryProxy) -> some View {
        let s = g.size, k = min(s.width / 1920, s.height / 1040), spare = s.width - 1920 * k
        let x0 = max(spare * 0.35, g.safeAreaInsets.leading * 0.6), y0 = s.height - 1200 * k + max(0, 1200 * k - s.height) * 0.62
        return ZStack(alignment: .topLeading) {
            Look.garden.resizable().scaledToFill().frame(width: s.width, height: s.height, alignment: .top).clipped().accessibilityHidden(true)
            name(470 * k).position(x: s.width - max(300 * k, g.safeAreaInsets.trailing + 220 * k), y: 285 * k)
            Color(red: 0.07, green: 0.10, blue: 0.06).opacity(0.80).frame(width: 1022 * k, height: 484 * k).offset(x: x0 + 196 * k, y: y0 + 520 * k)
            HStack(spacing: 3 * k) { ForEach(Board.allCases, id: \.self) { board($0, cord: true, 118 * k, 388 * k) } }
                .frame(width: 490 * k, height: 440 * k, alignment: .top).clipped().offset(x: x0 + 710 * k, y: y0 + 524 * k)
            Look.picture("stall.webp").resizable().frame(width: 1290 * k, height: 734 * k).offset(x: x0 + 24 * k, y: y0 + 466 * k).allowsHitTesting(false).accessibilityHidden(true)
            master(clip.wide).frame(width: 739 * k, height: 523 * k).offset(x: x0 + 221 * k, y: y0 + 509 * k).allowsHitTesting(false)
            bubble(640 * k).offset(x: x0 + 560 * k, y: y0 + 560 * k).allowsHitTesting(false)
        }.frame(width: s.width, height: s.height, alignment: .topLeading).clipped()
    }
}
