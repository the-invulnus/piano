import AppKit
import Combine
import NocturneCore

final class KeyboardNavigatorView: NSView {
    private enum DragMode {
        case none
        case pan
        case resizeLeft
        case resizeRight
    }

    private enum HoverZone: Equatable {
        case none
        case body
        case leftEdge
        case rightEdge
    }

    private let store: PianoStore
    private var cancellables = Set<AnyCancellable>()
    private var resignObserver: NSObjectProtocol?
    private var trackingArea: NSTrackingArea?

    private var dragMode: DragMode = .none
    private var hoverZone: HoverZone = .none
    private var grabOffset: CGFloat = 0
    private var resizeAnchorEndWhite: CGFloat = 0
    private var resizeAnchorStartWhite: CGFloat = 0
    private var activeCursorPushed = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private let leftColumnWidth: CGFloat = 172
    private let navLeftInset: CGFloat = 190
    private let navRightInset: CGFloat = 10
    private let navVerticalInset: CGFloat = 5
    private let trackInnerHorizontalInset: CGFloat = 4
    private let trackInnerVerticalInset: CGFloat = 4
    private let edgeHandleHitRadius: CGFloat = 7

    private var navRect: CGRect {
        CGRect(
            x: navLeftInset,
            y: navVerticalInset,
            width: max(0, bounds.width - navLeftInset - navRightInset),
            height: max(0, bounds.height - navVerticalInset * 2)
        )
    }

    private var keyTrackRect: CGRect {
        navRect.insetBy(dx: trackInnerHorizontalInset, dy: trackInnerVerticalInset)
    }

    private var selectionRect: CGRect {
        let track = keyTrackRect
        guard track.width > 1 else { return .zero }
        let startFraction = CGFloat(store.keyboardStartWhite) / CGFloat(keyboardWhiteKeyCount)
        let endFraction = CGFloat(store.keyboardStartWhite + store.keyboardVisibleWhiteKeys) / CGFloat(keyboardWhiteKeyCount)
        let left = track.minX + min(max(startFraction, 0), 1) * track.width
        let right = track.minX + min(max(endFraction, 0), 1) * track.width
        return CGRect(x: left, y: track.minY, width: max(8, right - left), height: track.height)
    }

    init(store: PianoStore) {
        self.store = store
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        store.$keyboardStartWhite
            .removeDuplicates()
            .merge(with: store.$keyboardVisibleWhiteKeys.removeDuplicates())
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.updateAccessibility()
                self.needsDisplay = true
                self.window?.invalidateCursorRects(for: self)
            }
            .store(in: &cancellables)

        Publishers.CombineLatest3(
            store.$userActiveNotes.removeDuplicates(),
            store.$songActiveNotes.removeDuplicates(),
            store.$sustainedNotes.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            guard let self, self.window != nil || self.superview != nil else { return }
            self.needsDisplay = true
        }
        .store(in: &cancellables)

        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.endActiveDrag(snap: false)
            }
        }

        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("音域导航")
        setAccessibilityHelp("左右拖动移动音域，拖动金色选框左右边缘或双指捏合缩放琴键数量")
        updateAccessibility()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            endActiveDrag(snap: false)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func layout() {
        super.layout()
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        let rect = navRect
        guard rect.width > 8 else { return }
        let sel = selectionRect
        let leftHandle = CGRect(
            x: max(rect.minX, sel.minX - edgeHandleHitRadius),
            y: rect.minY,
            width: edgeHandleHitRadius * 2,
            height: rect.height
        )
        let rightHandle = CGRect(
            x: min(rect.maxX - edgeHandleHitRadius * 2, sel.maxX - edgeHandleHitRadius),
            y: rect.minY,
            width: edgeHandleHitRadius * 2,
            height: rect.height
        )
        addCursorRect(rect, cursor: dragMode == .pan ? .closedHand : .openHand)
        addCursorRect(leftHandle, cursor: .resizeLeftRight)
        addCursorRect(rightHandle, cursor: .resizeLeftRight)
    }

    private func detectHoverZone(at point: CGPoint) -> HoverZone {
        guard navRect.contains(point) else { return .none }
        let sel = selectionRect
        let distLeft = abs(point.x - sel.minX)
        let distRight = abs(point.x - sel.maxX)
        if distLeft <= edgeHandleHitRadius, distLeft <= distRight {
            return .leftEdge
        }
        if distRight <= edgeHandleHitRadius {
            return .rightEdge
        }
        return .body
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let next = detectHoverZone(at: point)
        if next != hoverZone {
            hoverZone = next
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoverZone != .none {
            hoverZone = .none
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let track = keyTrackRect
        guard navRect.contains(point), track.width > 1 else { return }
        window?.makeFirstResponder(self)

        let zone = detectHoverZone(at: point)
        let start = CGFloat(store.keyboardStartWhite)
        let visible = CGFloat(store.keyboardVisibleWhiteKeys)

        switch zone {
        case .leftEdge:
            dragMode = .resizeLeft
            resizeAnchorEndWhite = start + visible
            pushDragCursor(.resizeLeftRight)
        case .rightEdge:
            dragMode = .resizeRight
            resizeAnchorStartWhite = start
            pushDragCursor(.resizeLeftRight)
        case .body, .none:
            let clampedFraction = min(max((point.x - track.minX) / track.width, 0), 1)
            let whitePos = clampedFraction * CGFloat(keyboardWhiteKeyCount)
            if whitePos >= start, whitePos <= start + visible {
                grabOffset = whitePos - start
            } else {
                grabOffset = visible / 2
                store.setKeyboardWindow(
                    KeyboardWindow(
                        startWhite: Float(whitePos - grabOffset),
                        visibleWhiteKeys: Float(visible)
                    )
                )
            }
            dragMode = .pan
            pushDragCursor(.closedHand)
        }
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragMode != .none else { return }
        let track = keyTrackRect
        guard track.width > 1 else { return }
        let point = convert(event.locationInWindow, from: nil)
        let rawFraction = (point.x - track.minX) / track.width

        switch dragMode {
        case .pan:
            let whitePos = min(max(rawFraction, -0.2), 1.2) * CGFloat(keyboardWhiteKeyCount)
            let nextStart = whitePos - grabOffset
            store.setKeyboardWindow(
                KeyboardWindow(
                    startWhite: Float(nextStart),
                    visibleWhiteKeys: store.keyboardVisibleWhiteKeys
                )
            )
        case .resizeLeft:
            let whitePos = min(max(rawFraction, 0), 1) * CGFloat(keyboardWhiteKeyCount)
            let desiredVisible = min(
                max(resizeAnchorEndWhite - whitePos, CGFloat(minVisibleWhiteKeys)),
                CGFloat(maxVisibleWhiteKeys)
            )
            let nextStart = max(0, resizeAnchorEndWhite - desiredVisible)
            let clampedVisible = min(max(resizeAnchorEndWhite - nextStart, CGFloat(minVisibleWhiteKeys)), CGFloat(maxVisibleWhiteKeys))
            store.setKeyboardWindow(
                KeyboardWindow(
                    startWhite: Float(nextStart),
                    visibleWhiteKeys: Float(clampedVisible)
                )
            )
        case .resizeRight:
            let whitePos = min(max(rawFraction, 0), 1) * CGFloat(keyboardWhiteKeyCount)
            let maxPossible = CGFloat(keyboardWhiteKeyCount) - resizeAnchorStartWhite
            let desiredVisible = min(
                max(whitePos - resizeAnchorStartWhite, CGFloat(minVisibleWhiteKeys)),
                min(CGFloat(maxVisibleWhiteKeys), maxPossible)
            )
            store.setKeyboardWindow(
                KeyboardWindow(
                    startWhite: Float(resizeAnchorStartWhite),
                    visibleWhiteKeys: Float(desiredVisible)
                )
            )
        case .none:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        endActiveDrag(snap: true)
    }

    private func pushDragCursor(_ cursor: NSCursor) {
        if activeCursorPushed {
            NSCursor.pop()
            activeCursorPushed = false
        }
        cursor.push()
        activeCursorPushed = true
    }

    private func endActiveDrag(snap: Bool) {
        guard dragMode != .none || activeCursorPushed else { return }
        let wasDragging = dragMode != .none
        dragMode = .none
        if activeCursorPushed {
            NSCursor.pop()
            activeCursorPushed = false
        }
        if snap, wasDragging {
            store.snapKeyboardWindow()
        }
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    override func scrollWheel(with event: NSEvent) {
        let track = keyTrackRect
        guard track.width > 1 else { return }
        let point = convert(event.locationInWindow, from: nil)
        let anchor = min(max((point.x - track.minX) / track.width, 0), 1)

        if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option) {
            let sensitivity = event.hasPreciseScrollingDeltas ? 0.012 : 0.08
            let factor = Float(exp(Double(event.scrollingDeltaY * CGFloat(sensitivity))))
            if abs(factor - 1) > 0.0001 {
                store.transformKeyboardWindow(
                    zoom: factor,
                    panWhiteKeys: 0,
                    anchorFraction: Float(anchor)
                )
            }
            let isDiscreteWheel = event.phase.isEmpty && event.momentumPhase.isEmpty
            if isDiscreteWheel || event.phase == .ended || event.phase == .cancelled || event.momentumPhase == .ended {
                store.snapKeyboardWindow()
            }
        } else {
            let delta = abs(event.scrollingDeltaX) > 0.01
                ? event.scrollingDeltaX
                : event.scrollingDeltaY
            guard abs(delta) > 0.01 else { return }
            let deltaWhite = Float(delta / track.width * CGFloat(keyboardWhiteKeyCount))
            store.transformKeyboardWindow(
                zoom: 1,
                panWhiteKeys: deltaWhite,
                anchorFraction: 0.5
            )
            let isDiscreteWheel = event.phase.isEmpty && event.momentumPhase.isEmpty
            if isDiscreteWheel || event.phase == .ended || event.phase == .cancelled || event.momentumPhase == .ended {
                store.snapKeyboardWindow()
            }
        }
    }

    override func magnify(with event: NSEvent) {
        let track = keyTrackRect
        guard track.width > 1 else { return }
        let point = convert(event.locationInWindow, from: nil)
        let anchor = min(max((point.x - track.minX) / track.width, 0), 1)
        let factor = max(0.05, 1 + Float(event.magnification))
        store.transformKeyboardWindow(
            zoom: factor,
            panWhiteKeys: 0,
            anchorFraction: Float(anchor)
        )
    }

    override func endGesture(with event: NSEvent) {
        store.snapKeyboardWindow()
    }

    override func accessibilityPerformIncrement() -> Bool {
        store.shiftKeyboardRange(by: 7)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        store.shiftKeyboardRange(by: -7)
        return true
    }

    private func updateAccessibility() {
        let label = keyboardRangeLabel(
            startWhite: store.keyboardStartWhite,
            visibleWhiteKeys: store.keyboardVisibleWhiteKeys
        )
        let whiteCount = Int(store.keyboardVisibleWhiteKeys.rounded())
        setAccessibilityValue("\(label)，\(whiteCount) 个白键")
    }

    override func draw(_ dirtyRect: NSRect) {
        // Outer bar: refined 10pt corner radius
        drawRoundedGradient(
            bounds.insetBy(dx: 0.5, dy: 0.5),
            radius: 10,
            colors: [
                NSColor.white.withAlphaComponent(0.036),
                NSColor.white.withAlphaComponent(0.026),
            ],
            border: Palette.line.withAlphaComponent(0.76),
            borderWidth: 1
        )

        let rangeLabel = keyboardRangeLabel(
            startWhite: store.keyboardStartWhite,
            visibleWhiteKeys: store.keyboardVisibleWhiteKeys
        )
        let range = store.keyboardRange
        let semitoneCount = range.upperBound - range.lowerBound + 1
        let whiteCount = Int(store.keyboardVisibleWhiteKeys.rounded())

        drawTextInRect(
            "\(rangeLabel) · \(semitoneCount) 键",
            rect: CGRect(x: 12, y: 7, width: leftColumnWidth, height: 16),
            font: Typography.sans(11.5, .semibold),
            color: Palette.goldBright,
            tracking: 0.2
        )
        drawTextInRect(
            "\(whiteCount) 白键 · 拖动/拉边缩放",
            rect: CGRect(x: 12, y: 24, width: leftColumnWidth, height: 14),
            font: Typography.sans(10, .medium),
            color: Palette.tertiary
        )

        drawNavigator()
    }

    private func drawNavigator() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let rect = navRect
        let track = keyTrackRect
        guard rect.width > 12, rect.height > 8, track.width > 8, track.height > 4 else { return }

        // Inner minimap track: concentric 6pt radius (10 - 4)
        drawRoundedGradient(
            rect,
            radius: 6,
            colors: [NSColor(hex: 0x0B0D11), NSColor(hex: 0x0F1116)],
            border: NSColor.white.withAlphaComponent(0.08),
            borderWidth: 1
        )

        let xPerWhite = track.width / CGFloat(keyboardWhiteKeyCount)
        let gap = max(0.5, min(1.0, xPerWhite * 0.12))

        // 1. Draw dimmed full 88-key minimap inside track (inset 4pt from track corners so A0/C8 are untouched)
        for index in 0..<keyboardWhiteKeyCount {
            let x = track.minX + CGFloat(index) * xPerWhite + gap * 0.5
            let keyRect = CGRect(
                x: x,
                y: track.minY,
                width: max(0.5, xPerWhite - gap),
                height: track.height
            )
            drawBottomRoundedFill(keyRect, bottomRadius: 1.0, color: NSColor(hex: 0x262B35))
        }
        drawOverviewBlackKeys(
            track: track,
            xPerWhite: xPerWhite,
            bright: false
        )

        // 2. Draw subtle C1..C7 octave ticks
        for octave in 1...7 {
            let cMidi = (octave + 1) * 12
            if let whiteIdx = keyboardWhiteMidis.firstIndex(of: cMidi) {
                let tickX = track.minX + CGFloat(whiteIdx) * xPerWhite
                context.saveGState()
                context.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
                context.setLineWidth(0.75)
                context.move(to: CGPoint(x: tickX, y: track.minY))
                context.addLine(to: CGPoint(x: tickX, y: track.maxY))
                context.strokePath()
                context.restoreGState()
            }
        }

        // 3. Illuminated viewport selection box — ONE unified crisp path (radius 2.5) for clip AND stroke!
        let windowRect = selectionRect
        let selectionRadius: CGFloat = 2.5
        let unifiedClipPath = CGPath(
            roundedRect: windowRect,
            cornerWidth: selectionRadius,
            cornerHeight: selectionRadius,
            transform: nil
        )

        context.saveGState()
        context.addPath(unifiedClipPath)
        context.clip()

        // Slight dark trough inside selection so gaps read crisply
        context.setFillColor(NSColor(hex: 0x16120D).cgColor)
        context.fill(windowRect)

        for index in 0..<keyboardWhiteKeyCount {
            let x = track.minX + CGFloat(index) * xPerWhite + gap * 0.5
            let keyRect = CGRect(
                x: x,
                y: track.minY,
                width: max(0.5, xPerWhite - gap),
                height: track.height
            )
            guard keyRect.maxX >= windowRect.minX - 1, keyRect.minX <= windowRect.maxX + 1 else { continue }
            drawBottomRoundedGradient(
                keyRect,
                bottomRadius: 1.0,
                colors: [
                    NSColor(hex: 0xFFFCF2),
                    NSColor(hex: 0xEDE0C9),
                    NSColor(hex: 0xD5C3A5),
                ]
            )
        }
        drawOverviewBlackKeys(
            track: track,
            xPerWhite: xPerWhite,
            bright: true
        )
        context.restoreGState()

        // Subtle C1..C7 micro-labels at bottom of track (avoiding left/right grip bars)
        for octave in 1...7 {
            let cMidi = (octave + 1) * 12
            if let whiteIdx = keyboardWhiteMidis.firstIndex(of: cMidi) {
                let keyStartX = track.minX + CGFloat(whiteIdx) * xPerWhite
                let labelX = keyStartX + 3
                let labelEndX = labelX + 11
                let hitsLeftGrip = labelX < windowRect.minX + 6 && labelEndX > windowRect.minX - 2
                let hitsRightGrip = labelEndX > windowRect.maxX - 6 && labelX < windowRect.maxX + 2
                guard !hitsLeftGrip, !hitsRightGrip else { continue }
                let inWindow = labelX >= windowRect.minX + 6 && labelEndX <= windowRect.maxX - 6
                let labelColor = inWindow
                    ? NSColor(hex: 0x3A2A16).withAlphaComponent(0.85)
                    : Palette.tertiary.withAlphaComponent(0.75)
                drawText(
                    "C\(octave)",
                    font: Typography.mono(7.5, .semibold),
                    color: labelColor,
                    at: CGPoint(x: labelX, y: track.maxY - 10)
                )
            }
        }

        // Stroke golden frame with EXACT concentric path inset by half lineWidth (0.75)
        let borderRect = windowRect.insetBy(dx: 0.75, dy: 0.75)
        if borderRect.width > 1, borderRect.height > 1 {
            let strokeRadius = max(0.5, selectionRadius - 0.75)
            let borderPath = CGPath(
                roundedRect: borderRect,
                cornerWidth: strokeRadius,
                cornerHeight: strokeRadius,
                transform: nil
            )
            strokePath(
                borderPath,
                color: Palette.goldBright.withAlphaComponent(0.96),
                lineWidth: 1.5
            )
        }

        // 4. Slim vertical golden edge grip bars (afford edge-drag resizing without obscuring black keys)
        if windowRect.width >= 20 {
            let gripHeight = min(14, track.height - 10)
            let leftActive = dragMode == .resizeLeft || hoverZone == .leftEdge
            let rightActive = dragMode == .resizeRight || hoverZone == .rightEdge
            let leftW: CGFloat = leftActive ? 3.0 : 2.2
            let rightW: CGFloat = rightActive ? 3.0 : 2.2

            let leftGrip = CGRect(
                x: windowRect.minX + 1.5,
                y: windowRect.midY - gripHeight / 2,
                width: leftW,
                height: gripHeight
            )
            let rightGrip = CGRect(
                x: windowRect.maxX - 1.5 - rightW,
                y: windowRect.midY - gripHeight / 2,
                width: rightW,
                height: gripHeight
            )
            drawRoundedFill(
                leftGrip,
                radius: leftW / 2,
                color: leftActive ? NSColor(hex: 0xFFF4D6) : Palette.goldBright.withAlphaComponent(0.88)
            )
            drawRoundedFill(
                rightGrip,
                radius: rightW / 2,
                color: rightActive ? NSColor(hex: 0xFFF4D6) : Palette.goldBright.withAlphaComponent(0.88)
            )
        }

        // 5. Active & off-screen note indicator dots on minimap
        drawActiveNoteDots(track: track, xPerWhite: xPerWhite)
    }

    private func drawActiveNoteDots(track: CGRect, xPerWhite: CGFloat) {
        let userNotes = store.userActiveNotes
        let songNotes = store.songActiveNotes
        let sustained = store.sustainedNotes
        guard !userNotes.isEmpty || !songNotes.isEmpty || !sustained.isEmpty else { return }

        func xForMidi(_ midi: Int) -> CGFloat? {
            if Music.isBlack(midi) {
                guard let key = keyboardBlackKeys.first(where: { $0.midi == midi }) else { return nil }
                return track.minX + CGFloat(key.anchorWhiteIndex) * xPerWhite
            } else {
                guard let idx = keyboardWhiteMidis.firstIndex(of: midi) else { return nil }
                return track.minX + (CGFloat(idx) + 0.5) * xPerWhite
            }
        }

        for midi in sustained {
            guard let x = xForMidi(midi) else { continue }
            let y = Music.isBlack(midi) ? track.minY + track.height * 0.30 : track.minY + track.height * 0.72
            let dot = CGRect(x: x - 2, y: y - 2, width: 4, height: 4)
            fillPath(CGPath(ellipseIn: dot, transform: nil), color: Palette.sustainAmber.withAlphaComponent(0.85))
        }

        for midi in songNotes where !userNotes.contains(midi) {
            guard let x = xForMidi(midi) else { continue }
            let y = Music.isBlack(midi) ? track.minY + track.height * 0.30 : track.minY + track.height * 0.72
            let dot = CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)
            drawGlowDot(in: dot, color: Palette.songBlueBright, glow: 0.75)
        }

        for midi in userNotes {
            guard let x = xForMidi(midi) else { continue }
            let y = Music.isBlack(midi) ? track.minY + track.height * 0.30 : track.minY + track.height * 0.72
            let dot = CGRect(x: x - 2.6, y: y - 2.6, width: 5.2, height: 5.2)
            drawGlowDot(in: dot, color: Palette.goldBright, glow: 0.85)
        }
    }

    private func drawOverviewBlackKeys(
        track: CGRect,
        xPerWhite: CGFloat,
        bright: Bool
    ) {
        for key in keyboardBlackKeys {
            let centerX = track.minX + CGFloat(key.anchorWhiteIndex) * xPerWhite
            let halfWidth = min(max(xPerWhite * 0.28, 1.3), bright ? 4.2 : 3.4)
            let height = track.height * (bright ? 0.56 : 0.53)
            let keyRect = CGRect(
                x: centerX - halfWidth,
                y: track.minY,
                width: halfWidth * 2,
                height: height
            )
            if bright {
                drawBottomRoundedGradient(
                    keyRect,
                    bottomRadius: max(0.8, halfWidth * 0.32),
                    colors: [NSColor(hex: 0x4C392A), NSColor(hex: 0x1A120D)]
                )
            } else {
                drawBottomRoundedFill(
                    keyRect,
                    bottomRadius: max(0.8, halfWidth * 0.32),
                    color: NSColor(hex: 0x07090C)
                )
            }
        }
    }
}
