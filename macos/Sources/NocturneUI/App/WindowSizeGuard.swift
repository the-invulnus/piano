import AppKit

// Window sizing is isolated from Auto Layout via an autoresizing host container
// in AppDelegate so user dragging, zooming, and tiling work freely while
// subview transitions never resize the NSWindow.
@MainActor
final class WindowSizeGuard {
    init(window: NSWindow, minSize: NSSize = NSSize(width: 960, height: 640)) {
        window.minSize = minSize
    }
}
