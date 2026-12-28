import AppKit
import Combine
import NocturneCore

struct PianoKeyboardMetrics {
    let size: CGSize
    let startWhite: Float
    let visibleWhiteKeys: Float
    let cheekWidth: CGFloat = 8
    let feltHeight: CGFloat = 11
    let bottomFrameHeight: CGFloat = 2

    var keybedLeft: CGFloat { cheekWidth }
    var keybedRight: CGFloat { max(cheekWidth, size.width - cheekWidth) }
    var keybedWidth: CGFloat { max(1, size.width - cheekWidth * 2) }
    var keybedRect: CGRect {
        CGRect(x: keybedLeft, y: keyTop, width: keybedWidth, height: keyHeight)
    }

    var whiteWidth: CGFloat {
        keybedWidth / CGFloat(max(visibleWhiteKeys, 1))
    }

    var keyTop: CGFloat { feltHeight }
    var keyHeight: CGFloat { max(1, size.height - feltHeight - bottomFrameHeight) }
    var blackWidth: CGFloat { max(3, whiteWidth * 0.58) }
    var blackHeight: CGFloat { max(4, keyHeight * 0.61) }

    var isSnapped: Bool {
        abs(startWhite - startWhite.rounded()) < 0.01 &&
            abs(visibleWhiteKeys - visibleWhiteKeys.rounded()) < 0.01
    }

    var visibleRange: ClosedRange<Int> {
        keyboardRangeAt(startWhite: startWhite, visibleWhiteKeys: visibleWhiteKeys)
    }

    func whiteLeft(_ index: Int) -> CGFloat {
        keybedLeft + (CGFloat(index) - CGFloat(startWhite)) * whiteWidth
    }

    func blackCenterX(_ key: BlackKey) -> CGFloat {
        keybedLeft + (CGFloat(key.anchorWhiteIndex) - CGFloat(startWhite)) * whiteWidth
    }

    func blackRect(_ key: BlackKey) -> CGRect {
        let center = blackCenterX(key)
        return CGRect(
            x: center - blackWidth * 0.5,
            y: keyTop,
            width: blackWidth,
            height: blackHeight
        )
    }

    /// Suppresses boundary half-clipped black keys that extend outside the snapped range
    /// or have less than 45% visible width inside the keybed opening.
    func isBlackKeyVisible(_ key: BlackKey) -> Bool {
        if isSnapped, !visibleRange.contains(key.midi) {
            return false
        }
        let rect = blackRect(key)
        let overlap = min(rect.maxX, keybedRight) - max(rect.minX, keybedLeft)
        guard overlap > 0 else { return false }
        return (overlap / max(rect.width, 1)) >= 0.45
    }

    func hitTest(_ point: CGPoint) -> Int? {
        guard keybedRect.contains(point) else {
            return nil
        }

        if point.y <= keyTop + blackHeight {
            for key in keyboardBlackKeys where isBlackKeyVisible(key) {
                let rect = blackRect(key)
                if point.x >= rect.minX, point.x <= rect.maxX {
                    return key.midi
                }
            }
        }

        let firstVisible = max(0, Int(floor(CGFloat(startWhite))))
        let lastVisible = min(
            keyboardWhiteKeyCount - 1,
            Int(ceil(CGFloat(startWhite + visibleWhiteKeys))) - 1
        )
        let localX = point.x - keybedLeft
        let rawIndex = Int(floor(CGFloat(startWhite) + localX / whiteWidth))
        let index = min(max(rawIndex, firstVisible), lastVisible)
        guard keyboardWhiteMidis.indices.contains(index) else { return nil }
        return keyboardWhiteMidis[index]
    }

    func velocity(
        at point: CGPoint,
        midi: Int,
        baseVelocity: Double,
        dynamicEnabled: Bool
    ) -> Float {
        if !dynamicEnabled {
            return Float(min(max(baseVelocity, 0.12), 1.0))
        }
        let effectiveHeight = Music.isBlack(midi) ? blackHeight : keyHeight
        let localY = min(max(point.y - keyTop, 0), effectiveHeight)
        let depth = localY / max(effectiveHeight, 1)
        return Float(min(max(baseVelocity * (0.55 + 0.75 * Double(depth)), 0.12), 1.0))
    }
}

final class PianoKeyboardView: NSView {
    private let store: PianoStore
    private var pointerMidi: Int?
    private var hoveredMidi: Int?
    private var trackingArea: NSTrackingArea?
    private var cancellables = Set<AnyCancellable>()
    private var resignObserver: NSObjectProtocol?
    private var axElements: [PianoKeyAccessibilityElement] = []

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(store: PianoStore) {
        self.store = store
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        Publishers.CombineLatest3(
            store.$userActiveNotes.removeDuplicates(),
            store.$songActiveNotes.removeDuplicates(),
            store.$sustainedNotes.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.needsDisplay = true
        }
        .store(in: &cancellables)

        Publishers.CombineLatest4(
            store.$keyboardStartWhite.removeDuplicates(),
            store.$keyboardVisibleWhiteKeys.removeDuplicates(),
            store.$keyLabelMode.removeDuplicates(),
            store.$showKeyboardHints.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            guard let self else { return }
            self.needsDisplay = true
            self.rebuildAccessibilityKeys()
        }
        .store(in: &cancellables)

        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.releasePointer()
            }
        }

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("钢琴键盘")
        setAccessibilityHelp("点击或拖动琴键演奏；开启触键动态力度时越靠近琴键前端力度越强")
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
            releasePointer()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
        rebuildAccessibilityKeys()
    }

    override func layout() {
        super.layout()
        rebuildAccessibilityKeys()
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

    override func resetCursorRects() {
        addCursorRect(metrics().keybedRect, cursor: .pointingHand)
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let next = metrics().hitTest(point)
        if next != hoveredMidi {
            hoveredMidi = next
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredMidi != nil {
            hoveredMidi = nil
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        updatePointer(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        updatePointer(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        releasePointer()
    }

    private func metrics() -> PianoKeyboardMetrics {
        PianoKeyboardMetrics(
            size: bounds.size,
            startWhite: store.keyboardStartWhite,
            visibleWhiteKeys: store.keyboardVisibleWhiteKeys
        )
    }

    private func updatePointer(at point: CGPoint) {
        let layout = metrics()
        let hit = layout.hitTest(point)
        guard hit != pointerMidi else { return }
        if let previous = pointerMidi {
            store.userNoteOff(previous)
        }
        pointerMidi = hit
        if let hit {
            store.userNoteOn(
                hit,
                velocity: layout.velocity(
                    at: point,
                    midi: hit,
                    baseVelocity: store.baseVelocity,
                    dynamicEnabled: store.dynamicVelocityEnabled
                ),
                haptic: true
            )
        }
    }

    private func releasePointer() {
        if let pointerMidi {
            store.userNoteOff(pointerMidi)
        }
        pointerMidi = nil
    }

    override func accessibilityChildren() -> [Any]? {
        if axElements.isEmpty, bounds.width > 1 {
            rebuildAccessibilityKeys()
        }
        return axElements
    }

    private func rebuildAccessibilityKeys() {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let layout = metrics()
        var elements: [PianoKeyAccessibilityElement] = []

        let firstIndex = max(0, Int(floor(CGFloat(layout.startWhite))))
        let lastIndex = min(
            keyboardWhiteKeyCount - 1,
            Int(ceil(CGFloat(layout.startWhite + layout.visibleWhiteKeys))) - 1
        )
        if firstIndex <= lastIndex {
            for idx in firstIndex...lastIndex {
                let midi = keyboardWhiteMidis[idx]
                let frame = CGRect(
                    x: layout.whiteLeft(idx),
                    y: layout.keyTop,
                    width: layout.whiteWidth,
                    height: layout.keyHeight
                ).intersection(layout.keybedRect)
                guard !frame.isNull, frame.width > 1 else { continue }
                elements.append(
                    PianoKeyAccessibilityElement(
                        parent: self,
                        midi: midi,
                        localFrame: frame
                    ) { [weak store] note in
                        guard let store else { return }
                        store.userNoteOn(note, velocity: Float(store.baseVelocity), haptic: false)
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 280_000_000)
                            store.userNoteOff(note)
                        }
                    }
                )
            }
        }
        for key in keyboardBlackKeys where layout.isBlackKeyVisible(key) {
            let frame = layout.blackRect(key).intersection(layout.keybedRect)
            guard !frame.isNull, frame.width > 1 else { continue }
            elements.append(
                PianoKeyAccessibilityElement(
                    parent: self,
                    midi: key.midi,
                    localFrame: frame
                ) { [weak store] note in
                    guard let store else { return }
                    store.userNoteOn(note, velocity: Float(store.baseVelocity), haptic: false)
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 280_000_000)
                        store.userNoteOff(note)
                    }
                }
            )
        }
        axElements = elements
        setAccessibilityChildren(axElements)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, bounds.width > 20, bounds.height > 20 else {
            return
        }
        let layout = metrics()
        let size = layout.size
        let keybed = layout.keybedRect
        let userActive = store.userActiveNotes
        let songActive = store.songActiveNotes
        let sustained = store.sustainedNotes
        let labelMode = store.keyLabelMode
        let showHints = store.showKeyboardHints
        let anchorMidi = store.qwertyAnchorMidi

        // 1. Outer ebony instrument frame (radius: 10pt)
        let outerRadius: CGFloat = 10
        let outerClip = CGPath(roundedRect: bounds, cornerWidth: outerRadius, cornerHeight: outerRadius, transform: nil)
        context.saveGState()
        context.addPath(outerClip)
        context.clip()

        drawRoundedGradient(
            bounds,
            radius: outerRadius,
            colors: [NSColor(hex: 0x1A1514), NSColor(hex: 0x0C0C0E), NSColor(hex: 0x07080A)]
        )

        // Left & right dark ebony cheek blocks
        let leftCheek = CGRect(x: 0, y: 0, width: layout.cheekWidth, height: size.height)
        let rightCheek = CGRect(x: size.width - layout.cheekWidth, y: 0, width: layout.cheekWidth, height: size.height)
        drawRoundedGradient(
            leftCheek,
            radius: 0,
            colors: [NSColor(hex: 0x241E1C), NSColor(hex: 0x110E0E)],
            horizontal: true
        )
        drawRoundedGradient(
            rightCheek,
            radius: 0,
            colors: [NSColor(hex: 0x110E0E), NSColor(hex: 0x241E1C)],
            horizontal: true
        )

        // 2. Crisp rectangular inner keybed opening (radius 0 -> leftmost & rightmost keys NEVER deformed!)
        context.saveGState()
        context.clip(to: keybed)

        context.setFillColor(NSColor(hex: 0x060709).cgColor)
        context.fill(keybed)

        let firstIndex = max(0, Int(floor(CGFloat(layout.startWhite))) - 1)
        let lastIndex = min(
            keyboardWhiteKeyCount - 1,
            Int(ceil(CGFloat(layout.startWhite + layout.visibleWhiteKeys))) + 1
        )
        let gap = max(0.8, min(1.5, layout.whiteWidth * 0.032))
        let whiteBottomRadius = min(3.0, layout.whiteWidth * 0.12)

        if firstIndex <= lastIndex {
            for index in firstIndex...lastIndex {
                let left = layout.whiteLeft(index)
                let rect = CGRect(
                    x: left + gap * 0.5,
                    y: layout.keyTop,
                    width: max(1, layout.whiteWidth - gap),
                    height: max(4, layout.keyHeight)
                )
                guard rect.maxX >= keybed.minX - 2, rect.minX <= keybed.maxX + 2 else { continue }
                let midi = keyboardWhiteMidis[index]
                let isUser = userActive.contains(midi)
                let isSong = !isUser && songActive.contains(midi)
                let isActive = isUser || isSong
                let isSustained = !isActive && sustained.contains(midi)
                let isHovered = !isActive && hoveredMidi == midi

                // Key shadow (top square, bottom micro-rounded)
                let shadowOffset: CGFloat = isActive ? 0.4 : 1.1
                drawBottomRoundedFill(
                    rect.offsetBy(dx: shadowOffset, dy: shadowOffset),
                    bottomRadius: whiteBottomRadius,
                    color: NSColor.black.withAlphaComponent(isActive ? 0.25 : 0.45)
                )

                // Key body gradient (3-state + hover)
                let whiteColors: [NSColor]
                if isUser {
                    whiteColors = [NSColor(hex: 0xFFF0C6), NSColor(hex: 0xE5BE7A), NSColor(hex: 0xBC8C4B)]
                } else if isSong {
                    whiteColors = [NSColor(hex: 0xEAF4FF), NSColor(hex: 0x9AC9F7), NSColor(hex: 0x5D94D1)]
                } else if isSustained {
                    whiteColors = [NSColor(hex: 0xFCF7EC), NSColor(hex: 0xF3E6CE), NSColor(hex: 0xE2CFAF)]
                } else if isHovered {
                    whiteColors = [NSColor(hex: 0xFFFCF5), NSColor(hex: 0xF6EFE1), NSColor(hex: 0xE7DCC9)]
                } else {
                    whiteColors = [NSColor(hex: 0xFCF8F0), NSColor(hex: 0xF1E8D8), NSColor(hex: 0xDED3C0)]
                }
                drawBottomRoundedGradient(rect, bottomRadius: whiteBottomRadius, colors: whiteColors)

                // Clipped interior details: physical key dip shadow, sustained amber glow bar, bottom lip
                let keyClip = makeBottomRoundedPath(rect, bottomRadius: whiteBottomRadius)
                context.saveGState()
                context.addPath(keyClip)
                context.clip()

                if isActive {
                    // Subtle depressed key shadow at top and sides
                    drawRoundedFill(
                        CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 3.5),
                        radius: 0,
                        color: NSColor.black.withAlphaComponent(0.16)
                    )
                }

                // Bottom lip (shrinks when pressed for physical key dip!)
                let lipHeight: CGFloat = isActive ? 2.5 : min(5.5, rect.height * 0.045)
                let lipRect = CGRect(
                    x: rect.minX,
                    y: rect.maxY - lipHeight,
                    width: rect.width,
                    height: lipHeight
                )
                let lipColor: NSColor
                if isUser {
                    lipColor = NSColor(hex: 0x8E5F2E)
                } else if isSong {
                    lipColor = NSColor(hex: 0x3A679E)
                } else if isSustained {
                    lipColor = Palette.sustainAmber.withAlphaComponent(0.92)
                } else {
                    lipColor = NSColor(hex: 0xCFC1AA)
                }
                context.setFillColor(lipColor.cgColor)
                context.fill(lipRect)

                if isSustained {
                    // Warm amber ringing bar right above the lip
                    let glowBar = CGRect(
                        x: rect.minX + 2,
                        y: lipRect.minY - 3.5,
                        width: max(1, rect.width - 4),
                        height: 2.5
                    )
                    drawRoundedFill(glowBar, radius: 1.25, color: Palette.sustainAmber)
                }
                context.restoreGState()

                // Key labels, Middle C landmark, and QWERTY hint caps
                drawWhiteKeyOverlays(
                    midi: midi,
                    rect: rect,
                    whiteWidth: layout.whiteWidth,
                    isUser: isUser,
                    isSong: isSong,
                    labelMode: labelMode,
                    showHints: showHints,
                    anchorMidi: anchorMidi
                )
            }
        }

        // Black keys (clean boundary suppression + top-square, bottom 2.5pt radius)
        let blackWidth = layout.blackWidth
        let blackBottomRadius = min(2.5, blackWidth * 0.16)
        for key in keyboardBlackKeys where layout.isBlackKeyVisible(key) {
            let rect = layout.blackRect(key)
            let isUser = userActive.contains(key.midi)
            let isSong = !isUser && songActive.contains(key.midi)
            let isActive = isUser || isSong
            let isSustained = !isActive && sustained.contains(key.midi)
            let isHovered = !isActive && hoveredMidi == key.midi

            let shadowOffset: CGFloat = isActive ? 0.6 : 1.5
            drawBottomRoundedFill(
                rect.offsetBy(dx: shadowOffset, dy: shadowOffset),
                bottomRadius: blackBottomRadius,
                color: NSColor.black.withAlphaComponent(isActive ? 0.3 : 0.48)
            )

            let blackColors: [NSColor]
            if isUser {
                blackColors = [NSColor(hex: 0xFFE0A3), NSColor(hex: 0xD6A15C), NSColor(hex: 0x9C6A33)]
            } else if isSong {
                blackColors = [NSColor(hex: 0xC2E2FF), NSColor(hex: 0x6BA6E3), NSColor(hex: 0x3B6CA8)]
            } else if isHovered {
                blackColors = [NSColor(hex: 0x453B36), NSColor(hex: 0x201B18), NSColor(hex: 0x101114)]
            } else {
                blackColors = [NSColor(hex: 0x352D29), NSColor(hex: 0x151210), NSColor(hex: 0x08090A)]
            }
            drawBottomRoundedGradient(rect, bottomRadius: blackBottomRadius, colors: blackColors)

            let keyClip = makeBottomRoundedPath(rect, bottomRadius: blackBottomRadius)
            context.saveGState()
            context.addPath(keyClip)
            context.clip()

            // Subtle top specular highlight
            let shine = CGRect(
                x: rect.minX + rect.width * 0.2,
                y: rect.minY + 3,
                width: rect.width * 0.6,
                height: 1.0
            )
            drawRoundedFill(
                shine,
                radius: 0.5,
                color: NSColor.white.withAlphaComponent(isActive ? 0.36 : 0.16)
            )

            // Front bevel / lip (shrinks when pressed for key dip!)
            let lipHeight: CGFloat = isActive ? 2.2 : 4.2
            let lip = CGRect(
                x: rect.minX,
                y: rect.maxY - lipHeight,
                width: rect.width,
                height: lipHeight
            )
            let lipColor: NSColor
            if isUser {
                lipColor = NSColor(hex: 0x7A5022)
            } else if isSong {
                lipColor = NSColor(hex: 0x294E7A)
            } else if isSustained {
                lipColor = Palette.sustainAmber
            } else {
                lipColor = NSColor(hex: 0x020303).withAlphaComponent(0.86)
            }
            context.setFillColor(lipColor.cgColor)
            context.fill(lip)
            context.restoreGState()

            // Black key labels & QWERTY hints
            drawBlackKeyOverlays(
                midi: key.midi,
                rect: rect,
                blackWidth: blackWidth,
                isUser: isUser,
                isSong: isSong,
                labelMode: labelMode,
                showHints: showHints,
                anchorMidi: anchorMidi
            )
        }

        // Cast shadow from burgundy felt strip onto top of all keys
        drawRoundedFill(
            CGRect(x: keybed.minX, y: layout.feltHeight, width: keybed.width, height: 2.5),
            radius: 0,
            color: NSColor.black.withAlphaComponent(0.42)
        )
        context.restoreGState() // end keybed clip

        // 3. Top burgundy felt strip spanning between the cheek blocks
        let feltRect = CGRect(x: layout.cheekWidth, y: 0, width: layout.keybedWidth, height: layout.feltHeight)
        drawRoundedGradient(
            feltRect,
            radius: 0,
            colors: [
                Palette.burgundyDeep,
                Palette.burgundy,
                NSColor(hex: 0x743C45),
            ],
            horizontal: true
        )
        drawRoundedFill(
            CGRect(x: layout.cheekWidth, y: layout.feltHeight - 1.2, width: layout.keybedWidth, height: 1.2),
            radius: 0,
            color: Palette.gold.withAlphaComponent(0.5)
        )

        // Subtle vertical seams where ebony cheeks meet keybed
        context.setFillColor(NSColor.white.withAlphaComponent(0.08).cgColor)
        context.fill(CGRect(x: layout.cheekWidth - 1, y: 0, width: 1, height: size.height))
        context.fill(CGRect(x: layout.keybedRight, y: 0, width: 1, height: size.height))

        context.restoreGState() // end outer clip

        // Crisp 1pt outer frame border
        drawRoundedStroke(
            bounds.insetBy(dx: 0.5, dy: 0.5),
            radius: outerRadius - 0.5,
            color: NSColor.white.withAlphaComponent(0.10),
            lineWidth: 1
        )
    }

    private func drawWhiteKeyOverlays(
        midi: Int,
        rect: CGRect,
        whiteWidth: CGFloat,
        isUser: Bool,
        isSong: Bool,
        labelMode: KeyLabelMode,
        showHints: Bool,
        anchorMidi: Int
    ) {
        let isMiddleC = midi == 60
        let isC = midi % 12 == 0
        let labelColor: NSColor
        if isUser {
            labelColor = NSColor(hex: 0x2B1A09)
        } else if isSong {
            labelColor = NSColor(hex: 0x142A47)
        } else {
            labelColor = NSColor(hex: 0x463E34)
        }

        let compact = whiteWidth < 40
        let labelFontSize: CGFloat = compact ? 10 : 11
        let primaryLabelY = rect.maxY - 16

        if labelMode != .off, whiteWidth >= 24 {
            switch labelMode {
            case .noteNames:
                drawCenteredText(
                    Music.plainNoteName(midi),
                    font: Typography.serif(labelFontSize, isC ? .semibold : .medium),
                    color: labelColor,
                    at: CGPoint(x: rect.midX, y: primaryLabelY)
                )
                if whiteWidth >= 56 {
                    drawCenteredText(
                        Music.solfege(midi),
                        font: Typography.sans(10, .medium),
                        color: labelColor.withAlphaComponent(0.76),
                        at: CGPoint(x: rect.midX, y: primaryLabelY - 16)
                    )
                }
            case .cOnly:
                if isC {
                    drawCenteredText(
                        Music.plainNoteName(midi),
                        font: Typography.serif(labelFontSize, .semibold),
                        color: labelColor,
                        at: CGPoint(x: rect.midX, y: primaryLabelY)
                    )
                }
            case .solfege:
                drawCenteredText(
                    Music.solfege(midi),
                    font: Typography.sans(compact ? 10 : 10.5, isC ? .semibold : .medium),
                    color: labelColor,
                    at: CGPoint(x: rect.midX, y: primaryLabelY)
                )
                if isC, whiteWidth >= 32 {
                    drawCenteredText(
                        Music.plainNoteName(midi),
                        font: Typography.mono(9.5, .semibold),
                        color: labelColor.withAlphaComponent(0.75),
                        at: CGPoint(x: rect.midX, y: primaryLabelY - 15)
                    )
                }
            case .off:
                break
            }

            // Middle C (C4) gold landmark dot sits cleanly between the C4 label and QWERTY cap row
            if isMiddleC {
                let dotY = (whiteWidth >= 56 && labelMode == .noteNames) ? (primaryLabelY - 28) : (primaryLabelY - 13)
                let dotRect = CGRect(x: rect.midX - 2.3, y: dotY, width: 4.6, height: 4.6)
                fillPath(
                    CGPath(ellipseIn: dotRect, transform: nil),
                    color: isSong ? Palette.songBlueDeep : Palette.goldDeep
                )
            }
        }

        // QWERTY key hint badge on a uniform horizontal baseline across all white keys
        if showHints, whiteWidth >= 26, let cap = KeyboardInput.keyCap(forMidi: midi, anchorMidi: anchorMidi) {
            let capBoxSize: CGFloat = whiteWidth >= 38 ? 18 : 15
            let baselineOffset: CGFloat = (whiteWidth >= 56 && labelMode == .noteNames)
                ? 52
                : (labelMode == .off ? 24 : 38)
            let capY = rect.maxY - baselineOffset
            if capY - capBoxSize / 2 > rect.minY + rect.height * 0.62 {
                let capRect = CGRect(
                    x: rect.midX - capBoxSize / 2,
                    y: capY - capBoxSize / 2,
                    width: capBoxSize,
                    height: capBoxSize
                )
                let capBg = isUser
                    ? NSColor(hex: 0x3D260F).withAlphaComponent(0.22)
                    : (isSong
                        ? NSColor(hex: 0x163254).withAlphaComponent(0.20)
                        : NSColor(hex: 0x3F372E).withAlphaComponent(0.11))
                let capBorder = isUser
                    ? NSColor(hex: 0x3D260F).withAlphaComponent(0.38)
                    : NSColor(hex: 0x3F372E).withAlphaComponent(0.24)
                drawRoundedGradient(
                    capRect,
                    radius: 3.5,
                    colors: [capBg, capBg],
                    border: capBorder,
                    borderWidth: 0.75
                )
                drawCenteredText(
                    cap,
                    font: Typography.mono(whiteWidth >= 38 ? 10 : 9, .semibold),
                    color: labelColor.withAlphaComponent(0.9),
                    at: CGPoint(x: capRect.midX, y: capRect.midY)
                )
            }
        }
    }

    private func drawBlackKeyOverlays(
        midi: Int,
        rect: CGRect,
        blackWidth: CGFloat,
        isUser: Bool,
        isSong: Bool,
        labelMode: KeyLabelMode,
        showHints: Bool,
        anchorMidi: Int
    ) {
        let isActive = isUser || isSong
        let primaryColor: NSColor = isActive ? NSColor(hex: 0x1F150A) : NSColor(hex: 0xD8CFC2)
        var cursorY = rect.maxY - 14

        if showHints, blackWidth >= 16, let cap = KeyboardInput.keyCap(forMidi: midi, anchorMidi: anchorMidi) {
            drawCenteredText(
                cap,
                font: Typography.mono(blackWidth >= 24 ? 10 : 9, .bold),
                color: isActive ? NSColor(hex: 0x1F150A) : Palette.goldBright,
                at: CGPoint(x: rect.midX, y: cursorY)
            )
            cursorY -= 15
        }

        if blackWidth >= 24, (labelMode == .noteNames || labelMode == .solfege) {
            let text = labelMode == .solfege ? Music.solfege(midi) : Music.plainNoteName(midi)
            drawCenteredText(
                text,
                font: Typography.sans(blackWidth >= 30 ? 9.5 : 8.5, .medium),
                color: primaryColor.withAlphaComponent(isActive ? 0.9 : 0.78),
                at: CGPoint(x: rect.midX, y: cursorY)
            )
        }
    }
}

private final class PianoKeyAccessibilityElement: NSAccessibilityElement {
    private weak var parentView: NSView?
    private let midi: Int
    private let localFrame: CGRect
    private let onPress: (Int) -> Void

    init(parent: NSView, midi: Int, localFrame: CGRect, onPress: @escaping (Int) -> Void) {
        self.parentView = parent
        self.midi = midi
        self.localFrame = localFrame
        self.onPress = onPress
        super.init()
        setAccessibilityParent(parent)
        setAccessibilityRole(.button)
        setAccessibilityLabel("\(Music.plainNoteName(midi))（\(Music.solfege(midi))）")
    }

    override func accessibilityFrame() -> NSRect {
        guard let parentView else { return .zero }
        let inWindow = parentView.convert(localFrame, to: nil)
        return parentView.window?.convertToScreen(inWindow) ?? inWindow
    }

    override func accessibilityPerformPress() -> Bool {
        onPress(midi)
        return true
    }
}
