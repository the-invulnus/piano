import AppKit
import NocturneCore

// MARK: - HoverControl

class HoverControl: NSControl {
    var onClick: (() -> Void)?
    var isHovered = false
    var isPressed = false
    private var hoverArea: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isEnabled: Bool {
        didSet {
            if !isEnabled {
                isHovered = false
                isPressed = false
            }
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea {
            removeTrackingArea(hoverArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        if isPressed {
            isPressed = false
        }
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isPressed = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled else { return }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if isPressed != inside {
            isPressed = inside
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if inside {
            onClick?()
        }
    }

    override func resetCursorRects() {
        if isEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onClick?()
        return true
    }
}

// MARK: - IconButton

final class IconButton: HoverControl {
    enum Style {
        case circle
        case plain
    }

    var symbolName: String {
        didSet { needsDisplay = true }
    }

    var isActive = false {
        didSet { needsDisplay = true }
    }

    var repeatsOnHold = false
    var onStep: ((NSEvent.ModifierFlags) -> Void)?
    private var repeatDelayTimer: Timer?
    private var repeatTimer: Timer?
    private var didRepeat = false
    private var holdModifiers: NSEvent.ModifierFlags = []

    private let dimension: CGFloat
    private let iconSize: CGFloat
    private let style: Style

    init(
        symbol: String,
        label: String,
        size: CGFloat = 32,
        style: Style = .circle,
        active: Bool = false,
        onClick: (() -> Void)? = nil
    ) {
        self.symbolName = symbol
        self.dimension = size
        self.iconSize = size * 0.42
        self.style = style
        self.isActive = active
        super.init(frame: .zero)
        self.onClick = onClick
        setAccessibilityLabel(label)
        toolTip = label
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        stopRepeatTimers()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            stopRepeatTimers()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    private func stopRepeatTimers() {
        repeatDelayTimer?.invalidate()
        repeatDelayTimer = nil
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        guard isEnabled else { return }
        holdModifiers = event.modifierFlags
        didRepeat = false
        guard repeatsOnHold else { return }
        stopRepeatTimers()
        repeatDelayTimer = Timer.scheduledTimer(withTimeInterval: 0.34, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPressed else { return }
                self.didRepeat = true
                self.fireStep()
                self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, self.isPressed else {
                            self?.stopRepeatTimers()
                            return
                        }
                        self.fireStep()
                    }
                }
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        stopRepeatTimers()
        guard isEnabled else { return }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if inside, !didRepeat {
            if let onStep {
                onStep(event.modifierFlags)
            } else {
                onClick?()
            }
        }
        didRepeat = false
    }

    override func mouseExited(with event: NSEvent) {
        stopRepeatTimers()
        super.mouseExited(with: event)
    }

    private func fireStep() {
        if let onStep {
            onStep(holdModifiers)
        } else {
            onClick?()
        }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: dimension, height: dimension)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        if !isEnabled {
            context.setAlpha(0.42)
        }

        var symbolColor = Palette.text
        switch style {
        case .circle:
            let fill: NSColor
            if isActive {
                fill = Palette.gold.withAlphaComponent(0.16)
                symbolColor = Palette.goldBright
            } else if isPressed {
                fill = NSColor.white.withAlphaComponent(0.13)
            } else if isHovered {
                fill = NSColor.white.withAlphaComponent(0.095)
            } else {
                fill = NSColor.white.withAlphaComponent(0.06)
            }
            let circleRect = bounds.insetBy(dx: 0.5, dy: 0.5)
            let circlePath = CGPath(ellipseIn: circleRect, transform: nil)
            fillPath(circlePath, color: fill)
            if isActive {
                strokePath(circlePath, color: Palette.gold.withAlphaComponent(0.55), lineWidth: 1)
            } else {
                strokePath(circlePath, color: NSColor.white.withAlphaComponent(0.09), lineWidth: 1)
            }
        case .plain:
            if isHovered || isPressed {
                drawRoundedFill(
                    bounds.insetBy(dx: 2, dy: 2),
                    radius: 6,
                    color: NSColor.white.withAlphaComponent(isPressed ? 0.12 : 0.07)
                )
            }
            if isActive {
                symbolColor = Palette.goldBright
            }
        }

        let inset = bounds.width * 0.22
        drawSymbol(
            symbolName,
            pointSize: iconSize,
            weight: .semibold,
            color: symbolColor,
            in: bounds.insetBy(dx: inset, dy: inset)
        )
        context.restoreGState()
    }
}

// MARK: - PillButton

final class PillButton: HoverControl {
    var title: String {
        didSet {
            setAccessibilityLabel(title)
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    var symbolName: String? {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    var prominent: Bool {
        didSet { needsDisplay = true }
    }

    private let compact: Bool
    private let minWidth: CGFloat

    init(
        title: String,
        symbol: String? = nil,
        prominent: Bool = false,
        compact: Bool = false,
        minWidth: CGFloat = 0,
        onClick: (() -> Void)? = nil
    ) {
        self.title = title
        self.symbolName = symbol
        self.prominent = prominent
        self.compact = compact
        self.minWidth = minWidth
        super.init(frame: .zero)
        self.onClick = onClick
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var buttonHeight: CGFloat { compact ? 28 : 34 }
    private var textFont: NSFont { Typography.sans(compact ? 11 : 12, .semibold) }
    private var horizontalPadding: CGFloat { compact ? 11 : 15 }
    private var symbolBox: CGFloat { compact ? 10 : 11 }

    private var contentWidth: CGFloat {
        let textWidth = ceil(
            (title as NSString).size(withAttributes: [.font: textFont]).width
        )
        let iconPart = symbolName == nil ? 0 : symbolBox + 5
        return textWidth + iconPart + horizontalPadding * 2
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: max(minWidth, contentWidth), height: buttonHeight)
    }

    override var isEnabled: Bool {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        if !isEnabled {
            context.setAlpha(0.45)
        }

        let radius: CGFloat = compact ? 7 : 8
        let textColor: NSColor
        if prominent {
            let top = isPressed ? Palette.gold : Palette.goldBright
            let bottom = isPressed ? Palette.goldDeep : Palette.gold
            drawRoundedGradient(
                bounds.insetBy(dx: 0.5, dy: 0.5),
                radius: radius,
                colors: [top, bottom],
                border: Palette.gold.withAlphaComponent(0.7),
                borderWidth: 1
            )
            textColor = NSColor(hex: 0x1A130A)
        } else {
            let alpha: CGFloat = isPressed ? 0.13 : (isHovered ? 0.09 : 0.065)
            drawRoundedGradient(
                bounds.insetBy(dx: 0.5, dy: 0.5),
                radius: radius,
                colors: [
                    NSColor.white.withAlphaComponent(alpha),
                    NSColor.white.withAlphaComponent(alpha),
                ],
                border: NSColor.white.withAlphaComponent(0.10),
                borderWidth: 1
            )
            textColor = Palette.text
        }

        let textWidth = ceil(
            (title as NSString).size(withAttributes: [.font: textFont]).width
        )
        let iconPart = symbolName == nil ? 0 : symbolBox + 5
        let totalWidth = textWidth + iconPart
        var cursorX = (bounds.width - totalWidth) / 2

        if let symbolName {
            let iconRect = NSRect(
                x: cursorX,
                y: (bounds.height - symbolBox) / 2,
                width: symbolBox,
                height: symbolBox
            )
            drawSymbol(
                symbolName,
                pointSize: compact ? 9.5 : 10.5,
                weight: .bold,
                color: textColor,
                in: iconRect
            )
            cursorX += symbolBox + 5
        }

        drawText(
            title,
            font: textFont,
            color: textColor,
            at: CGPoint(x: cursorX, y: (bounds.height - ceil(textFont.ascender - textFont.descender + textFont.leading)) / 2 + 1)
        )
        context.restoreGState()
    }
}

// MARK: - BadgeView

final class BadgeView: NSView {
    private let label: NSTextField
    private let heightValue: CGFloat
    private let hPadding: CGFloat

    override var isFlipped: Bool { true }

    init(
        text: String,
        font: NSFont = Typography.sans(9, .semibold),
        textColor: NSColor = Palette.secondary,
        fill: NSColor = NSColor.white.withAlphaComponent(0.05),
        stroke: NSColor = NSColor.white.withAlphaComponent(0.08),
        height: CGFloat = 22,
        hPadding: CGFloat = 8
    ) {
        self.label = makeLabel(text, font: font, color: textColor, alignment: .center)
        self.heightValue = height
        self.hPadding = hPadding
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = min(7, height / 2)
        layer?.backgroundColor = fill.cgColor
        layer?.borderColor = stroke.cgColor
        layer?.borderWidth = 1
        layer?.masksToBounds = true
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .horizontal)

        addSubview(label)
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: height),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: hPadding),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -hPadding),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(text: String, font: NSFont, color: NSColor) {
        updateLabel(label, text: text, font: font, color: color, alignment: .center)
    }

    func updateStyle(fill: NSColor, stroke: NSColor) {
        layer?.backgroundColor = fill.cgColor
        layer?.borderColor = stroke.cgColor
    }
}

// MARK: - GoldSlider

final class GoldSlider: NSControl {
    var minValue: Double = 0 {
        didSet { refreshAfterRangeChange() }
    }

    var maxValue: Double = 1 {
        didSet { refreshAfterRangeChange() }
    }

    var step: Double = 0 {
        didSet { refreshAfterRangeChange() }
    }

    private(set) var value: Double = 0
    var onChange: ((Double) -> Void)?
    private var isHovered = false
    private var isDragging = false
    private var hoverArea: NSTrackingArea?
    private let knobInset: CGFloat = 7

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 22)
    }

    override var isEnabled: Bool {
        didSet { needsDisplay = true }
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { needsDisplay = true }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { needsDisplay = true }
        return resigned
    }

    private var fraction: Double {
        let span = maxValue - minValue
        guard span > 0 else { return 0 }
        return min(max((value - minValue) / span, 0), 1)
    }

    private func refreshAfterRangeChange() {
        if value < minValue { value = minValue }
        if value > maxValue { value = maxValue }
        needsDisplay = true
        updateAccessibilityValue()
    }

    func setValue(_ newValue: Double, notify: Bool = false) {
        let clamped = min(max(newValue, minValue), maxValue)
        if notify {
            onChange?(clamped)
        }
        if abs(clamped - value) > 0.000_001 {
            value = clamped
            needsDisplay = true
            updateAccessibilityValue()
        }
    }

    private func quantize(_ raw: Double) -> Double {
        guard step > 0 else { return raw }
        let index = ((raw - minValue) / step).rounded()
        return min(max(minValue + index * step, minValue), maxValue)
    }

    private func updateFromEvent(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let width = max(bounds.width - knobInset * 2, 1)
        let rawFraction = min(max((point.x - knobInset) / width, 0), 1)
        let raw = minValue + Double(rawFraction) * (maxValue - minValue)
        setValue(quantize(raw), notify: true)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea {
            removeTrackingArea(hoverArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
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
        guard isEnabled else { return }
        window?.makeFirstResponder(self)
        isDragging = true
        updateFromEvent(event)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled, isDragging else { return }
        updateFromEvent(event)
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123:
            nudge(by: -1)
        case 124:
            nudge(by: 1)
        default:
            super.keyDown(with: event)
        }
    }

    private func nudge(by direction: Double) {
        let amount = step > 0 ? step : (maxValue - minValue) / 100
        setValue(quantize(value + direction * amount), notify: true)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        if !isEnabled {
            context.setAlpha(0.4)
        }

        let trackLeft = knobInset
        let trackWidth = max(bounds.width - knobInset * 2, 1)
        let trackRect = CGRect(x: trackLeft, y: bounds.midY - 2, width: trackWidth, height: 4)
        drawRoundedFill(
            trackRect,
            radius: 2,
            color: NSColor.white.withAlphaComponent(isHovered ? 0.11 : 0.085)
        )

        let currentFraction = CGFloat(fraction)
        if currentFraction > 0.001 {
            let fillWidth = max(4, trackWidth * currentFraction)
            let fillRect = CGRect(x: trackLeft, y: bounds.midY - 2, width: fillWidth, height: 4)
            drawRoundedGradient(
                fillRect,
                radius: 2,
                colors: [Palette.goldDeep, Palette.goldBright],
                horizontal: true
            )
        }

        let knobCenter = CGPoint(x: trackLeft + trackWidth * currentFraction, y: bounds.midY)
        let radius: CGFloat = isDragging ? 7.2 : (isHovered ? 6.8 : 6.2)
        let isFocused = window?.firstResponder === self
        if isFocused {
            let focusRadius = radius + 3.2
            let focusRect = CGRect(
                x: knobCenter.x - focusRadius,
                y: knobCenter.y - focusRadius,
                width: focusRadius * 2,
                height: focusRadius * 2
            )
            strokePath(
                CGPath(ellipseIn: focusRect, transform: nil),
                color: Palette.goldBright.withAlphaComponent(0.75),
                lineWidth: 1.6
            )
        }
        let shadowRect = CGRect(
            x: knobCenter.x - radius - 1.5,
            y: knobCenter.y - radius,
            width: (radius + 1.5) * 2,
            height: (radius + 1.5) * 2
        )
        fillPath(CGPath(ellipseIn: shadowRect, transform: nil), color: NSColor.black.withAlphaComponent(0.34))

        let outerRect = CGRect(
            x: knobCenter.x - radius - 0.8,
            y: knobCenter.y - radius - 0.8,
            width: (radius + 0.8) * 2,
            height: (radius + 0.8) * 2
        )
        fillPath(CGPath(ellipseIn: outerRect, transform: nil), color: Palette.goldDeep)

        let knobRect = CGRect(
            x: knobCenter.x - radius,
            y: knobCenter.y - radius,
            width: radius * 2,
            height: radius * 2
        )
        drawRoundedGradient(
            knobRect,
            radius: radius,
            colors: [NSColor(hex: 0xFFF6E5), Palette.goldBright, Palette.gold]
        )
        context.restoreGState()
    }

    override func accessibilityPerformIncrement() -> Bool {
        nudge(by: 1)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        nudge(by: -1)
        return true
    }

    private func updateAccessibilityValue() {
        setAccessibilityValue(NSNumber(value: value))
        setAccessibilityMinValue(NSNumber(value: minValue))
        setAccessibilityMaxValue(NSNumber(value: maxValue))
    }
}

// MARK: - ToggleSwitch

final class ToggleSwitch: HoverControl {
    var isOn: Bool = false {
        didSet {
            guard isOn != oldValue else { return }
            refreshAppearance(animated: window != nil)
            setAccessibilityValue(NSNumber(value: isOn))
        }
    }

    var onChange: ((Bool) -> Void)?

    private let trackLayer = CALayer()
    private let knobLayer = CALayer()

    init(isOn: Bool, label: String, onChange: ((Bool) -> Void)? = nil) {
        self.isOn = isOn
        self.onChange = onChange
        super.init(frame: .zero)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(label)
        setAccessibilityValue(NSNumber(value: isOn))
        wantsLayer = true
        layer?.masksToBounds = false
        trackLayer.cornerRadius = 10
        trackLayer.borderWidth = 1
        knobLayer.cornerRadius = 8
        knobLayer.backgroundColor = (isOn ? NSColor(hex: 0xFFF4DF) : NSColor(hex: 0x8F95A0)).cgColor
        knobLayer.shadowColor = NSColor.black.cgColor
        knobLayer.shadowOpacity = 0.35
        knobLayer.shadowRadius = 2
        knobLayer.shadowOffset = CGSize(width: 0, height: -1)
        layer?.addSublayer(trackLayer)
        layer?.addSublayer(knobLayer)
        onClick = { [weak self] in
            guard let self else { return }
            self.isOn.toggle()
            self.onChange?(self.isOn)
        }
        refreshAppearance(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 34, height: 20)
    }

    override var isEnabled: Bool {
        didSet { alphaValue = isEnabled ? 1 : 0.45 }
    }

    override func layout() {
        super.layout()
        positionLayers(animated: false)
    }

    private func positionLayers(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        if animated {
            CATransaction.setAnimationDuration(0.15)
        }
        let trackFrame = CGRect(
            x: (bounds.width - 34) / 2,
            y: (bounds.height - 20) / 2,
            width: 34,
            height: 20
        )
        trackLayer.frame = trackFrame
        let knobX = trackFrame.minX + (isOn ? 16 : 2)
        knobLayer.frame = CGRect(x: knobX, y: trackFrame.minY + 2, width: 16, height: 16)
        trackLayer.backgroundColor = (
            isOn ? Palette.gold.withAlphaComponent(isHovered ? 1.0 : 0.9) : NSColor.white.withAlphaComponent(0.10)
        ).cgColor
        trackLayer.borderColor = (
            isOn ? Palette.goldBright.withAlphaComponent(0.55) : NSColor.white.withAlphaComponent(0.14)
        ).cgColor
        knobLayer.backgroundColor = (
            isOn ? NSColor(hex: 0xFFF4DF) : NSColor(hex: 0x8F95A0)
        ).cgColor
        CATransaction.commit()
    }

    private func refreshAppearance(animated: Bool) {
        positionLayers(animated: animated)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        refreshAppearance(animated: false)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        refreshAppearance(animated: false)
    }
}

// MARK: - SegmentedControlView

final class SegmentedControlView: HoverControl {
    struct Item {
        let title: String
        let caption: String?

        init(_ title: String, caption: String? = nil) {
            self.title = title
            self.caption = caption
        }
    }

    enum Style {
        case pill
        case card
    }

    var items: [Item] {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
            updateAccessibility()
        }
    }

    var selectedIndex: Int {
        didSet {
            if selectedIndex != oldValue {
                needsDisplay = true
                updateAccessibility()
            }
        }
    }

    var onChange: ((Int) -> Void)?
    private let style: Style
    private var itemFrames: [CGRect] = []
    private var hoveredIndex: Int?
    private var pressedIndex: Int?
    private var itemTrackingArea: NSTrackingArea?
    private var axElements: [SegmentedOptionAccessibilityElement] = []

    init(
        items: [Item],
        style: Style,
        selectedIndex: Int,
        label: String,
        onChange: ((Int) -> Void)? = nil
    ) {
        self.items = items
        self.style = style
        self.selectedIndex = selectedIndex
        self.onChange = onChange
        super.init(frame: .zero)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel(label)
        updateAccessibility()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        switch style {
        case .pill:
            let widths = items.map { item -> CGFloat in
                let textWidth = ceil(
                    (item.title as NSString).size(withAttributes: [.font: Typography.sans(10.5, .semibold)]).width
                )
                return textWidth + 26
            }
            return NSSize(width: widths.reduce(0, +) + 6, height: 28)
        case .card:
            return NSSize(width: NSView.noIntrinsicMetric, height: 54)
        }
    }

    private func layoutItems() {
        guard !items.isEmpty else {
            itemFrames = []
            return
        }
        switch style {
        case .pill:
            let widths = items.map { item -> CGFloat in
                let textWidth = ceil(
                    (item.title as NSString).size(withAttributes: [.font: Typography.sans(10.5, .semibold)]).width
                )
                return textWidth + 26
            }
            let total = widths.reduce(0, +) + 6
            var x = max(0, (bounds.width - total) / 2) + 3
            itemFrames = widths.map { width in
                let frame = CGRect(x: x, y: (bounds.height - 22) / 2, width: width, height: 22)
                x += width
                return frame
            }
        case .card:
            let spacing: CGFloat = 8
            let width = (bounds.width - spacing * CGFloat(items.count - 1)) / CGFloat(items.count)
            itemFrames = items.indices.map { index in
                CGRect(
                    x: CGFloat(index) * (width + spacing),
                    y: 0,
                    width: max(0, width),
                    height: bounds.height
                )
            }
        }
    }

    override func layout() {
        super.layout()
        layoutItems()
        updateAccessibility()
    }

    private func index(at point: CGPoint) -> Int? {
        layoutItems()
        return itemFrames.firstIndex { $0.contains(point) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let itemTrackingArea {
            removeTrackingArea(itemTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        itemTrackingArea = area
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    override func mouseMoved(with event: NSEvent) {
        guard isEnabled else { return }
        let next = index(at: convert(event.locationInWindow, from: nil))
        if next != hoveredIndex {
            hoveredIndex = next
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressedIndex = index(at: convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled else { return }
        let next = index(at: convert(event.locationInWindow, from: nil))
        if next != pressedIndex {
            pressedIndex = next
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }
        let point = convert(event.locationInWindow, from: nil)
        let upIndex = index(at: point)
        let chosen = pressedIndex
        pressedIndex = nil
        needsDisplay = true
        guard upIndex != nil, upIndex == chosen else { return }
        select(upIndex!, notify: true)
    }

    func select(_ index: Int, notify: Bool = false) {
        guard items.indices.contains(index), selectedIndex != index else { return }
        selectedIndex = index
        if notify {
            onChange?(index)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        if !isEnabled {
            context.setAlpha(0.45)
        }
        layoutItems()

        switch style {
        case .pill:
            drawRoundedFill(bounds, radius: 8, color: NSColor.white.withAlphaComponent(0.05))
            for (index, item) in items.enumerated() where itemFrames.indices.contains(index) {
                let frame = itemFrames[index]
                let selected = index == selectedIndex
                if selected {
                    drawRoundedGradient(
                        frame,
                        radius: 6,
                        colors: [Palette.goldBright, Palette.goldBright]
                    )
                } else if hoveredIndex == index {
                    drawRoundedFill(
                        frame,
                        radius: 6,
                        color: NSColor.white.withAlphaComponent(0.06)
                    )
                }
                let color = selected ? NSColor(hex: 0x1A130A) : (hoveredIndex == index ? Palette.text : Palette.secondary)
                drawCenteredText(
                    item.title,
                    font: Typography.sans(10.5, .semibold),
                    color: color,
                    at: CGPoint(x: frame.midX, y: frame.midY)
                )
            }
        case .card:
            for (index, item) in items.enumerated() where itemFrames.indices.contains(index) {
                let frame = itemFrames[index]
                let selected = index == selectedIndex
                let hovered = hoveredIndex == index
                let fill = selected
                    ? Palette.gold.withAlphaComponent(0.13)
                    : NSColor.white.withAlphaComponent(hovered ? 0.06 : 0.035)
                let border = selected
                    ? Palette.gold.withAlphaComponent(0.5)
                    : NSColor.white.withAlphaComponent(hovered ? 0.12 : 0.07)
                drawRoundedGradient(
                    frame.insetBy(dx: 0.5, dy: 0.5),
                    radius: 8,
                    colors: [fill, fill],
                    border: border,
                    borderWidth: 1
                )
                let titleColor = selected ? Palette.goldBright : Palette.text
                let captionColor = selected
                    ? Palette.gold.withAlphaComponent(0.88)
                    : Palette.secondary
                if let caption = item.caption {
                    drawCenteredText(
                        item.title,
                        font: Typography.serif(16, .medium),
                        color: titleColor,
                        at: CGPoint(x: frame.midX, y: frame.midY - 9)
                    )
                    drawCenteredText(
                        caption,
                        font: Typography.sans(10.5, .medium),
                        color: captionColor,
                        at: CGPoint(x: frame.midX, y: frame.midY + 12)
                    )
                } else {
                    drawCenteredText(
                        item.title,
                        font: Typography.serif(16, .medium),
                        color: titleColor,
                        at: CGPoint(x: frame.midX, y: frame.midY)
                    )
                }
            }
        }
        context.restoreGState()
    }

    override func accessibilityChildren() -> [Any]? {
        if axElements.count != items.count {
            updateAccessibility()
        }
        return axElements
    }

    private func updateAccessibility() {
        if items.indices.contains(selectedIndex) {
            setAccessibilityValue(items[selectedIndex].title)
        }
        layoutItems()
        axElements = items.indices.map { index in
            let item = items[index]
            let frame = itemFrames.indices.contains(index) ? itemFrames[index] : .zero
            let label = item.caption.map { "\(item.title)，\($0)" } ?? item.title
            return SegmentedOptionAccessibilityElement(
                parent: self,
                index: index,
                label: label,
                selected: index == selectedIndex,
                localFrame: frame
            ) { [weak self] chosen in
                self?.select(chosen, notify: true)
            }
        }
        setAccessibilityChildren(axElements)
    }
}

private final class SegmentedOptionAccessibilityElement: NSAccessibilityElement {
    private weak var parentView: NSView?
    private let optionIndex: Int
    private let localFrame: CGRect
    private let onActivate: (Int) -> Void

    init(
        parent: NSView,
        index: Int,
        label: String,
        selected: Bool,
        localFrame: CGRect,
        onActivate: @escaping (Int) -> Void
    ) {
        self.parentView = parent
        self.optionIndex = index
        self.localFrame = localFrame
        self.onActivate = onActivate
        super.init()
        setAccessibilityParent(parent)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(label)
        setAccessibilityValue(NSNumber(value: selected))
    }

    override func accessibilityFrame() -> NSRect {
        guard let parentView else { return .zero }
        let inWindow = parentView.convert(localFrame, to: nil)
        return parentView.window?.convertToScreen(inWindow) ?? inWindow
    }

    override func accessibilityPerformPress() -> Bool {
        onActivate(optionIndex)
        return true
    }
}

// MARK: - SoundProfileTilesView

final class SoundProfileTilesView: HoverControl {
    var selectedProfile: SoundProfile {
        didSet {
            if selectedProfile != oldValue {
                needsDisplay = true
                updateAccessibility()
            }
        }
    }

    var onSelect: ((SoundProfile) -> Void)?
    private var hoveredIndex: Int?
    private var pressedIndex: Int?
    private var tileTrackingArea: NSTrackingArea?
    private let profiles = SoundProfile.allCases
    private var axElements: [SegmentedOptionAccessibilityElement] = []

    init(selected: SoundProfile, onSelect: ((SoundProfile) -> Void)? = nil) {
        self.selectedProfile = selected
        self.onSelect = onSelect
        super.init(frame: .zero)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("声场")
        updateAccessibility()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 82)
    }

    override func layout() {
        super.layout()
        updateAccessibility()
    }

    private func tileFrames() -> [CGRect] {
        let spacing: CGFloat = 8
        let count = CGFloat(profiles.count)
        let width = (bounds.width - spacing * (count - 1)) / count
        return profiles.indices.map { index in
            CGRect(
                x: CGFloat(index) * (width + spacing),
                y: 0,
                width: max(0, width),
                height: bounds.height
            )
        }
    }

    private func index(at point: CGPoint) -> Int? {
        tileFrames().firstIndex { $0.contains(point) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tileTrackingArea {
            removeTrackingArea(tileTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tileTrackingArea = area
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    override func mouseMoved(with event: NSEvent) {
        let next = index(at: convert(event.locationInWindow, from: nil))
        if next != hoveredIndex {
            hoveredIndex = next
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        pressedIndex = index(at: convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let next = index(at: convert(event.locationInWindow, from: nil))
        if next != pressedIndex {
            pressedIndex = next
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        let upIndex = index(at: convert(event.locationInWindow, from: nil))
        let chosen = pressedIndex
        pressedIndex = nil
        needsDisplay = true
        guard let upIndex, upIndex == chosen else { return }
        let profile = profiles[upIndex]
        selectedProfile = profile
        onSelect?(profile)
    }

    override func draw(_ dirtyRect: NSRect) {
        let frames = tileFrames()
        for (index, profile) in profiles.enumerated() {
            let frame = frames[index]
            let selected = profile == selectedProfile
            let hovered = hoveredIndex == index
            let pressed = pressedIndex == index
            let fill = selected
                ? Palette.gold.withAlphaComponent(0.12)
                : NSColor.white.withAlphaComponent(pressed ? 0.075 : (hovered ? 0.055 : 0.035))
            let border = selected
                ? Palette.gold.withAlphaComponent(0.52)
                : NSColor.white.withAlphaComponent(hovered ? 0.12 : 0.065)
            drawRoundedGradient(
                frame.insetBy(dx: 0.5, dy: 0.5),
                radius: 8,
                colors: [fill, fill],
                border: border,
                borderWidth: 1
            )

            let dotRect = CGRect(x: frame.minX + 10, y: frame.minY + 11.5, width: 6, height: 6)
            fillPath(CGPath(ellipseIn: dotRect, transform: nil), color: profile.dotColor)
            drawText(
                profile.english,
                font: Typography.sans(9, .semibold),
                color: Palette.tertiary,
                tracking: 0.6,
                at: CGPoint(x: dotRect.maxX + 5, y: frame.minY + 8)
            )
            drawText(
                profile.title,
                font: Typography.serif(15, .medium),
                color: Palette.text,
                at: CGPoint(x: frame.minX + 10, y: frame.minY + 24)
            )
            drawTextInRect(
                profile.detail,
                rect: CGRect(x: frame.minX + 10, y: frame.minY + 49, width: max(0, frame.width - 20), height: 18),
                font: Typography.sans(10.5, .medium),
                color: Palette.secondary,
                lineBreak: .byTruncatingTail
            )
        }
    }

    override func accessibilityChildren() -> [Any]? {
        if axElements.count != profiles.count {
            updateAccessibility()
        }
        return axElements
    }

    private func updateAccessibility() {
        setAccessibilityValue(selectedProfile.title)
        let frames = tileFrames()
        axElements = profiles.enumerated().map { index, profile in
            let frame = frames.indices.contains(index) ? frames[index] : .zero
            return SegmentedOptionAccessibilityElement(
                parent: self,
                index: index,
                label: "\(profile.title)，\(profile.detail)",
                selected: profile == selectedProfile,
                localFrame: frame
            ) { [weak self] chosen in
                guard let self, self.profiles.indices.contains(chosen) else { return }
                let picked = self.profiles[chosen]
                self.selectedProfile = picked
                self.onSelect?(picked)
            }
        }
        setAccessibilityChildren(axElements)
    }
}
