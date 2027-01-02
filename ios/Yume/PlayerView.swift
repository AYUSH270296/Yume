import SwiftUI

/// When a decoration appears.
enum When: String { case auto, always, never }

/// What one came for: the video, in its room or alone, with its lines. The phone shows it, or the television.
struct Picture: View {
    @ObservedObject var home: Home
    @ObservedObject var player: Player
    @ObservedObject var subs: Subtitler
    var low: CGFloat = 14 // how much of the lower edge is taken, by buttons for example
    var big = false       // on a television
    @AppStorage("look.room") private var room = When.auto
    @AppStorage("subs.size") private var size = 1.0
    // The glass of the television, as parts of the picture of the room.
    private let glass = CGRect(x: 0.232, y: 0.055, width: 0.480, height: 0.640)

    var body: some View {
        GeometryReader { g in
            let old = player.shape > 1 && player.shape < 1.52 // 1.5: copies of DVDs without a mark for their shape
            let inRoom = player.shape > 0 && !player.fill && (room == .always || room == .auto && old)
            let place = inRoom ? glassFrame(g.size) : CGRect(origin: .zero, size: g.size)
            ZStack(alignment: .topLeading) {
                Color.black
                if inRoom { // a still picture: nothing to redraw, so it costs no battery
                    let r = roomFrame(g.size)
                    Color(red: 0.06, green: 0.05, blue: 0.03)
                    Look.room.resizable().frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY).accessibilityHidden(true)
                }
                let shape = pictureSize(place.size)
                VideoView(layer: player.layer) // black bars inside the video lie outside the frame
                    .frame(width: shape.width / (1 - 2 * player.bars.x), height: shape.height / (1 - 2 * player.bars.y))
                    .frame(width: shape.width, height: shape.height).clipped().frame(width: place.width, height: place.height)
                    .clipShape(.rect(cornerRadius: inRoom ? place.height * 0.045 : 0)).offset(x: place.minX, y: place.minY)
                if let guest = home.guest { GuestView(guest: guest) { home.guest = nil } }
                caption(place, g).allowsHitTesting(false) // in front of her: nothing may cover a line
            }
        }
    }

    /// Sideways the whole room fills the screen. Upright, one sits closer to the television.
    private func roomFrame(_ s: CGSize) -> CGRect {
        if s.width > s.height { return CGRect(x: 0, y: 0, width: s.width, height: max(s.width * 9 / 16, s.height)) }
        let w = s.width * 0.9 / glass.width, h = w * 9 / 16
        return CGRect(x: s.width / 2 - glass.midX * w, y: (s.height - h) / 2, width: w, height: h)
    }
    private func glassFrame(_ s: CGSize) -> CGRect {
        let r = roomFrame(s)
        return CGRect(x: r.minX + glass.minX * r.width, y: r.minY + glass.minY * r.height, width: glass.width * r.width, height: glass.height * r.height)
    }

    private func pictureSize(_ s: CGSize) -> CGSize {
        guard player.shape > 0, s.height > 0 else { return s }
        let wide = (player.shape > s.width / s.height) != player.fill
        return wide ? CGSize(width: s.width, height: s.width / player.shape) : CGSize(width: s.height * player.shape, height: s.height)
    }

    private func caption(_ place: CGRect, _ g: GeometryProxy) -> some View {
        // Where the picture really is, so that lines sit on it rather than below it.
        let h = min(place.height, pictureSize(place.size).height)
        let bottom = place.midY + h / 2
        let points = (big ? g.size.height * (place.width < g.size.width ? 0.044 : 0.058) : max(15, min(place.width / 30, 26))) * size
        return VStack(spacing: 6) {
            if let n = subs.note { Text(n).font(big ? .system(size: g.size.height * 0.028) : .footnote).padding(.horizontal, 12).padding(.vertical, 6).background(Look.night.opacity(0.75), in: .capsule) }
            if !subs.text.isEmpty {
                Text(subs.text).font(.system(size: points, weight: .semibold)).multilineTextAlignment(.center).foregroundStyle(.white)
                    .shadow(color: .black, radius: 1, x: 1, y: 1).shadow(color: .black, radius: 3)
            }
        }
        .frame(width: max(place.width * 0.92, 1)).frame(maxHeight: .infinity, alignment: .bottom)
        .frame(height: max(min(bottom, g.size.height - low) - h * 0.04, 1), alignment: .bottom)
        .offset(x: place.minX + place.width * 0.04)
    }
}

struct PlayerView: View {
    @ObservedObject var home: Home
    @ObservedObject var player: Player
    @ObservedObject var subs: Subtitler
    @ObservedObject var models: Models
    @State private var controls = true
    @State private var hide: Task<Void, Never>?
    @State private var drag: Double?
    @State private var menu = false
    @AppStorage("look.room") private var room = When.auto
    @AppStorage("look.theatre") private var theatre = When.auto
    @AppStorage("subs.size") private var size = 1.0
    @AppStorage("visitors") private var visitors = true
    @State private var greeted = false
    private var period: Bool { theatre == .always || theatre == .auto && player.item.map(Shows.isPeriod) == true }

    var body: some View {
        GeometryReader { g in
            Group {
                if home.tv { RemoteView(player: player, subs: subs) } else { Picture(home: home, player: player, subs: subs, low: controls ? 96 : 14) }
            }
            .contentShape(.rect)
            .onTapGesture(count: 2) { p in player.skip(p.x < g.size.width / 2 ? -10 : 10) }
            .onTapGesture { show(home.tv || !controls) }
            .overlay { if controls || player.problem != nil { panel(g) } }
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(controls ? .automatic : .hidden)
        .background(.black)
        .overlay { if let scene = home.scene, !home.tv { TheatreView(scene: scene) { home.leave(scene) }.id(scene) } }
        .onChange(of: home.tv) { show(true) }
        .onAppear {
            show(true)
            if period { home.scene = .begin; player.covered = true }
        }
        .onChange(of: player.audioTracks.isEmpty) { _, none in // the video has opened
            guard !none, !greeted, visitors, !period, let item = player.item else { return }
            greeted = true
            Task { try? await Task.sleep(for: .seconds(1)); home.guest = Shows.guest(for: item, duration: player.duration) }
        }
        .onChange(of: player.ended) { _, end in
            guard end else { return }
            if period { home.scene = .end } else if visitors { home.guest = .says("The end already?\nSweet dreams!") }
        }
        .sheet(isPresented: $menu) { OptionsView(home: home, player: player, subs: subs, models: models, room: $room, theatre: $theatre, visitors: $visitors, size: $size).presentationDetents([.medium, .large]) }
    }

    private func show(_ on: Bool) {
        withAnimation(.easeOut(duration: 0.2)) { controls = on }
        hide?.cancel()
        guard on, !home.tv else { return } // on a remote, the buttons stay
        hide = Task {
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled, drag == nil, player.wantsToPlay, player.problem == nil { withAnimation(.easeOut(duration: 0.4)) { controls = false } }
        }
    }

    private func panel(_ g: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                button("xmark", "Close") { if period && !player.ended && player.problem == nil { player.covered = true; home.scene = .leave } else { home.close() } }
                Text(home.coming ?? player.item?.title ?? "").font(Look.pen(20)).lineLimit(1)
                Spacer()
                button(player.fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", "Fill the screen") { player.fill.toggle(); show(true) }
                button("captions.bubble", "Subtitles and sound") { menu = true }
            }
            Spacer()
            HStack(spacing: 8) {
            side(home.zap.before, "chevron.left", "Previous", -1)
            Spacer(minLength: 0)
            if let b = home.busy { ProgressView(b).padding().background(Look.panel, in: .rect(cornerRadius: 14)) }
            else if let p = player.problem { Text(p).padding().background(Look.panel, in: .rect(cornerRadius: 14)) } else {
                HStack(spacing: g.size.width > g.size.height ? 44 : 14) {
                    button("gobackward.10", "Back 10 seconds", 26) { player.skip(-10); show(true) }
                    button(player.wantsToPlay ? "pause.fill" : "play.fill", player.wantsToPlay ? "Pause" : "Play", 38) { player.toggle(); show(true) }
                    button("goforward.10", "Forward 10 seconds", 26) { player.skip(10); show(true) }
                }
            }
            Spacer(minLength: 0)
            side(home.zap.after, "chevron.right", "Next", 1)
            }
            Spacer()
            if player.duration > 0 { timeline }
        }
        .padding(.horizontal, max(20, g.safeAreaInsets.leading + 8)).padding(.top, max(14, g.safeAreaInsets.top + 6)).padding(.bottom, max(14, g.safeAreaInsets.bottom + 4))
        .background { LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false) }
        .transition(.opacity)
    }

    /// To the previous or next channel or video, with its name below.
    @ViewBuilder private func side(_ s: Stop?, _ icon: String, _ name: String, _ d: Int) -> some View {
        if let s {
            Button { home.step(d); show(true) } label: {
                VStack(spacing: 6) {
                    Image(systemName: icon).font(.system(size: 20, weight: .bold)).frame(width: 46, height: 46).background(Look.night.opacity(0.65), in: .circle).overlay(Circle().stroke(Look.pale.opacity(0.5)))
                    Text(s.title).font(.caption2).lineLimit(2).multilineTextAlignment(.center).shadow(color: .black, radius: 2)
                }.frame(width: 72).contentShape(.rect)
            }
            .foregroundStyle(.white).accessibilityLabel("\(name): \(s.title)")
        } else { Color.clear.frame(width: 72, height: 46).allowsHitTesting(false).accessibilityHidden(true) }
    }

    private var timeline: some View {
        let now = drag ?? player.time
        return HStack(spacing: 12) {
            Text(clock(now)).monospacedDigit().font(.footnote)
            GeometryReader { b in
                let x = { (t: Double) in b.size.width * min(max(t / player.duration, 0), 1) }
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25)).frame(height: 5)
                    ForEach(Array(subs.done.enumerated()), id: \.offset) { _, s in // the part that has subtitles
                        Capsule().fill(Look.pale.opacity(0.45)).frame(width: max(x(s.b) - x(s.a), 0), height: 5).offset(x: x(s.a))
                    }
                    Capsule().fill(Look.leaf).frame(width: x(now), height: 5)
                    Circle().fill(Look.pale).frame(width: 16, height: 16).offset(x: x(now) - 8)
                }
                .frame(maxHeight: .infinity).contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag = min(max($0.location.x / b.size.width, 0), 1) * player.duration }
                    .onEnded { _ in if let d = drag { player.seek(d) }; drag = nil; show(true) })
            }.frame(height: 32)
            .accessibilityElement().accessibilityLabel("Position").accessibilityValue(clock(now))
            .accessibilityAdjustableAction { player.skip($0 == .increment ? 10 : -10) }
            Text(clock(player.duration)).monospacedDigit().font(.footnote)
        }
    }

    private func button(_ icon: String, _ name: String, _ size: CGFloat = 19, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: size, weight: .semibold)).frame(width: max(44, size + 20), height: max(44, size + 20)).contentShape(.rect) }
            .foregroundStyle(.white).accessibilityLabel(name)
    }

    private func clock(_ t: Double) -> String {
        let s = Int(max(0, t))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct OptionsView: View {
    let home: Home
    @AppStorage("player") private var choice = PlayerChoice.auto
    @AppStorage("trim") private var trim = true
    @ObservedObject var player: Player
    @ObservedObject var subs: Subtitler
    @ObservedObject var models: Models
    @Binding var room: When
    @Binding var theatre: When
    @Binding var visitors: Bool
    @Binding var size: Double
    @State private var choose = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Subtitles") {
                    Toggle("Write subtitles", isOn: $subs.on)
                    Picker("Spoken language", selection: $subs.language) {
                        Text("Recognise it").tag("auto")
                        ForEach(Languages.common, id: \.self) { Text(Languages.name($0) ?? $0).tag($0) }
                    }
                    Picker("Show", selection: $subs.translate) { Text("In English").tag(true); Text("As spoken").tag(false) }
                    if subs.translate && !models.chosen.translates { Text("The chosen engine cannot translate, so subtitles stay in the spoken language.").font(.footnote).foregroundStyle(.orange) }
                    Toggle("Pause when they are not ready", isOn: $subs.wait)
                    Picker("Size", selection: $size) { Text("Small").tag(0.85); Text("Normal").tag(1.0); Text("Large").tag(1.3) }
                    Button("Engine: \(models.chosen.name)") { choose = true }
                    if let u = subs.srt { ShareLink("Save as .srt", item: u) }
                }
                if !player.subtitleTracks.isEmpty {
                    Section("Subtitles in this video") {
                        row("Yume's subtitles", player.ownTrack == nil) { player.useOwn(nil) }
                        ForEach(player.subtitleTracks) { t in row(t.name, player.ownTrack == t.id) { player.useOwn(t) } }
                    }
                }
                if player.audioTracks.count > 1 { Section("Sound") { ForEach(player.audioTracks) { t in row(t.name, t.selected) { player.choose(t) } } } }
                if player.item?.isLocal != true { // files always play with mpv
                    Section {
                        Picker("Player", selection: $choice) { ForEach(PlayerChoice.allCases, id: \.self) { Text($0.name).tag($0) } }
                    } header: { Text("Playback") } footer: {
                        Text("Playing with \(player.usesApple ? "Apple's player" : player.fast ? "mpv, low latency" : "mpv"). Automatic takes Apple's player for HLS and TS channels and MP4 files, which keeps the phone coolest, and mpv for the rest. Low latency is closest to live, but leaves no time for AI subtitles.")
                    }
                }
                Section {
                    Picker("Television room", selection: $room) { Text("For 4:3 shows").tag(When.auto); Text("Always").tag(When.always); Text("Never").tag(When.never) }
                    Picker("Story stage", selection: $theatre) { Text("For period dramas").tag(When.auto); Text("Always").tag(When.always); Text("Never").tag(When.never) }
                    Toggle("The lady looks in", isOn: $visitors)
                } header: { Text("Look") } footer: { Text("She winks when the title is a little spicy.") }
                Section { ShareLink("Send the log", item: Log.url) } footer: { Text("If something goes wrong with this video, send this file. It contains no titles and no addresses.") }
                Section {
                    Picker("Effort", selection: $subs.power) { ForEach(Power.allCases, id: \.self) { Text($0.name).tag($0) } }
                    Toggle("Remove black bars inside videos", isOn: $trim)
                } header: { Text("Phone") } footer: { Text("Yume works ahead in short bursts and then rests. It slows down when the phone gets warm or is in Low Power Mode.") }
            }
            .onPaper()
            .navigationTitle(player.item?.title ?? "").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onChange(of: choice) { home.again(); dismiss() }
            .sheet(isPresented: $choose) { ModelsView(models: models) }
        }.environment(\.colorScheme, .light)
    }

    private func row(_ t: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button { act(); dismiss() } label: { HStack { Text(t); Spacer(); if on { Image(systemName: "checkmark") } } }.foregroundStyle(Look.ink)
    }
}
