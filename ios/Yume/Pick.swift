import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Apple's file window. It hands over a copy, because apps installed outside the App Store often may not open files in place.
/// On the phone itself such a copy takes no time and no extra space.
struct FilePicker: UIViewControllerRepresentable {
    let done: (URL?) -> Void
    final class Judge: NSObject, UIDocumentPickerDelegate {
        let done: (URL?) -> Void
        init(_ d: @escaping (URL?) -> Void) { done = d }
        func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls.first) }
        func documentPickerWasCancelled(_ c: UIDocumentPickerViewController) { done(nil) }
    }
    func makeCoordinator() -> Judge { Judge(done) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let c = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        c.delegate = context.coordinator
        c.shouldShowFileExtensions = true
        return c
    }
    func updateUIViewController(_ c: UIDocumentPickerViewController, context: Context) {}
}

private struct Movie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { f in
            let to = Inbox.folder.appending(path: f.file.lastPathComponent)
            try? FileManager.default.createDirectory(at: Inbox.folder, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: to)
            try FileManager.default.copyItem(at: f.file, to: to)
            return Movie(url: to)
        }
    }
}

/// Files handed over by iOS stay here while they play.
enum Inbox {
    static let folder = FileManager.default.temporaryDirectory.appending(path: "opened")
    static func empty(except keep: URL? = nil) {
        let tmp = FileManager.default.temporaryDirectory
        for f in [folder, tmp.appending(path: "\(Bundle.main.bundleIdentifier ?? "")-Inbox")] {
            for u in (try? FileManager.default.contentsOfDirectory(at: f, includingPropertiesForKeys: nil)) ?? [] where u.lastPathComponent != keep?.lastPathComponent { try? FileManager.default.removeItem(at: u) }
        }
    }
    /// Takes the file before iOS removes its copy again.
    static func take(_ u: URL) throws -> URL {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let to = folder.appending(path: u.lastPathComponent)
        if to.standardizedFileURL == u.standardizedFileURL { return to }
        try? FileManager.default.removeItem(at: to)
        do { try FileManager.default.moveItem(at: u, to: to) } catch { try FileManager.default.copyItem(at: u, to: to) }
        return to
    }
}

/// Where should the video come from?
struct OpenView: View {
    @ObservedObject var home: Home
    @Environment(\.dismiss) private var dismiss
    @State private var files = false
    @State private var photo: PhotosPickerItem?
    @State private var busy = false
    @State private var problem: String?
    @State private var mine: [URL] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { files = true } label: { Label("Files", systemImage: "folder") }
                    PhotosPicker(selection: $photo, matching: .videos) { Label("Photos", systemImage: "photo.on.rectangle") }
                    if busy { HStack { ProgressView(); Text("Fetching the video…") } }
                    if let problem { Text(problem).foregroundStyle(.orange) }
                }
                Section {
                    ForEach(mine, id: \.self) { u in Button(u.lastPathComponent) { open(u) }.foregroundStyle(.white) }
                        .onDelete { i in i.forEach { try? FileManager.default.removeItem(at: mine[$0]) }; look() }
                    if mine.isEmpty { Text("Nothing here yet.").foregroundStyle(.secondary) }
                } header: { Text("In Yume's folder") } footer: { Text("Put videos into Files → On My iPhone → Yume, and they appear here.") }
            }
            .navigationTitle("Open video").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .onAppear(perform: look)
            .sheet(isPresented: $files) {
                FilePicker { u in
                    files = false
                    guard let u else { return }
                    do { open(try Inbox.take(u)) } catch { problem = "The file could not be read: \(error.localizedDescription)"; Log.write("pick: \(error)") }
                }.ignoresSafeArea()
            }
            .onChange(of: photo) { _, p in
                guard let p else { return }
                busy = true; problem = nil
                Task {
                    defer { busy = false; photo = nil }
                    do { if let m = try await p.loadTransferable(type: Movie.self) { open(m.url) } else { problem = "Photos did not hand over this video." } } catch { problem = "The video could not be fetched: \(error.localizedDescription)" }
                }
            }
        }
    }

    private func look() {
        let kinds: Set = ["mkv", "mp4", "m4v", "mov", "avi", "ts", "m2ts", "mts", "webm", "flv", "wmv", "mpg", "mpeg", "vob", "ogm", "rmvb", "3gp", "mp3", "m4a", "aac", "flac", "wav", "ogg", "opus", "m3u", "m3u8"]
        mine = ((try? FileManager.default.contentsOfDirectory(at: .documentsDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { kinds.contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func open(_ u: URL) {
        dismiss()
        // Let this window close first, otherwise the player opens behind it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { home.open(file: u) }
    }
}
