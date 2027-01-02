import SwiftUI

/// Something that can be opened, so that one can go back to it.
enum Source: Equatable { case channel(Channel), file(URL), link(String) }
struct Stop: Equatable { let source: Source; let title: String }

/// Where the two buttons at the sides of the picture lead: to the next channel of the group, the next file in Yume's folder,
/// or back to what was watched before.
struct Zap {
    private(set) var now: Stop?
    private(set) var past: [Stop] = [], future: [Stop] = []
    private(set) var before: Stop?, after: Stop?
    /// The channels to switch through, those of the group the last one was chosen from.
    var channels: [Channel] = []

    mutating func play(_ s: Stop) {
        if let old = now, old.source != s.source {
            if past.last?.source == s.source { past.removeLast(); future.append(old) }
            else if future.last?.source == s.source { future.removeLast(); past.append(old) }
            else { past = Array((past + [old]).suffix(50)); future = [] }
        }
        now = s
        look()
    }

    /// Looks what is next to the one that plays. Not done while drawing, because it reads the folder.
    private mutating func look() {
        before = past.last; after = future.last
        switch now?.source {
        case .channel(let c):
            guard let i = channels.firstIndex(of: c), channels.count > 1 else { return }
            let n = channels.count, a = channels[(i + n - 1) % n], b = channels[(i + 1) % n]
            before = Stop(source: .channel(a), title: a.name); after = Stop(source: .channel(b), title: b.name)
        case .file(let u):
            let list = Shelf.videos()
            guard let i = list.firstIndex(where: { $0.lastPathComponent == u.lastPathComponent }), u.deletingLastPathComponent().lastPathComponent == URL.documentsDirectory.lastPathComponent, list.count > 1 else { return }
            let stop = { (u: URL) in Stop(source: .file(u), title: u.deletingPathExtension().lastPathComponent) }
            before = i > 0 ? stop(list[i - 1]) : nil; after = i + 1 < list.count ? stop(list[i + 1]) : nil
        default: break
        }
    }
}

/// The files in Yume's folder.
enum Shelf {
    static let videoKinds: Set = ["mkv", "mp4", "m4v", "mov", "avi", "ts", "m2ts", "mts", "webm", "flv", "wmv", "mpg", "mpeg", "vob", "ogm", "rmvb", "3gp", "mp3", "m4a", "aac", "flac", "wav", "ogg", "opus"]
    static func files(_ kinds: Set<String>) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: .documentsDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { kinds.contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    static func videos() -> [URL] { files(videoKinds) }
}
