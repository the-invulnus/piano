import AppKit
import NocturneCore

class PanelView: NSView {
    var cornerRadius: CGFloat = 12
    var fillTop: NSColor = Palette.surface.withAlphaComponent(0.82)
    var fillBottom: NSColor = Palette.surface.withAlphaComponent(0.82)
    var borderColor: NSColor? = Palette.line.withAlphaComponent(0.72)
    var borderWidth: CGFloat = 1

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        drawRoundedGradient(
            bounds,
            radius: cornerRadius,
            colors: [fillTop, fillBottom],
            border: borderColor,
            borderWidth: borderWidth
        )
    }

    func applyStyle(
        radius: CGFloat? = nil,
        fillTop: NSColor? = nil,
        fillBottom: NSColor? = nil,
        border: NSColor? = nil,
        borderWidth: CGFloat? = nil
    ) {
        if let radius { cornerRadius = radius }
        if let fillTop { self.fillTop = fillTop }
        if let fillBottom { self.fillBottom = fillBottom }
        if let border { self.borderColor = border }
        if let borderWidth { self.borderWidth = borderWidth }
        needsDisplay = true
    }
}

extension Song {
    var accentColor: NSColor {
        switch accent {
        case "sage": Palette.sageDeep
        case "rose": Palette.rose
        case "blue": Palette.blue
        default: Palette.gold
        }
    }
}

extension SoundProfile {
    var dotColor: NSColor {
        switch self {
        case .studio: Palette.gold
        case .hall: Palette.goldMuted
        case .chamber: Palette.sage
        }
    }
}

extension EnginePhase {
    var statusColor: NSColor {
        switch self {
        case .loading: Palette.gold
        case .ready: Palette.green
        case .error: Palette.danger
        }
    }
}

