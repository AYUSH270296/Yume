import SwiftUI

/// While the screen is shared with a television, iOS offers the app a screen of its own there. Yume draws the picture for it:
/// as wide as the television, however the phone is held, and with the lines in it. The phone becomes the remote.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ app: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowExternalDisplayNonInteractive { c.delegateClass = Television.self }
        return c
    }
}

final class Television: UIResponder, UIWindowSceneDelegate {
    private var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let screen = scene.screen
        if let best = screen.preferredMode, best != screen.currentMode { screen.currentMode = best }
        screen.overscanCompensation = .none // every line of the television is used, nothing is made smaller
        Home.shared.tv = true // first the phone lets go of the picture
        let w = UIWindow(windowScene: scene)
        w.rootViewController = UIHostingController(rootView: TelevisionView(home: .shared, player: Home.shared.player, subs: Home.shared.subs))
        w.isHidden = false
        window = w
        Log.write("television: \(Int(screen.nativeBounds.width))x\(Int(screen.nativeBounds.height))")
    }
    func sceneDidDisconnect(_ scene: UIScene) { window?.rootViewController = nil; window = nil; Home.shared.tv = false; Log.write("television: gone") }
}

/// What the television shows.
struct TelevisionView: View {
    @ObservedObject var home: Home
    @ObservedObject var player: Player
    @ObservedObject var subs: Subtitler
    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.black
                if home.playing, home.tv {
                    Picture(home: home, player: player, subs: subs, low: g.size.height * 0.03, big: true)
                    if let scene = home.scene { TheatreView(scene: scene) { home.leave(scene) }.id(scene) }
                } else { // nothing is on: the garden, with the name
                    Look.garden.resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
                    Look.picture("yume.webp").renderingMode(.template).resizable().aspectRatio(261 / 483, contentMode: .fit).foregroundStyle(Look.ink)
                        .frame(height: g.size.height * 0.5).position(x: g.size.width * 0.84, y: g.size.height * 0.36)
                }
            }
        }.ignoresSafeArea().persistentSystemOverlays(.hidden)
    }
}

/// The phone while the television has the picture. Dark and still, which saves its battery.
struct RemoteView: View {
    @ObservedObject var player: Player
    @ObservedObject var subs: Subtitler
    var body: some View {
        GeometryReader { g in
            ZStack {
                Look.garden.resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped().overlay(Look.night.opacity(0.78))
                VStack(spacing: 8) {
                    Text("On the television").font(Look.pen(19)).foregroundStyle(Look.pale)
                    Text(subs.text).font(.system(size: 21, weight: .semibold)).multilineTextAlignment(.center).lineLimit(3).foregroundStyle(.white)
                }.padding(.horizontal, 70).position(x: g.size.width / 2, y: g.size.height * 0.28)
            }
        }
    }
}
