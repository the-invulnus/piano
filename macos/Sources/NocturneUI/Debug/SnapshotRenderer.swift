import AppKit
import Foundation
import NocturneCore

#if DEBUG
@MainActor
public enum NocturneSnapshots {
    public enum SnapshotError: Error, CustomStringConvertible {
        case bitmapFailed
        case pngFailed

        public var description: String {
            switch self {
            case .bitmapFailed: "Unable to create bitmap image representation"
            case .pngFailed: "Unable to encode PNG data"
            }
        }
    }

    public static func renderAll(to directory: URL) throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.appearance = NSAppearance(named: .darkAqua)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let defaults = UserDefaults(suiteName: "nocturne.snapshots") ?? .standard
        defaults.removePersistentDomain(forName: "nocturne.snapshots")
        let store = PianoStore(defaults: defaults)
        store.previewReadyEngine()

        let defaultSize = CGSize(width: 1260, height: 780)
        let minSize = CGSize(width: 1040, height: 650)

        store.previewPlaying(song: nil)
        store.previewActiveNotes([60, 64, 67], sustained: [48, 55], velocity: 0.78)
        try renderRoot(store: store, size: defaultSize, name: "01-play.png", in: directory)
        try renderRoot(store: store, size: minSize, name: "01-play-min.png", in: directory)

        if let anheqiao = store.songs.first(where: { $0.id == "anheqiao" }) {
            store.previewPlaying(song: anheqiao, progress: 0.37)
            store.previewActiveNotes([60], songNotes: [52, 55, 64, 67], sustained: [45], velocity: 0.78)
            try renderRoot(store: store, size: defaultSize, name: "02-play-song.png", in: directory)
            store.previewPlaying(song: nil)
        }

        store.previewActiveNotes([48, 51, 55, 58, 60, 63, 67, 70, 72], velocity: 0.85)
        store.setKeyboardWindow(KeyboardWindow(startWhite: 8, visibleWhiteKeys: 15))
        try renderRoot(store: store, size: defaultSize, name: "03-play-zoomed.png", in: directory)
        store.resetKeyboardWindow()
        store.previewActiveNotes([])

        store.setMetronomeRunning(true)
        store.navigate(to: .metronome)
        try renderRoot(store: store, size: defaultSize, name: "04-metronome.png", in: directory)
        try renderRoot(store: store, size: minSize, name: "04-metronome-min.png", in: directory)
        store.setMetronomeRunning(false)

        store.navigate(to: .songs)
        try renderRoot(store: store, size: defaultSize, name: "05-songs.png", in: directory)
        try renderRoot(store: store, size: CGSize(width: 1260, height: 980), name: "05-songs-tall.png", in: directory)

        store.navigate(to: .settings)
        try renderRoot(store: store, size: defaultSize, name: "06-settings.png", in: directory)
        try renderRoot(store: store, size: CGSize(width: 1260, height: 1220), name: "06-settings-tall.png", in: directory)

        let sound = SoundQuickPanelViewController(store: store)
        sound.view.frame = NSRect(origin: .zero, size: sound.preferredContentSize)
        try renderView(
            sound.view,
            size: sound.preferredContentSize,
            name: "07-popover-sound.png",
            in: directory
        )

        let keys = KeyboardQuickReferenceViewController(showHeader: true)
        keys.view.frame = NSRect(origin: .zero, size: keys.preferredContentSize)
        try renderView(
            keys.view,
            size: keys.preferredContentSize,
            name: "08-popover-keys.png",
            in: directory
        )
    }

    private static func renderRoot(
        store: PianoStore,
        size: CGSize,
        name: String,
        in directory: URL
    ) throws {
        let controller = RootViewController(store: store)
        let root = controller.view
        let width = root.widthAnchor.constraint(equalToConstant: size.width)
        let height = root.heightAnchor.constraint(equalToConstant: size.height)
        NSLayoutConstraint.activate([width, height])
        defer { NSLayoutConstraint.deactivate([width, height]) }
        try renderView(root, size: size, name: name, in: directory)
    }

    private static func renderView(
        _ view: NSView,
        size: CGSize,
        name: String,
        in directory: URL
    ) throws {
        view.frame = NSRect(origin: .zero, size: size)
        for _ in 0..<6 {
            view.updateConstraintsForSubtreeIfNeeded()
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
        }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw SnapshotError.bitmapFailed
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw SnapshotError.pngFailed
        }
        try data.write(to: directory.appendingPathComponent(name))
    }
}
#endif
