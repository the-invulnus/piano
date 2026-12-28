import AppKit
import Combine
import NocturneCore

final class SettingsViewController: NSViewController {
    private let store: PianoStore
    private let gridScroll = GridScrollView()
    private let soundPanel: SoundSettingsPanel
    private let keyboardPanel: KeyboardSettingsPanel
    private let audioPanel: AudioSettingsPanel
    private let aboutPanel: AboutSettingsPanel

    init(store: PianoStore) {
        self.store = store
        self.soundPanel = SoundSettingsPanel(store: store)
        self.keyboardPanel = KeyboardSettingsPanel(store: store)
        self.audioPanel = AudioSettingsPanel(store: store)
        self.aboutPanel = AboutSettingsPanel(store: store)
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
        let heading = SectionHeadingView(
            eyebrow: "SETTINGS",
            title: "设置",
            detail: "声场、触键、显示、键盘范围与音频状态；所有偏好会自动保存在本机"
        )
        gridScroll.setItems(
            [soundPanel, keyboardPanel, audioPanel, aboutPanel],
            minItemWidth: 420,
            maxColumns: 2,
            spacing: 14
        )
        gridScroll.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)

        let stack = makeVStack([heading, gridScroll], spacing: 16)
        view.addSubview(stack)
        stack.pinEdges(
            to: view,
            insets: NSEdgeInsets(top: 28, left: 24, bottom: 8, right: 24)
        )
        NSLayoutConstraint.activate([
            heading.widthAnchor.constraint(equalTo: stack.widthAnchor),
            gridScroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            gridScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 200),
        ])
    }
}

// MARK: - Panel base

class SettingsPanel: PanelView {
    let contentStack: NSStackView

    init(eyebrow: String, title: String) {
        self.contentStack = makeVStack([], spacing: 12)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        cornerRadius = 12
        fillTop = Palette.surface.withAlphaComponent(0.84)
        fillBottom = Palette.surface.withAlphaComponent(0.84)
        borderColor = Palette.line.withAlphaComponent(0.72)

        let eyebrowLabel = makeLabel(
            eyebrow,
            font: Typography.sans(10, .semibold),
            color: Palette.gold,
            tracking: 1.8
        )
        let titleLabel = makeLabel(title, font: Typography.serif(19, .medium), color: Palette.text)
        let header = makeVStack([eyebrowLabel, titleLabel], spacing: 2)
        contentStack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        addSubview(contentStack)
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 17),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -17),
            contentStack.topAnchor.constraint(equalTo: topAnchor, constant: 17),
            contentStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -17),
        ])
        contentStack.setHuggingPriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func addSection(_ subview: NSView) {
        contentStack.addArrangedSubview(subview)
        subview.translatesAutoresizingMaskIntoConstraints = false
        subview.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }
}

private let percentFormatter: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }

// MARK: - Sound & Performance Display panel (balances Row 1 cleanly)

final class SoundSettingsPanel: SettingsPanel {
    private let store: PianoStore
    private let profileTiles: SoundProfileTilesView
    private let volumeSlider: LabeledSliderView
    private let velocitySlider: LabeledSliderView
    private let dynamicVelocityToggle: ToggleRowView
    private let hapticsToggle: ToggleRowView
    private let labelModeControl: SegmentedControlView
    private let hintsToggle: ToggleRowView
    private let resetButton = PillButton(
        title: "恢复默认设置",
        symbol: "arrow.counterclockwise",
        compact: true
    )
    private var cancellables = Set<AnyCancellable>()

    init(store: PianoStore) {
        self.store = store
        self.profileTiles = SoundProfileTilesView(selected: store.profile)
        self.volumeSlider = LabeledSliderView(
            title: "主音量",
            detail: "输出总线增益，不影响采样动态",
            min: 0,
            max: 1,
            initialValue: store.volume,
            formatter: percentFormatter
        )
        self.velocitySlider = LabeledSliderView(
            title: "触键基准力度",
            detail: "电脑键盘与鼠标触发的默认力度",
            min: 0.35,
            max: 1,
            initialValue: store.baseVelocity,
            formatter: percentFormatter
        )
        self.dynamicVelocityToggle = ToggleRowView(
            title: "触键动态力度",
            detail: "鼠标点击越靠近琴键前端力度越饱满，关闭则使用固定力度",
            isOn: store.dynamicVelocityEnabled
        )
        self.hapticsToggle = ToggleRowView(
            title: "触键反馈",
            detail: "在支持力度触控板的 Mac 上提供轻微触觉回应",
            isOn: store.hapticsEnabled
        )
        self.labelModeControl = SegmentedControlView(
            items: KeyLabelMode.allCases.map { .init($0.title) },
            style: .pill,
            selectedIndex: store.keyLabelMode.rawValue,
            label: "键面标注"
        )
        self.hintsToggle = ToggleRowView(
            title: "显示电脑键位",
            detail: "在映射到的白键与黑键上显示 QWERTY 键帽",
            isOn: store.showKeyboardHints
        )
        super.init(eyebrow: "SOUND & DISPLAY", title: "声音与演奏显示")

        profileTiles.heightAnchor.constraint(equalToConstant: 82).isActive = true
        addSection(profileTiles)
        addSection(DividerView())
        addSection(volumeSlider)
        addSection(velocitySlider)
        addSection(dynamicVelocityToggle)
        addSection(hapticsToggle)
        addSection(DividerView())

        let displayEyebrow = makeLabel(
            "显示与演奏",
            font: Typography.sans(11, .semibold),
            color: Palette.gold,
            tracking: 0.8
        )
        addSection(displayEyebrow)

        let labelModeTitle = makeLabel("键面标注", font: Typography.sans(12, .semibold), color: Palette.text)
        labelModeControl.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let labelModeRow = makeHStack([labelModeTitle, SpacerView(), labelModeControl], spacing: 10)
        addSection(labelModeRow)
        addSection(hintsToggle)

        let resetRow = makeHStack([SpacerView(), resetButton], spacing: 8)
        addSection(resetRow)

        profileTiles.onSelect = { [weak store] profile in
            store?.setProfile(profile)
        }
        volumeSlider.onChange = { [weak store] value in
            store?.setVolume(value)
        }
        velocitySlider.onChange = { [weak store] value in
            store?.setBaseVelocity(value)
        }
        dynamicVelocityToggle.onChange = { [weak store] value in
            store?.setDynamicVelocityEnabled(value)
        }
        hapticsToggle.onChange = { [weak store] value in
            store?.setHapticsEnabled(value)
        }
        labelModeControl.onChange = { [weak store] idx in
            if let mode = KeyLabelMode(rawValue: idx) {
                store?.setKeyLabelMode(mode)
            }
        }
        hintsToggle.onChange = { [weak store] value in
            store?.setShowKeyboardHints(value)
        }
        resetButton.onClick = { [weak store] in
            store?.resetAllSettings()
        }

        // Targeted Combine subscriptions (post-didSet via RunLoop.main)
        Publishers.CombineLatest4(
            store.$profile.removeDuplicates(),
            store.$volume.removeDuplicates(),
            store.$baseVelocity.removeDuplicates(),
            store.$dynamicVelocityEnabled.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.refresh() }
        .store(in: &cancellables)

        Publishers.CombineLatest3(
            store.$hapticsEnabled.removeDuplicates(),
            store.$keyLabelMode.removeDuplicates(),
            store.$showKeyboardHints.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.refresh() }
        .store(in: &cancellables)

        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func refresh() {
        profileTiles.selectedProfile = store.profile
        volumeSlider.setValue(store.volume)
        velocitySlider.setValue(store.baseVelocity)
        dynamicVelocityToggle.setOn(store.dynamicVelocityEnabled)
        hapticsToggle.setOn(store.hapticsEnabled)
        labelModeControl.select(store.keyLabelMode.rawValue)
        hintsToggle.setOn(store.showKeyboardHints)
    }
}

// MARK: - Keyboard panel

final class KeyboardSettingsPanel: SettingsPanel {
    private let store: PianoStore
    private let rangeLabel = makeLabel(
        "C3 – C6",
        font: Typography.serif(20, .medium),
        color: Palette.goldBright
    )
    private let visibleSlider: LabeledSliderView
    private let startSlider: LabeledSliderView
    private var cancellables = Set<AnyCancellable>()

    init(store: PianoStore) {
        self.store = store
        let visible = Int(store.keyboardVisibleWhiteKeys.rounded())
        self.visibleSlider = LabeledSliderView(
            title: "可见白键数",
            detail: "8 – 29 个白键，也可在音域条上拉边或双指缩放",
            min: Double(minVisibleWhiteKeys),
            max: Double(maxVisibleWhiteKeys),
            step: 1,
            initialValue: Double(visible),
            formatter: { "\(Int($0.rounded())) 白键" }
        )
        self.startSlider = LabeledSliderView(
            title: "音域起点",
            detail: "将视口平滑移动到低音区或高音区",
            min: 0,
            max: Double(max(0, keyboardWhiteKeyCount - visible)),
            step: 1,
            initialValue: Double(store.keyboardStartWhite.rounded()),
            formatter: { value in
                let start = min(max(Int(value.rounded()), 0), keyboardWhiteMidis.count - 1)
                return "起点 \(Music.plainNoteName(keyboardWhiteMidis[start]))"
            }
        )
        super.init(eyebrow: "KEYBOARD", title: "键盘与键位")

        let rangeTitle = makeLabel(
            "当前可见音域",
            font: Typography.sans(10.5, .semibold),
            color: Palette.tertiary
        )
        let rangeStack = makeVStack([rangeTitle, rangeLabel], spacing: 2)

        let minus = IconButton(symbol: "minus", label: "缩小琴键（⌘ -）", size: 30)
        minus.onClick = { [weak store] in store?.zoomKeyboard(by: 1 / 1.14) }
        let plus = IconButton(symbol: "plus", label: "放大琴键（⌘ =）", size: 30)
        plus.onClick = { [weak store] in store?.zoomKeyboard(by: 1.14) }
        let reset = IconButton(
            symbol: "arrow.counterclockwise",
            label: "恢复默认音域（⌘ 0）",
            size: 30
        )
        reset.onClick = { [weak store] in store?.resetKeyboardWindow() }
        let buttonRow = makeHStack([minus, plus, reset], spacing: 6)
        let rangeRow = makeHStack([rangeStack, SpacerView(), buttonRow], spacing: 8)

        addSection(rangeRow)
        addSection(visibleSlider)
        addSection(startSlider)
        addSection(DividerView())
        let quickReference = KeyboardQuickReferenceView(showHeader: false)
        addSection(quickReference)

        visibleSlider.onChange = { [weak store] value in
            guard let store else { return }
            store.setKeyboardWindow(
                KeyboardWindow(
                    startWhite: store.keyboardStartWhite,
                    visibleWhiteKeys: Float(value.rounded())
                )
            )
        }
        startSlider.onChange = { [weak store] value in
            guard let store else { return }
            store.setKeyboardWindow(
                KeyboardWindow(
                    startWhite: Float(value.rounded()),
                    visibleWhiteKeys: store.keyboardVisibleWhiteKeys
                )
            )
        }

        Publishers.CombineLatest(
            store.$keyboardStartWhite.removeDuplicates(),
            store.$keyboardVisibleWhiteKeys.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.refresh() }
        .store(in: &cancellables)
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func refresh() {
        let visible = Int(store.keyboardVisibleWhiteKeys.rounded())
        let maxStart = max(0, keyboardWhiteKeyCount - visible)
        rangeLabel.stringValue = keyboardRangeLabel(
            startWhite: store.keyboardStartWhite,
            visibleWhiteKeys: store.keyboardVisibleWhiteKeys
        )
        visibleSlider.setValue(Double(visible))
        startSlider.setRange(min: 0, max: Double(maxStart))
        startSlider.setValue(Double(Int(store.keyboardStartWhite.rounded())))
    }
}

// MARK: - Audio panel

final class AudioSettingsPanel: SettingsPanel {
    private let store: PianoStore
    private let statusDot = DotView(size: 8, glows: true)
    private let statusTitle = makeLabel("", font: Typography.sans(12, .semibold), color: Palette.text)
    private let statusMessage = makeLabel("", font: Typography.sans(10.5), color: Palette.secondary)
    private let retryButton = PillButton(title: "重试", compact: true)
    private let samplesValue = makeLabel("—", font: Typography.mono(10.5, .semibold), color: Palette.text, alignment: .right)
    private let sampleRateValue = makeLabel("—", font: Typography.mono(10.5, .semibold), color: Palette.text)
    private let bufferValue = makeLabel("—", font: Typography.mono(10.5, .semibold), color: Palette.text)
    private let backendValue = makeLabel("—", font: Typography.mono(10.5, .semibold), color: Palette.text)
    private var cancellables = Set<AnyCancellable>()

    init(store: PianoStore) {
        self.store = store
        super.init(eyebrow: "ENGINE", title: "音频引擎")

        let statusStack = makeVStack([statusTitle, statusMessage], spacing: 2)
        let statusRow = makeHStack([statusDot, statusStack, SpacerView(), retryButton], spacing: 10)
        retryButton.onClick = { [weak store] in
            store?.retryAudio()
        }
        addSection(statusRow)
        addSection(DividerView())

        addSection(makeStatRow("采样根音", samplesValue))
        addSection(makeStatRow("输出采样率", sampleRateValue))
        addSection(makeStatRow("音频缓冲区", bufferValue))
        addSection(makeStatRow("输出设备", backendValue))
        addSection(
            makeStatRow(
                "最大复音数",
                makeLabel("96 复音 · 立体声混响", font: Typography.mono(10.5, .semibold), color: Palette.text)
            )
        )

        let note = WrappingLabel(
            "所有钢琴采样、三段式松键阻尼与厅堂混响均在本地实时合成，无需网络连接即可低延迟演奏。",
            font: Typography.sans(10.5),
            color: Palette.tertiary,
            lineSpacing: 2.5
        )
        addSection(note)
        note.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        Publishers.CombineLatest3(
            store.$enginePhase.removeDuplicates(),
            store.$engineMessage.removeDuplicates(),
            store.$diagnostics.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.refresh() }
        .store(in: &cancellables)
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func makeStatRow(_ title: String, _ valueLabel: NSTextField) -> NSView {
        let titleLabel = makeLabel(title, font: Typography.sans(11, .medium), color: Palette.secondary)
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)
        valueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return makeHStack([titleLabel, SpacerView(), valueLabel], spacing: 8)
    }

    private func refresh() {
        let phase = store.enginePhase
        statusDot.color = phase.statusColor
        retryButton.isHidden = phase != .error
        switch phase {
        case .loading:
            statusTitle.stringValue = "正在加载音源"
        case .ready:
            statusTitle.stringValue = "音频引擎就绪"
        case .error:
            statusTitle.stringValue = "音频引擎不可用"
        }
        statusMessage.stringValue = store.engineMessage
        statusMessage.toolTip = store.engineMessage

        let diagnostics = store.diagnostics
        samplesValue.stringValue = diagnostics.samples > 0
            ? "\(diagnostics.samples) / 30 · A0–C8"
            : "—"
        sampleRateValue.stringValue = diagnostics.sampleRateLabel
        bufferValue.stringValue = diagnostics.bufferFrames > 0
            ? "\(diagnostics.bufferFrames) frames"
            : "系统自动"
        backendValue.stringValue = diagnostics.outputName
    }
}

// MARK: - About panel

final class AboutSettingsPanel: SettingsPanel {
    init(store: PianoStore) {
        super.init(eyebrow: "ABOUT", title: "关于 NOCTURNE")

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let mark = BrandMarkView(size: 38)
        let name = makeLabel("NOCTURNE", font: Typography.serif(18, .medium), color: Palette.text, tracking: 2.2)
        let tagline = makeLabel("夜曲钢琴 · macOS 原生应用", font: Typography.sans(10.5, .medium), color: Palette.secondary)
        let nameStack = makeVStack([name, tagline], spacing: 1)
        let versionBadge = BadgeView(
            text: "v\(version)",
            font: Typography.mono(10.5, .semibold),
            textColor: Palette.goldBright,
            fill: Palette.gold.withAlphaComponent(0.12),
            stroke: Palette.gold.withAlphaComponent(0.35),
            height: 24,
            hPadding: 9
        )
        let brandRow = makeHStack([mark, nameStack, SpacerView(), versionBadge], spacing: 11)
        addSection(brandRow)
        addSection(DividerView())

        let description = WrappingLabel(
            "以真实钢琴触键与自然余韵为核心的离线钢琴工作台。支持多指和弦、滑奏、三段式松键阻尼、标准三踏板、节拍器、\(store.songs.count) 首示范编配与全键盘音域导航。",
            font: Typography.sans(11),
            color: Palette.secondary,
            lineSpacing: 3
        )
        addSection(description)
        description.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        let licenseBox = PanelView()
        licenseBox.cornerRadius = 8
        licenseBox.fillTop = NSColor.white.withAlphaComponent(0.035)
        licenseBox.fillBottom = NSColor.white.withAlphaComponent(0.035)
        licenseBox.borderColor = NSColor.white.withAlphaComponent(0.065)
        let licenseTitle = makeLabel("音源与许可", font: Typography.sans(10.5, .semibold), color: Palette.gold)
        let licenseText = WrappingLabel(
            "Salamander Grand Piano V3 · 录制 Alexander Holm · Creative Commons Attribution 3.0 (CC BY 3.0)。应用仅离线使用根采样重采样与声场处理。",
            font: Typography.sans(10.5),
            color: Palette.tertiary,
            lineSpacing: 2.5
        )
        let licenseStack = makeVStack([licenseTitle, licenseText], spacing: 6)
        licenseBox.addSubview(licenseStack)
        licenseStack.pinEdges(
            to: licenseBox,
            insets: NSEdgeInsets(top: 11, left: 11, bottom: 11, right: 11)
        )
        licenseText.widthAnchor.constraint(equalTo: licenseStack.widthAnchor).isActive = true
        addSection(licenseBox)
        licenseBox.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
