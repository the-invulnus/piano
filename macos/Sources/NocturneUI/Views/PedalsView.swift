import AppKit
import Combine
import NocturneCore

enum PedalKind {
    case soft
    case sostenuto
    case sustain
}

final class PedalsView: NSView {
    // Standard grand piano pedal order: Soft (Left) · Sostenuto (Center) · Sustain (Right)
    private let softCard = PedalCardView(kind: .soft, title: "柔音")
    private let sostenutoCard = PedalCardView(kind: .sostenuto, title: "选择延音")
    private let sustainCard = PedalCardView(kind: .sustain, title: "延音")
    private var cancellables = Set<AnyCancellable>()

    override var isFlipped: Bool { true }

    init(store: PianoStore) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        softCard.onPointerDown = { store.softPointerDown() }
        softCard.onPointerUp = { inside in store.softPointerUp(inside: inside) }
        softCard.onAccessibility = { store.toggleSoftLatch() }

        sostenutoCard.onPointerDown = { store.sostenutoPointerDown() }
        sostenutoCard.onPointerUp = { inside in store.sostenutoPointerUp(inside: inside) }
        sostenutoCard.onAccessibility = { store.toggleSostenutoLatch() }

        sustainCard.onPointerDown = { store.sustainPointerDown() }
        sustainCard.onPointerUp = { inside in store.sustainPointerUp(inside: inside) }
        sustainCard.onAccessibility = { store.toggleSustainLatch() }

        let stack = makeHStack(
            [softCard, sostenutoCard, sustainCard],
            spacing: 8,
            alignment: .centerY,
            distribution: .fillEqually
        )
        addSubview(stack)
        stack.pinEdges(to: self)

        // Targeted Combine subscriptions (no broadcast storm on unrelated store mutations)
        Publishers.CombineLatest(
            store.$softOn.removeDuplicates(),
            store.$softLatched.removeDuplicates()
        )
        .sink { [weak self] active, latched in
            self?.softCard.refresh(
                active: active,
                latched: latched,
                caption: latched ? "已锁定 · 轻点解除 · Shift" : "轻点锁定 · 按住柔化 · Shift"
            )
        }
        .store(in: &cancellables)

        Publishers.CombineLatest(
            store.$sostenutoOn.removeDuplicates(),
            store.$sostenutoLatched.removeDuplicates()
        )
        .sink { [weak self] active, latched in
            self?.sostenutoCard.refresh(
                active: active,
                latched: latched,
                caption: latched ? "已锁定 · 轻点解除 · Tab" : "轻点锁定 · 按住保持 · Tab"
            )
        }
        .store(in: &cancellables)

        Publishers.CombineLatest(
            store.$sustainOn.removeDuplicates(),
            store.$sustainLatched.removeDuplicates()
        )
        .sink { [weak self] active, latched in
            self?.sustainCard.refresh(
                active: active,
                latched: latched,
                caption: latched ? "已锁定 · 轻点解除 · 空格" : "轻点锁定 · 按住延音 · 空格"
            )
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.softCard.resetPressState()
                self.sostenutoCard.resetPressState()
                self.sustainCard.resetPressState()
            }
            .store(in: &cancellables)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

final class PedalCardView: NSView {
    let kind: PedalKind
    private let title: String
    private var caption = ""
    private var isActive = false
    private var isLatched = false
    private var isPressed = false
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    var onPointerDown: (() -> Void)?
    var onPointerUp: ((Bool) -> Void)?
    var onAccessibility: (() -> Void)?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(kind: PedalKind, title: String) {
        self.kind = kind
        self.title = title
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        setAccessibilityValue("已关闭")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        needsDisplay = true
        onPointerDown?()
    }

    override func mouseUp(with event: NSEvent) {
        guard isPressed else { return }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        onPointerUp?(inside)
    }

    func resetPressState() {
        guard isPressed || isHovered else { return }
        isPressed = false
        isHovered = false
        needsDisplay = true
    }

    func refresh(active: Bool, latched: Bool, caption: String) {
        if isActive != active || isLatched != latched || self.caption != caption {
            isActive = active
            isLatched = latched
            self.caption = caption
            setAccessibilityValue(latched ? "已锁定" : (active ? "已开启" : "已关闭"))
            needsDisplay = true
        }
    }

    override func accessibilityPerformPress() -> Bool {
        if let onAccessibility {
            onAccessibility()
        } else {
            onPointerDown?()
            onPointerUp?(true)
        }
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let panelRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let top = isActive ? NSColor(hex: 0x211B14) : NSColor(hex: 0x11141A).withAlphaComponent(0.9)
        let bottom = isActive ? NSColor(hex: 0x1A1612) : NSColor(hex: 0x11141A).withAlphaComponent(0.9)
        let border: NSColor
        let borderWidth: CGFloat
        if isActive {
            border = Palette.gold.withAlphaComponent(0.72)
            borderWidth = 1.3
        } else if isHovered || isPressed {
            border = Palette.line.withAlphaComponent(0.95)
            borderWidth = 1
        } else {
            border = Palette.line.withAlphaComponent(0.72)
            borderWidth = 1
        }
        drawRoundedGradient(
            panelRect,
            radius: 12,
            colors: [top, bottom],
            border: border,
            borderWidth: borderWidth
        )

        drawGlyph()

        let titleFont = Typography.serif(15, .medium)
        let titleColor = isActive ? Palette.goldBright : Palette.text
        let titleAttr = makeAttributedString(
            title,
            font: titleFont,
            color: titleColor,
            lineBreak: .byClipping
        )
        let titleSize = titleAttr.size()
        titleAttr.draw(at: CGPoint(x: 66, y: bounds.midY - 17))

        let captionColor = isActive
            ? Palette.gold.withAlphaComponent(0.92)
            : Palette.secondary
        drawTextInRect(
            caption,
            rect: CGRect(
                x: 66,
                y: bounds.midY - 17 + titleSize.height + 1,
                width: max(0, bounds.width - 66 - 24),
                height: 15
            ),
            font: Typography.sans(10.5, .medium),
            color: captionColor,
            lineBreak: .byTruncatingTail
        )

        let dotRect = CGRect(x: bounds.width - 16, y: bounds.midY - 3, width: 6, height: 6)
        if isActive {
            drawGlowDot(in: dotRect, color: Palette.goldBright, glow: 0.75)
        } else {
            fillPath(CGPath(ellipseIn: dotRect, transform: nil), color: Palette.line)
        }
    }

    private func drawGlyph() {
        let box = CGRect(x: 9, y: (bounds.height - 44) / 2, width: 46, height: 44)
        drawRoundedFill(
            box,
            radius: 8,
            color: isActive
                ? Palette.gold.withAlphaComponent(0.13)
                : NSColor.white.withAlphaComponent(0.035)
        )
        let origin = CGPoint(x: box.minX + 4, y: box.minY + 3)
        let centerX = origin.x + 19
        let colors: [NSColor] = isActive
            ? [NSColor(hex: 0xFFE1A8), NSColor(hex: 0xC99754), NSColor(hex: 0x7F5727)]
            : [NSColor(hex: 0x756E64), NSColor(hex: 0x4C4742), NSColor(hex: 0x2E2B29)]

        let hinge = CGRect(x: centerX - 6, y: origin.y + 2, width: 12, height: 7)
        drawRoundedFill(
            hinge,
            radius: 3.5,
            color: isActive ? NSColor(hex: 0xE5B76E) : NSColor(hex: 0x5C5752)
        )

        let padRect: CGRect
        switch kind {
        case .sustain:
            padRect = CGRect(x: centerX - 10, y: origin.y + 9, width: 20, height: 26)
        case .sostenuto:
            padRect = CGRect(x: centerX - 8, y: origin.y + 9, width: 17, height: 25)
        case .soft:
            padRect = CGRect(x: centerX - 7, y: origin.y + 10, width: 14, height: 24)
        }

        drawRoundedFill(padRect.offsetBy(dx: 1, dy: 1), radius: 6, color: NSColor.black.withAlphaComponent(0.45))
        drawRoundedGradient(padRect, radius: 6, colors: colors)
        drawRoundedFill(
            CGRect(
                x: padRect.minX + padRect.width * 0.22,
                y: padRect.minY + 3,
                width: padRect.width * 0.56,
                height: 1.2
            ),
            radius: 0.6,
            color: NSColor.white.withAlphaComponent(isActive ? 0.42 : 0.2)
        )
        if kind == .soft {
            drawRoundedFill(
                CGRect(x: centerX - 1, y: padRect.minY + 9, width: 2, height: 10),
                radius: 1,
                color: NSColor.black.withAlphaComponent(0.28)
            )
        }
    }
}
