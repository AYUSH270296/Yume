import SwiftUI
import UniformTypeIdentifiers

@main
struct YumeApp: App {
    init() { Inbox.empty(); Log.begin(); Log.write("Yume \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "") on iOS \(UIDevice.current.systemVersion)") }
    var body: some Scene { WindowGroup { RootView().preferredColorScheme(.dark).tint(Look.gold) } }
}

enum Look {
    static let scene = Image(uiImage: UIImage(named: "scene.jpg") ?? UIImage()), room = Image(uiImage: UIImage(named: "room.jpg") ?? UIImage())
    static let night = Color(red: 0.07, green: 0.05, blue: 0.10), panel = Color(red: 0.13, green: 0.09, blue: 0.18)
    static let gold = Color(red: 1.0, green: 0.86, blue: 0.68), red = Color(red: 0.80, green: 0.20, blue: 0.27)
}

@MainActor
final class Home: ObservableObject {
    let player = Player()
    let models = Models()
    lazy var subs = Subtitler(player: player, models: models)
    @Published var playing = false
    @Published var busy: String?
    @Published var problem: String?
    @Published var channels = Playlist.load()
    @Published var showChannels = false

    @Published private(set) var zap = Zap()
    /// The name of what comes next, until it is open.
    @Published private(set) var coming: String?
    private var zapping: Task<Void, Never>?, last: Zap? // as it was, in case the next one does not open

    /// Plays a channel. The group is what the side buttons switch through.
    func play(_ c: Channel, in group: [Channel]? = nil) {
        if let group { zap.channels = group }
        play(c.item, from: .channel(c))
    }
    /// Goes to the next (1) or previous (-1) channel or video.
    func step(_ d: Int) {
        guard let s = d < 0 ? zap.before : zap.after else { return }
        if case .file(let u) = s.source, !FileManager.default.fileExists(atPath: u.path) { problem = "This file is no longer there."; return }
        if last == nil { last = zap }
        zap.play(s); coming = s.title // the name changes at once, so one can press again right away
        zapping?.cancel()
        zapping = Task {
            try? await Task.sleep(for: .seconds(0.5)) // zapping through ten channels should not open ten connections
            guard !Task.isCancelled else { return }
            Log.write("step \(d)")
            switch s.source {
            case .channel(let c): play(c)
            case .file(let u): open(file: u)
            case .link(let l): open(link: l)
            }
        }
    }

    func play(_ item: Item, from source: Source? = nil) {
        if let source { zap.play(Stop(source: source, title: item.title)) }
        last = nil; coming = nil
        if playing { subs.stop() }
        player.replacing = { [weak self] i in self?.subs.stop(); self?.player.open(i); self?.subs.start(i) }
        player.open(item); subs.start(item); playing = player.item != nil; if !playing { problem = player.problem } }
    func close() { zapping?.cancel(); coming = nil; last = nil; subs.stop(); player.close(); playing = false; Inbox.empty() }
    /// Starts the same thing again, for example with another player.
    func again() { if let i = player.item { subs.stop(); player.open(i); subs.start(i) } }

    func open(file u: URL) {
        let allowed = u.startAccessingSecurityScopedResource()
        defer { if allowed { u.stopAccessingSecurityScopedResource() } }
        if ["m3u", "m3u8"].contains(u.pathExtension.lowercased()), let t = try? String(contentsOf: u, encoding: .utf8), Playlist.isList(t) { return use(Playlist.parse(t)) }
        guard FileManager.default.isReadableFile(atPath: u.path) else { problem = "iOS does not let Yume read this file. Copy it into Files → On My iPhone → Yume and open it from there."; Log.write("not readable"); return }
        let size = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        play(Item(title: u.deletingPathExtension().lastPathComponent, url: u.path, key: "file:\(u.lastPathComponent):\(size)", scoped: allowed ? u : nil), from: .file(u))
    }

    func open(link raw: String) {
        let link = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard link.contains("://") else { problem = "Please paste a complete link, starting with http:// or https://."; return }
        busy = "Opening…"
        Task {
            defer { busy = nil }
            do {
                if let id = YouTubeLink.id(link) { play(try await YouTubeLink.resolve(id), from: .link(link)) }
                else if let list = try await Playlist.fetch(link) { use(list) }
                else { play(Item(title: URL(string: link)?.lastPathComponent ?? link, url: link, key: "stream:" + link), from: .link(link)) }
            } catch {
                Log.write("open: \(error)")
                if let last { zap = last }
                last = nil; coming = nil
                problem = YouTubeLink.id(link) != nil ? "YouTube did not let Yume open this video. YouTube changes often, so a newer version of Yume may be needed.\n\n\(error.localizedDescription)" : error.localizedDescription
            }
        }
    }

    private func use(_ list: [Channel]) {
        guard !list.isEmpty else { problem = "This playlist has no channels Yume can play."; return }
        channels = list
        Playlist.save(list)
        showChannels = true
    }
}

struct RootView: View {
    @StateObject private var home = Home()
    @Environment(\.scenePhase) private var phase
    var body: some View {
        ZStack {
            StartView(home: home, models: home.models)
            if home.playing { PlayerView(home: home, player: home.player, subs: home.subs, models: home.models).transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.3), value: home.playing)
        .onChange(of: phase) { _, p in
            guard p != .inactive else { return }
            home.player.scene(active: p == .active); home.subs.scene(active: p == .active)
        }
        .onOpenURL { home.open(file: $0) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in home.models.shrink() }
        .task { if home.models.hasAny { Task { await home.models.load() } }; await demo() } // have the model ready before the first video
    }

    /// Used by the automatic check on GitHub: plays a file from the app's folder and loads a small model.
    private func demo() async {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-player"), a.count > i + 1 { UserDefaults.standard.set(a[i + 1], forKey: "player") }
        if a.contains("-japanese") { home.models.get(.japanese) }
        if a.contains("-light") { home.models.get(.light) }
        if a.contains("-small") { home.models.get(.small) }
        if a.contains("-best") { home.models.get(.best) }
        if a.contains("-landscape"), let w = UIApplication.shared.connectedScenes.first as? UIWindowScene { w.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) }
        // Picture and sound as two files, the way YouTube sends them.
        if let i = a.firstIndex(of: "-pair"), a.count > i + 2, let p = URL(string: a[i + 1]), let s = URL(string: a[i + 2]) {
            do { home.play(try await YouTubeLink.item(["picture": p, "sound": s], title: "Pair", key: "youtube:pair")) } catch { Log.write("pair: \(error.localizedDescription)") }
            return
        }
        // A finished video as a stream with separate sound, the other way YouTube sends them.
        if let i = a.firstIndex(of: "-tube"), a.count > i + 1, let u = URL(string: a[i + 1]) {
            do { let m = try await Manifest(u); Log.write("tube: live \(m.live), \(m.note)"); home.play(try await YouTubeLink.item([:], m, title: "Tube", key: "youtube:tube")) } catch { Log.write("tube: \(error.localizedDescription)") }
            return
        }
        if let i = a.firstIndex(of: "-link"), a.count > i + 1 { return home.open(link: a[i + 1]) }
        guard let i = a.firstIndex(of: "-demo"), a.count > i + 1 else { return }
        if a.contains("-steps") { // goes to the next video and back, as with the side buttons
            Task { for d in [1, 1, -1] { try? await Task.sleep(for: .seconds(12)); home.step(d); Log.write("now \(home.zap.now?.title ?? "-"), before \(home.zap.before?.title ?? "-"), after \(home.zap.after?.title ?? "-")") } }
        }
        home.open(file: URL.documentsDirectory.appending(path: a[i + 1]))
    }
}

struct StartView: View {
    @ObservedObject var home: Home
    @ObservedObject var models: Models
    @State private var pick = false
    @State private var link = false
    @State private var address = ""
    @State private var settings = false
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        GeometryReader { g in
            if g.size.width > g.size.height { wide(g) } else { tall(g) }
        }
        .background(Look.night)
        .ignoresSafeArea()
        .sheet(isPresented: $pick) { OpenView(home: home) }
        .alert("Open a link", isPresented: $link) {
            TextField("https://", text: $address).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            Button("Open") { home.open(link: address) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("A YouTube video, an IPTV playlist (M3U) or a web stream.") }
        .alert("Yume", isPresented: Binding(get: { home.problem != nil }, set: { if !$0 { home.problem = nil } })) { Button("OK") {} } message: { Text(home.problem ?? "") }
        .sheet(isPresented: $settings) { ModelsView(models: models) }
        .sheet(isPresented: $home.showChannels) { ChannelsView(home: home) }
        .overlay { if let b = home.busy { ProgressView(b).padding(24).background(Look.panel, in: .rect(cornerRadius: 16)) } }
    }

    private func wide(_ g: GeometryProxy) -> some View {
        ZStack(alignment: .topTrailing) {
            Look.scene.resizable().aspectRatio(contentMode: .fill).frame(width: g.size.width, height: g.size.height, alignment: .top).clipped()
                .accessibilityLabel("Yume")
            buttons(low: true).frame(width: g.size.width * 0.42).padding(.trailing, g.size.width * 0.035).padding(.top, min(g.size.width * 9 / 16 * 0.55, g.size.height - 132))
        }
    }

    private func tall(_ g: GeometryProxy) -> some View {
        let top = min(g.size.height * 0.56, g.size.width * 1.12)
        return VStack(spacing: 0) {
            // Only the left part of the wide picture, with the maiko in front of the moon.
            Look.scene.resizable().frame(width: top * 16 / 9, height: top).offset(x: g.size.width / 2 - top * 16 / 9 * 0.325)
                .frame(width: g.size.width, height: top, alignment: .leading).clipped().accessibilityHidden(true)
            VStack(spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text("YUME").font(.system(size: 46, weight: .bold, design: .serif)).kerning(8)
                    Text("夢").font(.custom("HiraMinProN-W6", size: 34))
                }.foregroundStyle(Look.gold)
                buttons(low: false)
                Spacer(minLength: 0)
            }.padding(.top, 22).padding(.horizontal, 22).frame(maxWidth: 560, maxHeight: .infinity).frame(maxWidth: .infinity).background(Look.panel)
        }
    }

    private func buttons(low: Bool) -> some View {
        VStack(spacing: low ? 7 : 10) {
            HStack(spacing: 10) { item("Open video", "play.fill", main: true) { pick = true }; item("Link", "link") { link = true } }
            HStack(spacing: 10) {
                item("Channels", "tv") { if home.channels.isEmpty { link = true } else { home.showChannels = true } }
                item("Subtitles", "captions.bubble") { settings = true }
            }
            status
        }
    }

    @ViewBuilder private var status: some View {
        if let p = models.progress.min(by: { $0.key > $1.key }) {
            ProgressView(value: models.progress.values.reduce(0, +) / Double(max(models.progress.count, 1))) { Text("Downloading \(ModelChoice.find(p.key)?.name ?? "") model").font(.footnote) }
        } else if let l = models.loading {
            HStack { ProgressView(); Text("Preparing the \(l) model. The first time takes a few minutes.").font(.footnote) }
        } else if !models.hasAny {
            Text("Tap Subtitles to download a speech model.").font(.footnote).shadow(radius: 3)
        }
    }

    private func item(_ t: String, _ icon: String, main: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Label(t, systemImage: icon).font(.system(.body, design: .serif).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: height == .compact ? 38 : 48).background(main ? Look.red : Look.night.opacity(0.82), in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Look.gold.opacity(0.35)))
        }.foregroundStyle(.white)
    }
}

struct ModelsView: View {
    @ObservedObject var models: Models
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(ModelChoice.all) { m in
                        Button { models.get(m) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack { Text(m.name).font(.headline); if m == .recommended { Text("For this phone").font(.caption2).padding(.horizontal, 7).padding(.vertical, 2).background(Look.red, in: .capsule) } }
                                    Text(m.note).font(.footnote).foregroundStyle(.secondary)
                                    if let p = models.progress[m.id] { ProgressView(value: p) }
                                }
                                Spacer()
                                if models.chosen == m && models.here.contains(m.id) { Image(systemName: "checkmark.circle.fill") }
                                else if models.here.contains(m.id) { Image(systemName: "circle") }
                                else { Label("\(m.megabytes) MB", systemImage: "arrow.down.circle").font(.footnote) }
                            }
                        }
                        .foregroundStyle(.white).alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        .swipeActions { if models.here.contains(m.id) { Button("Delete", role: .destructive) { models.remove(m) } } }
                    }
                } header: { Text("Speech model") } footer: {
                    Text("Best also downloads Balanced (216 MB), which gives quick subtitles after a jump. Models come from Hugging Face and GitHub. Japanese is TinyASR by Telegram with LFM2 by Liquid AI, under the LFM Open License; the others are Whisper by OpenAI. Speech is recognised on this phone and never sent anywhere.")
                }
                if let l = models.loading { Section { HStack { ProgressView(); Text("Preparing \(l). The first time takes a few minutes; you can already watch.") } } }
                if let p = models.problem { Section { Text(p).foregroundStyle(.orange) } }
                Section("Please expect") {
                    Text("Subtitles are made by AI. They help you follow a show, but names, slang and songs often come out wrong.")
                    Text("Yume was made with Claude, Anthropic's AI.")
                }.font(.footnote)
            }
            .navigationTitle("Subtitles").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

struct ChannelsView: View {
    @ObservedObject var home: Home
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss
    private var groups: [(String, [Channel])] {
        let found = search.isEmpty ? home.channels : home.channels.filter { $0.name.localizedCaseInsensitiveContains(search) || $0.group.localizedCaseInsensitiveContains(search) }
        return Dictionary(grouping: found, by: \.group).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
    }
    var body: some View {
        NavigationStack {
            List {
                ForEach(groups, id: \.0) { name, list in
                    NavigationLink("\(name) (\(list.count))") {
                        List(Array(list.enumerated()), id: \.offset) { _, c in Button(c.name) { dismiss(); home.play(c, in: list) }.foregroundStyle(.white) }.navigationTitle(name)
                    }
                }
            }
            .searchable(text: $search)
            .navigationTitle("Channels").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Remove list", role: .destructive) { home.channels = []; Playlist.save([]); dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
