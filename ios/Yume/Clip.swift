import ImageIO
import SwiftUI

/// A moving picture with a see-through background: a small header, then one WebP picture after another.
/// Pictures are unpacked ahead of time on another thread, so the movement stays smooth.
final class Clip: @unchecked Sendable {
    let size: CGSize, count: Int
    private let data: Data, parts: [Range<Int>]
    private let lock = NSLock(), queue = DispatchQueue(label: "clip", qos: .userInteractive, attributes: .concurrent)
    private var ready: [Int: CGImage] = [:], asked: Set<Int> = []
    private static let ahead = 14

    init?(_ name: String) {
        guard let u = Bundle.main.url(forResource: name, withExtension: "pack"), let d = try? Data(contentsOf: u, options: .mappedIfSafe), d.count > 16, d.prefix(4) == Data("YUM1".utf8) else { return nil }
        func n(_ at: Int) -> Int { Int(d[at]) | Int(d[at + 1]) << 8 | Int(d[at + 2]) << 16 | Int(d[at + 3]) << 24 }
        let c = n(12)
        guard c > 0, d.count > 16 + c * 4 else { return nil }
        var at = 16 + c * 4, p: [Range<Int>] = []
        for i in 0 ..< c { let l = n(16 + i * 4); p.append(at ..< at + l); at += l }
        guard at <= d.count else { return nil }
        data = d; parts = p; count = c; size = CGSize(width: n(4), height: n(8))
    }
    private func unpack(_ i: Int) -> CGImage? {
        guard let s = CGImageSourceCreateWithData(data.subdata(in: parts[i]) as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
    /// The picture, if it is ready. Asks for the ones that come next.
    func frame(_ i: Int) -> CGImage? {
        let i = min(max(i, 0), count - 1)
        lock.lock(); defer { lock.unlock() }
        for j in i ..< min(i + Clip.ahead, count) where ready[j] == nil && !asked.contains(j) {
            asked.insert(j)
            queue.async { [weak self] in
                guard let self else { return }
                let c = unpack(j)
                lock.lock(); ready[j] = c; lock.unlock()
            }
        }
        ready = ready.filter { $0.key >= i - 1 }
        asked = asked.filter { $0 >= i - 1 }
        return ready[i]
    }
}

/// Plays a clip, with a picture number for every moment. Stops asking for time once `done` says so.
struct ClipView: UIViewRepresentable {
    let clip: Clip?
    let began: Date
    let picture: (Double) -> Int
    let done: (Double) -> Bool

    final class Screen: UIView {
        var clip: Clip?, began = Date(), picture: (Double) -> Int = { _ in 0 }, done: (Double) -> Bool = { _ in true }
        private var link: CADisplayLink?, shown = -1
        override func didMoveToWindow() {
            super.didMoveToWindow()
            link?.invalidate(); link = nil
            guard window != nil else { return }
            layer.contentsGravity = .resize
            let l = CADisplayLink(target: self, selector: #selector(tick))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
            l.add(to: .main, forMode: .common)
            link = l
        }
        @objc private func tick(_ l: CADisplayLink) {
            let t = Date().timeIntervalSince(began), i = picture(t)
            guard i != shown, let c = clip?.frame(i) else { if done(t), shown >= 0, i == shown { l.isPaused = true }; return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            layer.contents = c; shown = i
            CATransaction.commit()
        }
        func wake() { link?.isPaused = false }
    }
    func makeUIView(context: Context) -> Screen { let s = Screen(); s.isUserInteractionEnabled = false; s.isAccessibilityElement = false; return s }
    func updateUIView(_ s: Screen, context: Context) { s.clip = clip; s.began = began; s.picture = picture; s.done = done; s.wake() }
}
