import AppKit

final class SectionHeadingView: NSView {
    override var isFlipped: Bool { true }

    init(eyebrow: String, title: String, detail: String? = nil) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let eyebrowLabel = makeLabel(
            eyebrow.uppercased(),
            font: Typography.sans(10, .semibold),
            color: Palette.gold,
            tracking: 2.2
        )
        let titleLabel = makeLabel(title, font: Typography.serif(30, .medium), color: Palette.text)
        var views: [NSView] = [eyebrowLabel, titleLabel]
        if let detail {
            let detailLabel = makeLabel(detail, font: Typography.sans(12.5), color: Palette.secondary)
            views.append(detailLabel)
            NSLayoutConstraint.activate([
                detailLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 680),
            ])
        }
        let stack = makeVStack(views, spacing: 5)
        addSubview(stack)
        stack.pinEdges(to: self)
        NSLayoutConstraint.activate([
            eyebrowLabel.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
            titleLabel.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

final class LabeledSliderView: NSView {
    let slider = GoldSlider()
    private let titleLabel: NSTextField
    private let detailLabel: NSTextField
    private let valueLabel: NSTextField
    private let formatter: (Double) -> String
    var onChange: ((Double) -> Void)?

    override var isFlipped: Bool { true }

    init(
        title: String,
        detail: String,
        min minValue: Double,
        max maxValue: Double,
        step: Double = 0,
        initialValue: Double,
        formatter: @escaping (Double) -> String,
        onChange: ((Double) -> Void)? = nil
    ) {
        self.titleLabel = makeLabel(title, font: Typography.sans(12, .semibold), color: Palette.text)
        self.detailLabel = makeLabel(detail, font: Typography.sans(10.5), color: Palette.tertiary)
        self.valueLabel = makeLabel("", font: Typography.mono(10.5, .semibold), color: Palette.goldBright, alignment: .right)
        self.formatter = formatter
        self.onChange = onChange
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        valueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        slider.minValue = minValue
        slider.maxValue = maxValue
        slider.step = step
        slider.setAccessibilityLabel(title)
        slider.setAccessibilityHelp(detail)
        slider.setValue(initialValue)
        valueLabel.stringValue = formatter(initialValue)

        let topRow = makeHStack([titleLabel, detailLabel, SpacerView(), valueLabel], spacing: 8)
        let stack = makeVStack([topRow, slider], spacing: 5)
        addSubview(stack)
        stack.pinEdges(to: self)
        topRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        slider.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        slider.heightAnchor.constraint(equalToConstant: 22).isActive = true

        slider.onChange = { [weak self] value in
            guard let self else { return }
            self.valueLabel.stringValue = self.formatter(value)
            self.onChange?(value)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setValue(_ value: Double) {
        slider.setValue(value)
        valueLabel.stringValue = formatter(value)
    }

    func setRange(min minValue: Double, max maxValue: Double) {
        slider.minValue = minValue
        slider.maxValue = maxValue
    }

    func setValueText(_ text: String) {
        valueLabel.stringValue = text
    }
}

final class ToggleRowView: NSView {
    let toggle: ToggleSwitch
    private let titleLabel: NSTextField
    private let detailLabel: NSTextField
    var onChange: ((Bool) -> Void)?

    override var isFlipped: Bool { true }

    init(
        title: String,
        detail: String,
        isOn: Bool,
        onChange: ((Bool) -> Void)? = nil
    ) {
        self.toggle = ToggleSwitch(isOn: isOn, label: title)
        self.titleLabel = makeLabel(title, font: Typography.sans(12, .semibold), color: Palette.text)
        self.detailLabel = makeLabel(detail, font: Typography.sans(10.5), color: Palette.tertiary)
        self.onChange = onChange
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let textStack = makeVStack([titleLabel, detailLabel], spacing: 2)
        let row = makeHStack([textStack, SpacerView(), toggle], spacing: 10, alignment: .centerY)
        addSubview(row)
        row.pinEdges(to: self)
        toggle.widthAnchor.constraint(equalToConstant: 34).isActive = true
        toggle.heightAnchor.constraint(equalToConstant: 20).isActive = true

        toggle.onChange = { [weak self] newValue in
            self?.onChange?(newValue)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setOn(_ value: Bool) {
        toggle.isOn = value
    }

    func setTitle(_ title: String, detail: String? = nil) {
        if titleLabel.stringValue != title {
            titleLabel.stringValue = title
            toggle.setAccessibilityLabel(title)
        }
        if let detail, detailLabel.stringValue != detail {
            detailLabel.stringValue = detail
        }
    }
}

final class ProgressBarView: NSView {
    var progress: Double = 0 {
        didSet {
            if abs(progress - oldValue) > 0.0001 {
                needsDisplay = true
            }
        }
    }

    var fillColors: [NSColor] = [Palette.gold, Palette.goldBright]
    var trackColor: NSColor = NSColor.white.withAlphaComponent(0.09)
    var onSeek: ((Double) -> Void)? {
        didSet {
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }
    }

    private var isHovered = false
    private var isScrubbing = false
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: onSeek != nil ? 14 : 4)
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
        if onSeek != nil {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        guard onSeek != nil else { return }
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard onSeek != nil else { return }
        isScrubbing = true
        seek(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isScrubbing, onSeek != nil else { return }
        seek(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard isScrubbing else { return }
        isScrubbing = false
        needsDisplay = true
    }

    private func seek(with event: NSEvent) {
        guard bounds.width > 1 else { return }
        let point = convert(event.locationInWindow, from: nil)
        let fraction = Double(min(max(point.x / bounds.width, 0), 1))
        progress = fraction
        onSeek?(fraction)
    }

    override func draw(_ dirtyRect: NSRect) {
        let trackHeight: CGFloat = onSeek != nil ? (isHovered || isScrubbing ? 5 : 4) : bounds.height
        let trackRect = CGRect(
            x: 0,
            y: (bounds.height - trackHeight) / 2,
            width: bounds.width,
            height: trackHeight
        )
        let radius = trackHeight / 2
        drawRoundedFill(trackRect, radius: radius, color: trackColor)
        let fraction = CGFloat(min(max(progress, 0), 1))
        if fraction > 0.001 {
            let width = max(trackHeight, trackRect.width * fraction)
            let fillRect = CGRect(
                x: 0,
                y: trackRect.minY,
                width: min(width, trackRect.width),
                height: trackHeight
            )
            if fillColors.count >= 2 {
                drawRoundedGradient(fillRect, radius: radius, colors: fillColors, horizontal: true)
            } else if let color = fillColors.first {
                drawRoundedFill(fillRect, radius: radius, color: color)
            }
        }
        if onSeek != nil, (isHovered || isScrubbing) {
            let thumbX = min(max(trackRect.width * fraction, 5), max(5, trackRect.width - 5))
            let thumbRadius: CGFloat = isScrubbing ? 5.5 : 4.5
            let thumbRect = CGRect(
                x: thumbX - thumbRadius,
                y: bounds.midY - thumbRadius,
                width: thumbRadius * 2,
                height: thumbRadius * 2
            )
            drawRoundedGradient(
                thumbRect,
                radius: thumbRadius,
                colors: [NSColor(hex: 0xFFF6E5), Palette.goldBright]
            )
        }
    }
}

final class DotView: NSView {
    var color: NSColor = Palette.goldBright {
        didSet { needsDisplay = true }
    }

    var glows = false
    private let dotSize: CGFloat

    init(size: CGFloat = 6, glows: Bool = false) {
        self.dotSize = size
        self.glows = glows
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: dotSize, height: dotSize)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        if glows {
            drawGlowDot(in: rect, color: color, glow: 0.7)
        } else {
            fillPath(CGPath(ellipseIn: rect, transform: nil), color: color)
        }
    }
}
