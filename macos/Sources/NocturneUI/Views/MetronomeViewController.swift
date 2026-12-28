import AppKit
import Combine
import NocturneCore

private func classicalTempoName(for bpm: Int) -> String {
    switch bpm {
    case ..<60: return "Largo · 广板"
    case 60...65: return "Larghetto · 小广板"
    case 66...75: return "Adagio · 柔板"
    case 76...107: return "Andante · 行板"
    case 108...119: return "Moderato · 中板"
    case 120...155: return "Allegro · 快板"
    case 156...175: return "Vivace · 活跃"
    default: return "Presto · 急板"
    }
}

final class MetronomeViewController: NSViewController {
    private let store: PianoStore
    private var cancellables = Set<AnyCancellable>()

    private let statusPill = MetronomeStatusPillView()
    private let dial = BpmDialView()
    private let bpmSlider = GoldSlider()
    private let sliderValueLabel = makeLabel(
        "104 BPM",
        font: Typography.mono(10.5, .semibold),
        color: Palette.goldBright,
        alignment: .center
    )
    private let presetBpms = [60, 80, 100, 120]
    private var presetButtons: [Int: PillButton] = [:]
    private let tapButton = PillButton(title: "TAP 定速", symbol: "hand.tap", minWidth: 102)
    private let startButton: PillButton
    private let pulsesView = BeatDotsView()
    private let pendulum = PendulumView()
    private let pulseSignatureLabel = makeLabel(
        "4/4 · 标准",
        font: Typography.serif(18, .medium),
        color: Palette.text
    )
    private let pulseCaptionLabel = makeLabel(
        "每拍一次提示",
        font: Typography.sans(10.5, .medium),
        color: Palette.tertiary
    )
    private let signatureControl: SegmentedControlView
    private let toneControl: SegmentedControlView
    private let volumeSlider: LabeledSliderView
    private let subdivisionToggle = ToggleRowView(
        title: "八分细分",
        detail: "在每两个主拍之间加入较轻的细分提示",
        isOn: false
    )
    private let accentToggle = ToggleRowView(
        title: "小节重音",
        detail: "每小节第一拍使用更高、更清晰的音头",
        isOn: true
    )

    init(store: PianoStore) {
        self.store = store
        self.startButton = PillButton(
            title: "启动节拍器",
            symbol: "play.fill",
            prominent: true,
            minWidth: 124
        )
        self.signatureControl = SegmentedControlView(
            items: metronomeSignatures.map { .init($0.label, caption: $0.caption) },
            style: .card,
            selectedIndex: store.metronome.signatureId,
            label: "拍号"
        )
        self.toneControl = SegmentedControlView(
            items: MetronomeTone.allCases.map { .init($0.title) },
            style: .pill,
            selectedIndex: store.metronome.toneId,
            label: "节拍器音色"
        )
        self.volumeSlider = LabeledSliderView(
            title: "节拍器音量",
            detail: "独立调节节拍提示音音量",
            min: 0,
            max: 1.5,
            initialValue: store.metronome.volume,
            formatter: { "\(Int(($0 * 100).rounded()))%" }
        )
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = FlippedView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildLayout()
        bind()
        refresh()
    }

    private func buildLayout() {
        let heading = SectionHeadingView(
            eyebrow: "METRONOME",
            title: "节拍器",
            detail: "与钢琴引擎共用音频时钟，适合慢练、分拍与速度爬升"
        )
        let headerRow = makeHStack([heading, SpacerView(), statusPill], spacing: 12, alignment: .top)
        headerRow.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(headerRow)

        let leftPanel = PanelView()
        leftPanel.cornerRadius = 12
        leftPanel.fillTop = Palette.surface.withAlphaComponent(0.84)
        leftPanel.fillBottom = Palette.surface.withAlphaComponent(0.84)
        leftPanel.borderColor = Palette.line.withAlphaComponent(0.72)
        leftPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(leftPanel)

        let minusButton = IconButton(symbol: "minus", label: "降低速度（按住连按，Shift 步进 ±5）", size: 34)
        minusButton.repeatsOnHold = true
        minusButton.onStep = { [weak store] modifiers in
            store?.nudgeBpm(modifiers.contains(.shift) ? -5 : -1)
        }
        let plusButton = IconButton(symbol: "plus", label: "提高速度（按住连按，Shift 步进 ±5）", size: 34)
        plusButton.repeatsOnHold = true
        plusButton.onStep = { [weak store] modifiers in
            store?.nudgeBpm(modifiers.contains(.shift) ? 5 : 1)
        }

        dial.translatesAutoresizingMaskIntoConstraints = false
        dial.onChangeBpm = { [weak store] next in
            store?.setBpm(next)
        }
        dial.onResetBpm = { [weak store] in
            store?.setBpm(104)
        }
        let dialRow = makeHStack([minusButton, dial, plusButton], spacing: 18)
        NSLayoutConstraint.activate([
            dial.widthAnchor.constraint(equalToConstant: 214),
            dial.heightAnchor.constraint(equalToConstant: 214),
        ])

        bpmSlider.minValue = 40
        bpmSlider.maxValue = 220
        bpmSlider.step = 1
        bpmSlider.setAccessibilityLabel("速度 BPM")
        bpmSlider.setAccessibilityHelp("40 到 220 BPM")
        bpmSlider.heightAnchor.constraint(equalToConstant: 22).isActive = true
        bpmSlider.onChange = { [weak store] value in
            store?.setBpm(Int(value.rounded()))
        }

        // Exact centered BPM label row (immune to 40 vs 220 digit width asymmetry)
        let sliderLabels = FlippedView()
        sliderLabels.translatesAutoresizingMaskIntoConstraints = false
        let minLabel = makeLabel("40", font: Typography.mono(10), color: Palette.tertiary)
        let maxLabel = makeLabel("220", font: Typography.mono(10), color: Palette.tertiary, alignment: .right)
        sliderLabels.addSubview(minLabel)
        sliderLabels.addSubview(sliderValueLabel)
        sliderLabels.addSubview(maxLabel)
        NSLayoutConstraint.activate([
            sliderLabels.heightAnchor.constraint(equalToConstant: 16),
            minLabel.leadingAnchor.constraint(equalTo: sliderLabels.leadingAnchor),
            minLabel.centerYAnchor.constraint(equalTo: sliderLabels.centerYAnchor),
            sliderValueLabel.centerXAnchor.constraint(equalTo: sliderLabels.centerXAnchor),
            sliderValueLabel.centerYAnchor.constraint(equalTo: sliderLabels.centerYAnchor),
            maxLabel.trailingAnchor.constraint(equalTo: sliderLabels.trailingAnchor),
            maxLabel.centerYAnchor.constraint(equalTo: sliderLabels.centerYAnchor),
        ])

        let sliderStack = makeVStack([bpmSlider, sliderLabels], spacing: 4)

        // Quick BPM preset chips
        var presetViews: [NSView] = []
        for preset in presetBpms {
            let chip = PillButton(title: "\(preset)", compact: true, minWidth: 52)
            chip.onClick = { [weak store] in store?.setBpm(preset) }
            presetButtons[preset] = chip
            presetViews.append(chip)
        }
        let presetRow = makeHStack(presetViews, spacing: 8)

        tapButton.onClick = { [weak store] in store?.tapTempo() }
        startButton.onClick = { [weak store] in store?.toggleMetronome() }
        let buttonsRow = makeHStack([tapButton, startButton], spacing: 10)

        let caption = makeLabel(
            "上下拖动表盘或滚轮调速；按 T 定速，空格启停，全局 ⇧⌘K",
            font: Typography.sans(10.5),
            color: Palette.tertiary,
            alignment: .center
        )

        let leftContent = makeVStack(
            [dialRow, sliderStack, presetRow, buttonsRow, caption],
            spacing: 14,
            alignment: .centerX
        )
        leftPanel.addSubview(leftContent)

        let sliderPreferredWidth = sliderStack.widthAnchor.constraint(equalTo: leftContent.widthAnchor)
        sliderPreferredWidth.priority = .init(750)

        NSLayoutConstraint.activate([
            headerRow.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            headerRow.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            headerRow.topAnchor.constraint(equalTo: view.topAnchor, constant: 28),

            leftPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            leftPanel.topAnchor.constraint(equalTo: headerRow.bottomAnchor, constant: 18),
            leftPanel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -22),

            leftContent.leadingAnchor.constraint(greaterThanOrEqualTo: leftPanel.leadingAnchor, constant: 20),
            leftContent.trailingAnchor.constraint(lessThanOrEqualTo: leftPanel.trailingAnchor, constant: -20),
            leftContent.centerXAnchor.constraint(equalTo: leftPanel.centerXAnchor),
            leftContent.centerYAnchor.constraint(equalTo: leftPanel.centerYAnchor),
            leftContent.topAnchor.constraint(greaterThanOrEqualTo: leftPanel.topAnchor, constant: 16),
            leftContent.bottomAnchor.constraint(lessThanOrEqualTo: leftPanel.bottomAnchor, constant: -16),

            sliderStack.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
            sliderPreferredWidth,
            bpmSlider.widthAnchor.constraint(equalTo: sliderStack.widthAnchor),
            sliderLabels.widthAnchor.constraint(equalTo: sliderStack.widthAnchor),
            caption.widthAnchor.constraint(lessThanOrEqualToConstant: 380),
        ])

        let pulsePanel = PanelView()
        pulsePanel.cornerRadius = 12
        pulsePanel.fillTop = Palette.surface.withAlphaComponent(0.84)
        pulsePanel.fillBottom = Palette.surface.withAlphaComponent(0.84)
        pulsePanel.borderColor = Palette.line.withAlphaComponent(0.72)
        pulsePanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pulsePanel)

        pendulum.translatesAutoresizingMaskIntoConstraints = false
        let pulseEyebrow = makeLabel(
            "PULSE",
            font: Typography.sans(10, .semibold),
            color: Palette.gold,
            tracking: 2
        )
        let pulseText = makeVStack(
            [pulseEyebrow, pulseSignatureLabel, pulsesView, pulseCaptionLabel],
            spacing: 7
        )
        let pulseRow = makeHStack([pendulum, pulseText, SpacerView()], spacing: 20)
        pulsePanel.addSubview(pulseRow)
        pulseRow.pinEdges(
            to: pulsePanel,
            insets: NSEdgeInsets(top: 14, left: 18, bottom: 14, right: 18)
        )
        NSLayoutConstraint.activate([
            pulsePanel.leadingAnchor.constraint(equalTo: leftPanel.trailingAnchor, constant: 14),
            pulsePanel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            pulsePanel.topAnchor.constraint(equalTo: leftPanel.topAnchor),
            pulsePanel.heightAnchor.constraint(equalToConstant: 142),
            pulsePanel.widthAnchor.constraint(equalTo: leftPanel.widthAnchor),

            pendulum.widthAnchor.constraint(equalToConstant: 118),
            pendulum.heightAnchor.constraint(equalToConstant: 102),
            pulsesView.heightAnchor.constraint(equalToConstant: 24),
        ])

        let optionsPanel = PanelView()
        optionsPanel.cornerRadius = 12
        optionsPanel.fillTop = Palette.surface.withAlphaComponent(0.84)
        optionsPanel.fillBottom = Palette.surface.withAlphaComponent(0.84)
        optionsPanel.borderColor = Palette.line.withAlphaComponent(0.72)
        optionsPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(optionsPanel)

        let signatureTitle = makeLabel("拍号", font: Typography.sans(11, .semibold), color: Palette.secondary)
        let dividerA = DividerView()
        let toneTitle = makeLabel("音色", font: Typography.sans(11, .semibold), color: Palette.secondary)
        toneControl.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let toneRow = makeHStack([toneTitle, SpacerView(), toneControl], spacing: 10)
        let dividerB = DividerView()
        let dividerC = DividerView()
        let optionsStack = makeVStack(
            [
                signatureTitle,
                signatureControl,
                dividerA,
                toneRow,
                dividerB,
                volumeSlider,
                dividerC,
                subdivisionToggle,
                accentToggle,
            ],
            spacing: 12
        )
        optionsPanel.addSubview(optionsStack)
        NSLayoutConstraint.activate([
            optionsStack.leadingAnchor.constraint(equalTo: optionsPanel.leadingAnchor, constant: 18),
            optionsStack.trailingAnchor.constraint(equalTo: optionsPanel.trailingAnchor, constant: -18),
            optionsStack.topAnchor.constraint(equalTo: optionsPanel.topAnchor, constant: 16),
            optionsStack.bottomAnchor.constraint(lessThanOrEqualTo: optionsPanel.bottomAnchor, constant: -16),

            optionsPanel.leadingAnchor.constraint(equalTo: pulsePanel.leadingAnchor),
            optionsPanel.trailingAnchor.constraint(equalTo: pulsePanel.trailingAnchor),
            optionsPanel.topAnchor.constraint(equalTo: pulsePanel.bottomAnchor, constant: 14),
            optionsPanel.bottomAnchor.constraint(equalTo: leftPanel.bottomAnchor),

            signatureControl.widthAnchor.constraint(equalTo: optionsStack.widthAnchor),
            signatureControl.heightAnchor.constraint(equalToConstant: 54),
            dividerA.widthAnchor.constraint(equalTo: optionsStack.widthAnchor),
            toneRow.widthAnchor.constraint(equalTo: optionsStack.widthAnchor),
            dividerB.widthAnchor.constraint(equalTo: optionsStack.widthAnchor),
            volumeSlider.widthAnchor.constraint(equalTo: optionsStack.widthAnchor),
            dividerC.widthAnchor.constraint(equalTo: optionsStack.widthAnchor),
            subdivisionToggle.widthAnchor.constraint(equalTo: optionsStack.widthAnchor),
            accentToggle.widthAnchor.constraint(equalTo: optionsStack.widthAnchor),
        ])

        signatureControl.onChange = { [weak store] index in
            store?.setSignature(index)
        }
        toneControl.onChange = { [weak store] index in
            store?.setTone(index)
        }
        volumeSlider.onChange = { [weak store] value in
            store?.setMetronomeVolume(value)
        }
        subdivisionToggle.onChange = { [weak store] value in
            store?.setSubdivision(value)
        }
        accentToggle.onChange = { [weak store] value in
            store?.setAccent(value)
        }
    }

    private func bind() {
        Publishers.CombineLatest3(
            store.$metronome.removeDuplicates(),
            store.$enginePhase.removeDuplicates(),
            store.$tapFeedbackCount.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.refresh()
        }
        .store(in: &cancellables)

        store.metronomeTicker.$state
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self, self.view.window != nil else { return }
                self.tickerDidUpdate(state)
            }
            .store(in: &cancellables)
    }

    private func tickerDidUpdate(_ state: MetronomeRuntimeState) {
        let running = store.metronome.running
        pendulum.update(
            swingIndex: state.swingIndex,
            swingFraction: state.swingFraction,
            running: running
        )
        pulsesView.update(
            activeIndex: running ? state.pulseIndex : nil,
            pulseFraction: state.pulseFraction
        )
    }

    private func refresh() {
        let metronome = store.metronome
        let signature = metronome.signature
        let isCompound68 = metronome.signatureId == 3

        dial.bpm = metronome.bpm
        dial.signatureLabel = signature.label
        dial.running = metronome.running
        statusPill.running = metronome.running

        bpmSlider.setValue(Double(metronome.bpm))
        sliderValueLabel.stringValue = "\(metronome.bpm) BPM"

        for (preset, button) in presetButtons {
            button.prominent = metronome.bpm == preset
        }

        let taps = store.tapFeedbackCount
        tapButton.title = taps > 0 ? "TAP · \(taps)" : "TAP 定速"

        startButton.title = metronome.running ? "停止节拍器" : "启动节拍器"
        startButton.symbolName = metronome.running ? "stop.fill" : "play.fill"
        startButton.isEnabled = store.enginePhase == .ready

        pulseSignatureLabel.stringValue = "\(signature.label) · \(signature.caption)"
        if metronome.subdivision {
            pulseCaptionLabel.stringValue = isCompound68 ? "含十六分细分" : "含八分细分"
        } else {
            pulseCaptionLabel.stringValue = isCompound68 ? "3 + 3 复合律动" : "每拍一次提示"
        }

        if isCompound68 {
            subdivisionToggle.setTitle(
                "十六分细分",
                detail: "在每两个八分拍之间加入较轻的十六分细分提示"
            )
        } else {
            subdivisionToggle.setTitle(
                "八分细分",
                detail: "在每两个主拍之间加入较轻的细分提示"
            )
        }

        signatureControl.select(metronome.signatureId)
        toneControl.select(metronome.toneId)
        volumeSlider.setValue(metronome.volume)
        subdivisionToggle.setOn(metronome.subdivision)
        accentToggle.setOn(metronome.accent)
        pulsesView.configure(
            pulses: signature.pulses,
            signatureId: metronome.signatureId,
            subdivision: metronome.subdivision,
            accent: metronome.accent
        )

        let state = store.metronomeTicker.state
        pendulum.update(
            swingIndex: state.swingIndex,
            swingFraction: state.swingFraction,
            running: metronome.running
        )
        pulsesView.update(
            activeIndex: metronome.running ? state.pulseIndex : nil,
            pulseFraction: state.pulseFraction
        )
    }
}

// MARK: - Status pill

final class MetronomeStatusPillView: NSView {
    var running = false {
        didSet {
            if running != oldValue {
                needsDisplay = true
                invalidateIntrinsicContentSize()
            }
        }
    }

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var text: String { running ? "正在运行" : "待机" }

    override var intrinsicContentSize: NSSize {
        let width = ceil(
            (text as NSString).size(withAttributes: [.font: Typography.sans(11, .semibold)]).width
        )
        return NSSize(width: width + 36, height: 30)
    }

    override func draw(_ dirtyRect: NSRect) {
        drawRoundedGradient(
            bounds.insetBy(dx: 0.5, dy: 0.5),
            radius: bounds.height / 2,
            colors: [
                NSColor.white.withAlphaComponent(0.05),
                NSColor.white.withAlphaComponent(0.05),
            ],
            border: running ? Palette.gold.withAlphaComponent(0.4) : NSColor.white.withAlphaComponent(0.09),
            borderWidth: 1
        )
        let dotRect = CGRect(x: 11, y: bounds.midY - 3, width: 6, height: 6)
        if running {
            drawGlowDot(in: dotRect, color: Palette.goldBright, glow: 0.65)
        } else {
            fillPath(CGPath(ellipseIn: dotRect, transform: nil), color: Palette.tertiary)
        }
        let color = running ? Palette.goldBright : Palette.secondary
        let attr = makeAttributedString(
            text,
            font: Typography.sans(11, .semibold),
            color: color,
            lineBreak: .byClipping
        )
        let size = attr.size()
        attr.draw(at: CGPoint(x: 24, y: (bounds.height - size.height) / 2))
    }
}

// MARK: - Interactive BPM dial

final class BpmDialView: NSView {
    var bpm = 104 {
        didSet {
            if bpm != oldValue {
                needsDisplay = true
                setAccessibilityValue("\(bpm) BPM")
            }
        }
    }

    var signatureLabel = "4/4" {
        didSet { if signatureLabel != oldValue { needsDisplay = true } }
    }

    var running = false {
        didSet { if running != oldValue { needsDisplay = true } }
    }

    var onChangeBpm: ((Int) -> Void)?
    var onResetBpm: (() -> Void)?

    private var dragStartY: CGFloat = 0
    private var dragStartBpm = 104
    private var isDragging = false
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("速度表盘")
        setAccessibilityHelp("上下拖动或滚轮调节 BPM，双击重置为 104")
        toolTip = "上下拖动或滚轮调节速度，双击重置为 104 BPM"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
        addCursorRect(bounds, cursor: .resizeUpDown)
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
        if event.clickCount == 2 {
            onResetBpm?()
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        dragStartY = point.y
        dragStartBpm = bpm
        isDragging = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        let point = convert(event.locationInWindow, from: nil)
        // Dragging upward (smaller y in flipped coords) increases BPM
        let deltaY = dragStartY - point.y
        let scale: CGFloat = event.modifierFlags.contains(.shift) ? 0.15 : 0.45
        let next = min(max(dragStartBpm + Int((deltaY * scale).rounded()), 40), 220)
        if next != bpm {
            onChangeBpm?(next)
        }
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY
        guard abs(delta) > 0.1 else { return }
        let step = event.hasPreciseScrollingDeltas ? Int((delta * 0.3).rounded()) : (delta > 0 ? 1 : -1)
        if step != 0 {
            onChangeBpm?(min(max(bpm + step, 40), 220))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let outerRadius = min(bounds.width, bounds.height) / 2 - 1
        let circleRect = CGRect(
            x: center.x - outerRadius,
            y: center.y - outerRadius,
            width: outerRadius * 2,
            height: outerRadius * 2
        )
        let space = CGColorSpaceCreateDeviceRGB()

        context.saveGState()
        context.addEllipse(in: circleRect)
        context.clip()
        if let gradient = CGGradient(
            colorsSpace: space,
            colors: [NSColor(hex: 0x27221C).cgColor, NSColor(hex: 0x111318).cgColor] as CFArray,
            locations: [0, 1]
        ) {
            let start = CGPoint(x: circleRect.minX + 56, y: circleRect.minY + 56)
            context.drawRadialGradient(
                gradient,
                startCenter: start,
                startRadius: 6,
                endCenter: start,
                endRadius: 210,
                options: [.drawsAfterEndLocation]
            )
        }
        context.restoreGState()

        context.saveGState()
        let ringStroke = isDragging
            ? Palette.gold.withAlphaComponent(0.55)
            : (isHovered ? Palette.gold.withAlphaComponent(0.28) : NSColor.white.withAlphaComponent(0.08))
        context.setStrokeColor(ringStroke.cgColor)
        context.setLineWidth(isDragging ? 1.5 : 1)
        context.strokeEllipse(in: circleRect.insetBy(dx: 0.75, dy: 0.75))
        context.restoreGState()

        let progress = min(max(Double(bpm - 40) / 180.0, 0), 1)

        let tickCount = 55
        let tickOuter = outerRadius - 20
        context.saveGState()
        for index in 0..<tickCount {
            let fraction = Double(index) / Double(tickCount - 1)
            let angle = (135.0 + 270.0 * fraction) * .pi / 180.0
            let major = index % 5 == 0
            let inner = tickOuter - (major ? 8 : 5)
            let start = CGPoint(
                x: center.x + CGFloat(cos(angle)) * inner,
                y: center.y + CGFloat(sin(angle)) * inner
            )
            let end = CGPoint(
                x: center.x + CGFloat(cos(angle)) * tickOuter,
                y: center.y + CGFloat(sin(angle)) * tickOuter
            )
            let lit = fraction <= progress
            let color: NSColor
            if lit {
                color = Palette.gold.withAlphaComponent(major ? 0.8 : 0.55)
            } else {
                color = NSColor.white.withAlphaComponent(major ? 0.16 : 0.09)
            }
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(major ? 1.4 : 0.9)
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
        }
        context.restoreGState()

        let arcRadius = outerRadius - 16
        let sweep = max(1.8, 270.0 * progress)
        let arc = arcPath(center: center, radius: arcRadius, startDegrees: 135, sweepDegrees: sweep)

        if running {
            context.saveGState()
            context.setShadow(offset: .zero, blur: 9, color: Palette.gold.withAlphaComponent(0.42).cgColor)
            context.addPath(arc)
            context.setStrokeColor(Palette.gold.cgColor)
            context.setLineWidth(6)
            context.setLineCap(.round)
            context.strokePath()
            context.restoreGState()
        }

        context.saveGState()
        context.addPath(arc)
        context.setLineWidth(6)
        context.setLineCap(.round)
        context.replacePathWithStrokedPath()
        context.clip()
        if let gradient = CGGradient(
            colorsSpace: space,
            colors: [
                Palette.goldDeep.cgColor,
                Palette.gold.cgColor,
                Palette.goldBright.cgColor,
            ] as CFArray,
            locations: [0, 0.55, 1]
        ) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: center.x - 80, y: center.y + 60),
                end: CGPoint(x: center.x + 80, y: center.y - 70),
                options: []
            )
        }
        context.restoreGState()

        drawCenteredText(
            classicalTempoName(for: bpm),
            font: Typography.sans(10, .semibold),
            color: Palette.gold,
            tracking: 0.6,
            at: CGPoint(x: center.x, y: center.y - 44)
        )
        drawCenteredText(
            "\(bpm)",
            font: Typography.serif(60, .medium),
            color: Palette.text,
            at: CGPoint(x: center.x, y: center.y - 1)
        )
        drawCenteredText(
            "BPM · \(signatureLabel)",
            font: Typography.sans(10.5, .semibold),
            color: Palette.secondary,
            at: CGPoint(x: center.x, y: center.y + 47)
        )
    }

    private func arcPath(
        center: CGPoint,
        radius: CGFloat,
        startDegrees: CGFloat,
        sweepDegrees: CGFloat
    ) -> CGPath {
        let path = CGMutablePath()
        let steps = max(2, Int(ceil(abs(sweepDegrees) / 3)))
        for step in 0...steps {
            let fraction = CGFloat(step) / CGFloat(steps)
            let angle = (startDegrees + sweepDegrees * fraction) * .pi / 180
            let point = CGPoint(
                x: center.x + cos(angle) * radius,
                y: center.y + sin(angle) * radius
            )
            if step == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}

// MARK: - Pendulum

final class PendulumView: NSView {
    private var swingIndex = 0
    private var swingFraction = 0.0
    private var running = false

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(swingIndex: Int, swingFraction: Double, running: Bool) {
        if self.swingIndex == swingIndex,
           abs(self.swingFraction - swingFraction) < 0.0001,
           self.running == running {
            return
        }
        self.swingIndex = swingIndex
        self.swingFraction = swingFraction
        self.running = running
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let pivot = CGPoint(x: bounds.midX, y: 18)
        let arcRadius = min(bounds.width * 0.40, 44)
        let space = CGColorSpaceCreateDeviceRGB()

        context.saveGState()
        let arc = CGMutablePath()
        for step in 0...16 {
            let angle = (64.0 + 52.0 * Double(step) / 16.0) * .pi / 180.0
            let point = CGPoint(
                x: pivot.x + CGFloat(cos(angle)) * arcRadius,
                y: pivot.y + CGFloat(sin(angle)) * arcRadius
            )
            if step == 0 {
                arc.move(to: point)
            } else {
                arc.addLine(to: point)
            }
        }
        context.addPath(arc)
        context.setStrokeColor(Palette.gold.withAlphaComponent(0.28).cgColor)
        context.setLineWidth(1)
        context.setLineCap(.round)
        context.setLineDash(phase: 0, lengths: [3, 4])
        context.strokePath()
        context.restoreGState()

        var radians = 0.0
        if running {
            let phase = (Double(swingIndex) + swingFraction) * .pi
            radians = sin(phase) * 24.0 * .pi / 180.0
        }
        let length = min(bounds.height - 32, 74)
        let bobCenter = CGPoint(
            x: pivot.x + CGFloat(sin(radians)) * length,
            y: pivot.y + CGFloat(cos(radians)) * length
        )

        context.saveGState()
        context.move(to: pivot)
        context.addLine(to: bobCenter)
        context.setLineWidth(2.4)
        context.setLineCap(.round)
        context.replacePathWithStrokedPath()
        context.clip()
        if let gradient = CGGradient(
            colorsSpace: space,
            colors: [Palette.goldBright.cgColor, Palette.goldDeep.cgColor] as CFArray,
            locations: [0, 1]
        ) {
            context.drawLinearGradient(
                gradient,
                start: pivot,
                end: bobCenter,
                options: []
            )
        }
        context.restoreGState()

        let bobRect = CGRect(
            x: bobCenter.x - 11,
            y: bobCenter.y - 11,
            width: 22,
            height: 22
        )
        context.saveGState()
        context.addEllipse(in: bobRect)
        context.clip()
        if let gradient = CGGradient(
            colorsSpace: space,
            colors: [
                NSColor(hex: 0xFFE8B8).cgColor,
                Palette.gold.cgColor,
                NSColor(hex: 0x8D5F2B).cgColor,
            ] as CFArray,
            locations: [0, 0.45, 1]
        ) {
            context.drawRadialGradient(
                gradient,
                startCenter: CGPoint(x: bobRect.midX - 4, y: bobRect.midY - 5),
                startRadius: 1,
                endCenter: CGPoint(x: bobRect.midX, y: bobRect.midY),
                endRadius: 17,
                options: [.drawsAfterEndLocation]
            )
        }
        context.restoreGState()
        context.saveGState()
        context.setStrokeColor(Palette.goldDeep.withAlphaComponent(0.8).cgColor)
        context.setLineWidth(1)
        context.strokeEllipse(in: bobRect)
        context.restoreGState()

        let pivotRect = CGRect(x: pivot.x - 7, y: pivot.y - 7, width: 14, height: 14)
        context.saveGState()
        context.addEllipse(in: pivotRect)
        context.clip()
        if let gradient = CGGradient(
            colorsSpace: space,
            colors: [NSColor(hex: 0x776D60).cgColor, NSColor(hex: 0x26211D).cgColor] as CFArray,
            locations: [0, 1]
        ) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: pivotRect.midX, y: pivotRect.minY),
                end: CGPoint(x: pivotRect.midX, y: pivotRect.maxY),
                options: []
            )
        }
        context.restoreGState()
        context.saveGState()
        context.setStrokeColor(Palette.gold.withAlphaComponent(0.72).cgColor)
        context.setLineWidth(1.2)
        context.strokeEllipse(in: pivotRect.insetBy(dx: 2, dy: 2))
        context.restoreGState()
    }
}

// MARK: - Beat dots

final class BeatDotsView: NSView {
    private var pulses = 4
    private var signatureId = 2
    private var activeIndex: Int?
    private var pulseFraction = 0.0
    private var subdivision = false
    private var accent = true

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var dotStep: CGFloat {
        subdivision ? 26 : 22
    }

    private var compoundGap: CGFloat {
        (signatureId == 3 && pulses == 6) ? 10 : 0
    }

    override var intrinsicContentSize: NSSize {
        let count = max(pulses, 1)
        let width = CGFloat(count) * dotStep + compoundGap + (subdivision ? 10 : 4)
        return NSSize(width: width, height: 24)
    }

    func configure(pulses: Int, signatureId: Int, subdivision: Bool, accent: Bool) {
        if self.pulses != pulses
            || self.signatureId != signatureId
            || self.subdivision != subdivision
            || self.accent != accent {
            self.pulses = pulses
            self.signatureId = signatureId
            self.subdivision = subdivision
            self.accent = accent
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    func update(activeIndex: Int?, pulseFraction: Double) {
        if self.activeIndex != activeIndex || abs(self.pulseFraction - pulseFraction) > 0.0001 {
            self.activeIndex = activeIndex
            self.pulseFraction = pulseFraction
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let centerY = bounds.midY
        let pulseCount = max(pulses, 1)
        let isCompound68 = signatureId == 3 && pulseCount == 6
        let step = dotStep
        var x: CGFloat = 10

        for index in 0..<pulseCount {
            if isCompound68 && index == 3 {
                x += compoundGap
            }
            let center = CGPoint(x: x, y: centerY)
            let isCurrentBeat = activeIndex == index
            let isMainHit = isCurrentBeat && (!subdivision || pulseFraction < 0.5)
            let isDownbeat = accent && index == 0
            let isSecondaryAccent = accent && isCompound68 && index == 3
            let radius: CGFloat = isDownbeat ? 6.2 : (isSecondaryAccent ? 5.3 : 4.6)

            let fillColor: NSColor
            if isMainHit {
                fillColor = isDownbeat ? Palette.goldBright : Palette.gold
            } else if isCurrentBeat {
                fillColor = Palette.gold.withAlphaComponent(0.45)
            } else if isSecondaryAccent {
                fillColor = NSColor.white.withAlphaComponent(0.18)
            } else {
                fillColor = NSColor.white.withAlphaComponent(0.11)
            }

            let dotRect = CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            fillPath(CGPath(ellipseIn: dotRect, transform: nil), color: fillColor)

            if isMainHit {
                let localFrac = subdivision ? (pulseFraction * 2.0) : pulseFraction
                let ringRadius = radius + 2.0 + CGFloat(localFrac) * 3.5
                let opacity = max(0, 1 - localFrac * 1.25)
                let ringRect = CGRect(
                    x: center.x - ringRadius,
                    y: center.y - ringRadius,
                    width: ringRadius * 2,
                    height: ringRadius * 2
                )
                strokePath(
                    CGPath(ellipseIn: ringRect, transform: nil),
                    color: Palette.gold.withAlphaComponent(0.55 * CGFloat(opacity)),
                    lineWidth: 1.1
                )
            }

            // Real animated off-beat subdivision dot between main beats
            if subdivision {
                let subX = x + step * 0.5
                let subActive = isCurrentBeat && pulseFraction >= 0.5
                let subRadius: CGFloat = subActive ? 3.2 : 2.3
                let subColor = subActive
                    ? Palette.goldBright
                    : Palette.gold.withAlphaComponent(0.28)
                let subRect = CGRect(
                    x: subX - subRadius,
                    y: centerY - subRadius,
                    width: subRadius * 2,
                    height: subRadius * 2
                )
                fillPath(CGPath(ellipseIn: subRect, transform: nil), color: subColor)
            }

            x += step
        }
    }
}
