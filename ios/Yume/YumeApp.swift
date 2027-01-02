import SwiftUI
import UniformTypeIdentifiers

@main
struct YumeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    init() { Inbox.empty(); Log.begin(); Log.write("Yume \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "") on iOS \(UIDevice.current.systemVersion)") }
    var body: some Scene { WindowGroup { RootView().preferredColorScheme(.dark).tint(Look.leaf) } }
}

@MainActor
final class Home: ObservableObject {
    static let shared = Home() // the phone and the television show the same
    let player = Player()
    let models = Models()
    lazy var subs = Subtitler(player: player, models: models)
    @Published var playing = false
    @Published var busy: String?
    @Published var problem: String?
    @Published var channels = Playlist.load()
    @Published var showChannels = false
    @Published var tv = false                     // a television shows the picture
    @Published var guest: Guest?                  // the lady, where the picture is
    @Published var scene: TheatreView.Scene?      // the story stage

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
    func close() { zapping?.cancel(); coming = nil; last = nil; guest = nil; scene = nil; subs.stop(); player.close(); playing = false; Inbox.empty() }
    func leave(_ s: TheatreView.Scene) {
        guard scene == s else { return }
        scene = nil
        if s == .leave { close() } else { player.covered = false }
    }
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
    @ObservedObject private var home = Home.shared
    @Environment(\.scenePhase) private var phase
    var body: some View {
        ZStack {
            StartView(home: home, models: home.models)
            if Log.testing, CommandLine.arguments.contains("-tv") { TelevisionView(home: home, player: home.player, subs: home.subs) } // for the automatic check, which has no television
            else if home.playing { PlayerView(home: home, player: home.player, subs: home.subs, models: home.models).transition(.opacity) }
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
        if a.contains("-remote") || a.contains("-tv") { home.tv = true }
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

    var body: some View {
        GardenView { b in
            switch b {
            case .video: pick = true
            case .channels: if home.channels.isEmpty { link = true } else { home.showChannels = true }
            case .link: link = true
            case .subtitles: settings = true
            }
        }
        .overlay(alignment: .top) { status.padding(.top, 62).padding(.horizontal, 24) }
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
        .overlay { if let b = home.busy { Slip(text: b, size: 24) } }
    }

    @ViewBuilder private var status: some View {
        if let p = models.progress.min(by: { $0.key > $1.key }) {
            Slip(text: "Getting the \(ModelChoice.find(p.key)?.name ?? "") engine: \(Int(models.progress.values.reduce(0, +) / Double(max(models.progress.count, 1)) * 100)) %", size: 17, turn: 0)
        } else if let l = models.loading {
            Slip(text: "Preparing the \(l) engine.\nThe first time takes a few minutes.", size: 17, turn: 0)
        } else if !models.hasAny {
            Slip(text: "For subtitles, tap 字幕 and choose an engine.", size: 17, turn: 0)
        }
    }
}

struct ModelsView: View {
    @ObservedObject var models: Models
    @Environment(\.dismiss) private var dismiss
    @State private var tidy = false
    @State private var ticked: Set<String> = []
    @State private var sizes: [String: Int64] = [:]
    @AppStorage("clack") private var clack = true
    private var freed: Int64 { ticked.reduce(0) { $0 + (sizes[$1] ?? 0) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(tidy ? ModelChoice.all.filter { models.here.contains($0.id) } : ModelChoice.all) { m in
                        Button { press(m) } label: { row(m) }.listRowBackground(Color.clear).listRowSeparatorTint(Color(red: 0.69, green: 0.78, blue: 0.73)).alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    }
                    if tidy {
                        Button(role: .destructive) { delete() } label: {
                            Text(ticked.isEmpty ? "Tick the ones you no longer need" : "Delete \(ticked.count), frees \(ModelsView.size(freed))").font(Look.pen(22)).frame(maxWidth: .infinity, minHeight: 52)
                                .foregroundStyle(ticked.isEmpty ? Look.soft : Color(red: 1, green: 0.98, blue: 0.93)).background(ticked.isEmpty ? Color.black.opacity(0.06) : Look.red, in: .rect(cornerRadius: 12))
                        }.disabled(ticked.isEmpty).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    }
                } header: { Text(tidy ? "整理  Tidy up" : "品質  Quality").font(Look.pen(17)).textCase(nil) } footer: {
                    if tidy { Text("You can download any of them again later.").font(Look.pen(16)) } else {
                        Text("Best also downloads Balanced (216 MB), which gives quick subtitles after a jump. Speech is recognised on this phone and never sent anywhere.").font(Look.pen(16))
                    }
                }
                if !tidy {
                    if models.here.count > 1 { Button { tidy = true; ticked = []; measure() } label: { HStack { Text("Tidy up the engines"); Spacer(); Text("整理").foregroundStyle(Look.soft) } }.listRowBackground(Color.clear) }
                    if let l = models.loading { HStack { ProgressView(); Text("Preparing \(l). The first time takes a few minutes; you can already watch.") }.listRowBackground(Color.clear) }
                    if let p = models.problem { Text(p).foregroundStyle(Look.red).listRowBackground(Color.clear) }
                    Toggle(isOn: $clack) { Text("Wooden clack at the start") }.listRowBackground(Color.clear)
                    Section {
                        Text("Names, slang and songs still come out wrong now and then.")
                        Text("Engines: Whisper by OpenAI, TinyASR by Telegram, LFM2 by Liquid AI (LFM Open License). Made with Claude.")
                    }.font(Look.pen(16)).foregroundStyle(Look.soft).listRowBackground(Color.clear)
                }
            }
            .onPaper().listStyle(.plain)
            .navigationTitle(tidy ? "Tidy up" : "Subtitles").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tidy ? "Back" : "Done") { if tidy { tidy = false } else { dismiss() } } } }
        }.environment(\.colorScheme, .light)
    }

    private func row(_ m: ModelChoice) -> some View {
        HStack(spacing: 14) {
            if tidy {
                Image(systemName: ticked.contains(m.id) ? "checkmark.square.fill" : "square").font(.system(size: 24)).foregroundStyle(models.chosen == m ? Look.soft.opacity(0.35) : ticked.contains(m.id) ? Look.red : Look.ink)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 10) {
                    Text(m.name).font(Look.pen(23))
                    if models.chosen == m && models.here.contains(m.id) { Text("in use").font(Look.pen(16)).foregroundStyle(Look.green) } else if m == .recommended && !tidy { Text("for this phone").font(Look.pen(16)).foregroundStyle(Look.red) }
                }
                if !tidy { Text(m.note).font(Look.pen(16)).foregroundStyle(Look.soft) }
                if let p = models.progress[m.id] { ProgressView(value: p) }
            }
            Spacer(minLength: 8)
            if tidy { Text(ModelsView.size(sizes[m.id] ?? 0)) } else { Text(models.here.contains(m.id) ? "Ready" : "\(m.megabytes) MB").foregroundStyle(Look.green) }
        }.frame(minHeight: 50).contentShape(.rect)
    }
    private func press(_ m: ModelChoice) {
        guard tidy else { return models.get(m) }
        if models.chosen == m { return } // it would only be downloaded again
        if ticked.contains(m.id) { ticked.remove(m.id) } else { ticked.insert(m.id) }
    }
    private func delete() {
        for m in ModelChoice.all where ticked.contains(m.id) { models.remove(m) }
        ticked = []; tidy = false
    }
    private func measure() {
        for m in ModelChoice.all { if let p = m.path { sizes[m.id] = ModelsView.bytes(p) } }
    }
    static func bytes(_ u: URL) -> Int64 {
        let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
        return (e?.allObjects as? [URL] ?? []).reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0) }
    }
    static func size(_ b: Int64) -> String { b >= 1_000_000_000 ? String(format: "%.1f GB", Double(b) / 1e9) : "\(b / 1_000_000) MB" }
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
                    NavigationLink {
                        List(Array(list.enumerated()), id: \.offset) { _, c in Button(c.name) { dismiss(); home.play(c, in: list) }.listRowBackground(Color.clear) }.listStyle(.plain).onPaper().navigationTitle(name)
                    } label: { HStack { Text(name.isEmpty ? "Other" : name); Spacer(); Text("\(list.count)").foregroundStyle(Look.green) } }.listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain).onPaper()
            .searchable(text: $search)
            .navigationTitle("Channels  番組").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Remove list", role: .destructive) { home.channels = []; Playlist.save([]); dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }.environment(\.colorScheme, .light)
    }
}
