import AppKit
import Combine
import NocturneCore

final class PerformanceRootView: FlippedView {
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let color = NSColor(hex: 0x3A2420).withAlphaComponent(0.22)
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray,
            locations: [0, 1]
        ) else { return }
        let center = CGPoint(x: bounds.midX, y: bounds.minY)
        context.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: max(720, bounds.width * 0.65),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
}

final class PerformanceViewController: NSViewController {
    private let store: PianoStore
    private let topBar: PerformanceTopBarView
    private let barsStack: NSStackView
    private let transport: SongTransportBarView
    private let navigator: KeyboardNavigatorView
    private let keyboard: PianoKeyboardView
    private let pedals: PedalsView
    private var cancellables = Set<AnyCancellable>()

    init(store: PianoStore) {
        self.store = store
        self.topBar = PerformanceTopBarView(store: store)
        self.transport = SongTransportBarView(store: store)
        self.navigator = KeyboardNavigatorView(store: store)
        self.keyboard = PianoKeyboardView(store: store)
        self.pedals = PedalsView(store: store)
        self.barsStack = makeVStack([transport, navigator], spacing: 7)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = PerformanceRootView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        for subview in [topBar, barsStack, keyboard, pedals] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }

        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            topBar.topAnchor.constraint(equalTo: view.topAnchor, constant: 28),
            topBar.heightAnchor.constraint(equalToConstant: 46),

            barsStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            barsStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            barsStack.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 7),

            transport.widthAnchor.constraint(equalTo: barsStack.widthAnchor),
            transport.heightAnchor.constraint(equalToConstant: 42),
            navigator.widthAnchor.constraint(equalTo: barsStack.widthAnchor),
            navigator.heightAnchor.constraint(equalToConstant: 46),

            keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            keyboard.topAnchor.constraint(equalTo: barsStack.bottomAnchor, constant: 8),
            keyboard.bottomAnchor.constraint(equalTo: pedals.topAnchor, constant: -8),

            pedals.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            pedals.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            pedals.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12),
            pedals.heightAnchor.constraint(equalToConstant: 58),
        ])

        store.$playingSong
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] hasSong in
                self?.transport.isHidden = !hasSong
            }
            .store(in: &cancellables)

        store.$section
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] section in
                if section != .play {
                    self?.topBar.dismissPopovers()
                }
            }
            .store(in: &cancellables)

        transport.isHidden = store.playingSong == nil
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        topBar.dismissPopovers()
    }
}

// MARK: - Top bar

private struct TopBarState: Equatable {
    var activeNotes: [Int]
    var velocity: Int
    var phase: EnginePhase
    var profile: SoundProfile
    var metronome: MetronomeSettings
    var softOn: Bool
    var sostenutoOn: Bool
    var sustainOn: Bool
}

final class PerformanceTopBarView: PanelView {
    private let store: PianoStore
    private let mainLabel = makeLabel(
        "NOCTURNE",
        font: Typography.serif(14, .medium),
        color: Palette.text,
        tracking: 2.4
    )
    private let statusLabel = makeLabel(
        "",
        font: Typography.sans(10.5, .medium),
        color: Palette.tertiary
    )
    private let softChip = BadgeView(
        text: "柔音",
        font: Typography.sans(10, .semibold),
        textColor: Palette.goldBright,
        fill: Palette.gold.withAlphaComponent(0.16),
        stroke: Palette.gold.withAlphaComponent(0.45),
        height: 22,
        hPadding: 7
    )
    private let sostenutoChip = BadgeView(
        text: "选择延音",
        font: Typography.sans(10, .semibold),
        textColor: Palette.goldBright,
        fill: Palette.gold.withAlphaComponent(0.16),
        stroke: Palette.gold.withAlphaComponent(0.45),
        height: 22,
        hPadding: 7
    )
    private let sustainChip = BadgeView(
        text: "延音",
        font: Typography.sans(10, .semibold),
        textColor: Palette.goldBright,
        fill: Palette.gold.withAlphaComponent(0.16),
        stroke: Palette.gold.withAlphaComponent(0.45),
        height: 22,
        hPadding: 7
    )
    private let soundButton: SoundPickerButton
    private let metronomePill: MetronomePillView
    private let helpButton = IconButton(symbol: "questionmark", label: "查看电脑键盘键位与演奏快捷键", size: 32)
    private var soundPopover: NSPopover?
    private var keyPopover: NSPopover?
    private var cancellables = Set<AnyCancellable>()
    private var lastState: TopBarState?

    override var isFlipped: Bool { true }

    init(store: PianoStore) {
        self.store = store
        self.soundButton = SoundPickerButton(profile: store.profile)
        self.metronomePill = MetronomePillView(store: store)
        super.init(frame: .zero)

        cornerRadius = 12
        fillTop = NSColor(hex: 0x0A0C0F).withAlphaComponent(0.76)
        fillBottom = NSColor(hex: 0x0A0C0F).withAlphaComponent(0.76)
        borderColor = NSColor.white.withAlphaComponent(0.075)

        let brand = BrandMarkView(size: 23)
        let textStack = makeVStack([mainLabel, statusLabel], spacing: 0)
        let pedalChipsStack = makeHStack([softChip, sostenutoChip, sustainChip], spacing: 5)
        let rightStack = makeHStack([pedalChipsStack, soundButton, metronomePill, helpButton], spacing: 8)

        addSubview(brand)
        addSubview(textStack)
        addSubview(rightStack)

        NSLayoutConstraint.activate([
            brand.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            brand.centerYAnchor.constraint(equalTo: centerYAnchor),

            textStack.leadingAnchor.constraint(equalTo: brand.trailingAnchor, constant: 9),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: rightStack.leadingAnchor, constant: -10),

            rightStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            rightStack.centerYAnchor.constraint(equalTo: centerYAnchor),

            soundButton.heightAnchor.constraint(equalToConstant: 32),
            metronomePill.widthAnchor.constraint(equalToConstant: 96),
            metronomePill.heightAnchor.constraint(equalToConstant: 32),
            helpButton.widthAnchor.constraint(equalToConstant: 32),
            helpButton.heightAnchor.constraint(equalToConstant: 32),
        ])

        soundButton.onClick = { [weak self] in
            self?.toggleSoundPopover()
        }
        helpButton.onClick = { [weak self] in
            self?.toggleKeyPopover()
        }

        // Targeted Combine subscriptions (RunLoop.main guarantees post-didSet reads)
        Publishers.CombineLatest4(
            store.$activeNotes.removeDuplicates(),
            store.$activeVelocity.removeDuplicates(),
            store.$enginePhase.removeDuplicates(),
            store.$profile.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.refreshUI() }
        .store(in: &cancellables)

        Publishers.CombineLatest4(
            store.$metronome.removeDuplicates(),
            store.$softOn.removeDuplicates(),
            store.$sostenutoOn.removeDuplicates(),
            store.$sustainOn.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.refreshUI() }
        .store(in: &cancellables)

        refreshUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func dismissPopovers() {
        if let soundPopover, soundPopover.isShown {
            soundPopover.performClose(nil)
        }
        if let keyPopover, keyPopover.isShown {
            keyPopover.performClose(nil)
        }
    }

    private func refreshUI() {
        let sortedNotes = store.activeNotes.sorted()
        let velocity = Int((store.activeVelocity * 100).rounded())
        let state = TopBarState(
            activeNotes: sortedNotes,
            velocity: velocity,
            phase: store.enginePhase,
            profile: store.profile,
            metronome: store.metronome,
            softOn: store.softOn,
            sostenutoOn: store.sostenutoOn,
            sustainOn: store.sustainOn
        )
        guard state != lastState else { return }
        lastState = state

        softChip.isHidden = !state.softOn
        sostenutoChip.isHidden = !state.sostenutoOn
        sustainChip.isHidden = !state.sustainOn

        if sortedNotes.isEmpty {
            updateLabel(
                mainLabel,
                text: "NOCTURNE",
                font: Typography.serif(14, .medium),
                color: Palette.text,
                tracking: 2.4
            )
            let status: String
            switch store.enginePhase {
            case .loading:
                status = "正在准备 Salamander 音源…"
            case .error:
                status = "音频输出不可用 · 打开设置重试"
            case .ready:
                status = "轻触琴键 · 松键后保留自然余韵"
            }
            updateLabel(
                statusLabel,
                text: status,
                font: Typography.sans(10.5, .medium),
                color: Palette.tertiary
            )
        } else if sortedNotes.count == 1, let midi = sortedNotes.first {
            updateLabel(
                mainLabel,
                text: "\(Music.noteName(midi)) · \(Music.solfege(midi))",
                font: Typography.serif(16, .medium),
                color: Palette.goldBright
            )
            updateLabel(
                statusLabel,
                text: "\(Music.plainNoteName(midi)) · 力度 \(velocity)% · 松键后自然收束",
                font: Typography.sans(10.5, .medium),
                color: Palette.tertiary
            )
        } else {
            let preview = sortedNotes.prefix(4).map { Music.noteName($0) }.joined(separator: " · ")
            let suffix = sortedNotes.count > 4 ? " +\(sortedNotes.count - 4)" : ""
            updateLabel(
                mainLabel,
                text: preview + suffix,
                font: Typography.serif(15.5, .medium),
                color: Palette.goldBright
            )
            updateLabel(
                statusLabel,
                text: "\(sortedNotes.count) 音和弦 · 力度 \(velocity)%",
                font: Typography.sans(10.5, .medium),
                color: Palette.tertiary
            )
        }
        soundButton.profile = store.profile
        metronomePill.refresh(store: store)
    }

    private func toggleSoundPopover() {
        if let soundPopover, soundPopover.isShown {
            soundPopover.performClose(nil)
            return
        }
        if let keyPopover, keyPopover.isShown {
            keyPopover.performClose(nil)
        }
        if soundPopover == nil {
            let controller = SoundQuickPanelViewController(store: store)
            let popover = NSPopover()
            popover.behavior = .transient
            popover.animates = true
            popover.contentViewController = controller
            popover.contentSize = controller.preferredContentSize
            soundPopover = popover
        }
        soundPopover?.show(relativeTo: soundButton.bounds, of: soundButton, preferredEdge: .maxY)
    }

    private func toggleKeyPopover() {
        if let keyPopover, keyPopover.isShown {
            keyPopover.performClose(nil)
            return
        }
        if let soundPopover, soundPopover.isShown {
            soundPopover.performClose(nil)
        }
        if keyPopover == nil {
            let controller = KeyboardQuickReferenceViewController(showHeader: true)
            let popover = NSPopover()
            popover.behavior = .transient
            popover.animates = true
            popover.contentViewController = controller
            popover.contentSize = controller.preferredContentSize
            keyPopover = popover
        }
        keyPopover?.show(relativeTo: helpButton.bounds, of: helpButton, preferredEdge: .maxY)
    }
}

// MARK: - Sound picker

final class SoundPickerButton: HoverControl {
    var profile: SoundProfile {
        didSet {
            guard profile != oldValue else { return }
            invalidateIntrinsicContentSize()
            needsDisplay = true
            setAccessibilityValue(profile.title)
        }
    }

    init(profile: SoundProfile) {
        self.profile = profile
        super.init(frame: .zero)
        setAccessibilityLabel("切换声场、主音量与触键力度")
        setAccessibilityValue(profile.title)
        toolTip = "切换声场、主音量与触键力度"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        let textWidth = ceil(
            (profile.title as NSString).size(withAttributes: [.font: Typography.sans(11, .semibold)]).width
        )
        return NSSize(width: max(88, textWidth + 44), height: 32)
    }

    override func draw(_ dirtyRect: NSRect) {
        let alpha: CGFloat = isPressed ? 0.13 : (isHovered ? 0.085 : 0.055)
        let borderAlpha: CGFloat = isHovered ? 0.14 : 0.09
        drawRoundedGradient(
            bounds.insetBy(dx: 0.5, dy: 0.5),
            radius: 8,
            colors: [NSColor.white.withAlphaComponent(alpha), NSColor.white.withAlphaComponent(alpha)],
            border: NSColor.white.withAlphaComponent(borderAlpha),
            borderWidth: 1
        )
        let dot = CGRect(x: 10, y: bounds.midY - 3, width: 6, height: 6)
        fillPath(CGPath(ellipseIn: dot, transform: nil), color: profile.dotColor)
        let attr = makeAttributedString(
            profile.title,
            font: Typography.sans(11, .semibold),
            color: Palette.text,
            lineBreak: .byClipping
        )
        let size = attr.size()
        attr.draw(at: CGPoint(x: 22, y: (bounds.height - size.height) / 2))
        drawSymbol(
            "chevron.down",
            pointSize: 7.5,
            weight: .bold,
            color: Palette.tertiary,
            in: CGRect(x: bounds.width - 19, y: bounds.midY - 5, width: 10, height: 10)
        )
    }
}

// MARK: - Metronome pill

final class MetronomePillView: NSView {
    private let store: PianoStore
    private let bpmButton = BpmPillButton()
    private let separator = NSView()
    private let playButton: IconButton
    private var running = false

    override var isFlipped: Bool { true }

    init(store: PianoStore) {
        self.store = store
        self.playButton = IconButton(
            symbol: "play.fill",
            label: "启动节拍器",
            size: 30,
            style: .plain
        )
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.10).cgColor
        addSubview(bpmButton)
        addSubview(separator)
        addSubview(playButton)

        bpmButton.onClick = { [weak store] in
            store?.navigate(to: .metronome)
        }
        playButton.onClick = { [weak store] in
            store?.toggleMetronome()
        }
        refresh(store: store)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        bpmButton.frame = CGRect(x: 0, y: 0, width: 63, height: bounds.height)
        separator.frame = CGRect(x: 64, y: (bounds.height - 18) / 2, width: 1, height: 18)
        playButton.frame = CGRect(x: 65, y: 1, width: 30, height: 30)
    }

    func refresh(store: PianoStore) {
        running = store.metronome.running
        bpmButton.bpm = store.metronome.bpm
        bpmButton.running = running
        playButton.symbolName = running ? "stop.fill" : "play.fill"
        playButton.isActive = running
        playButton.isEnabled = store.enginePhase == .ready
        playButton.setAccessibilityLabel(running ? "停止节拍器" : "启动节拍器")
        playButton.toolTip = running ? "停止节拍器（⇧⌘K）" : "启动节拍器（⇧⌘K）"
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let fill = running
            ? Palette.gold.withAlphaComponent(0.15)
            : NSColor.white.withAlphaComponent(0.055)
        let border = running
            ? Palette.gold.withAlphaComponent(0.58)
            : NSColor.white.withAlphaComponent(0.09)
        drawRoundedGradient(
            bounds.insetBy(dx: 0.5, dy: 0.5),
            radius: 8,
            colors: [fill, fill],
            border: border,
            borderWidth: 1
        )
    }
}

final class BpmPillButton: HoverControl {
    var bpm = 104 {
        didSet { needsDisplay = true }
    }

    var running = false {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityLabel("节拍器速度")
        toolTip = "打开节拍器"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered || isPressed {
            drawRoundedFill(
                bounds.insetBy(dx: 3, dy: 3),
                radius: 6,
                color: NSColor.white.withAlphaComponent(isPressed ? 0.10 : 0.055)
            )
        }
        drawSymbol(
            "timer",
            pointSize: 12,
            weight: .semibold,
            color: running ? Palette.goldBright : Palette.gold,
            in: CGRect(x: 10, y: bounds.midY - 6.5, width: 13, height: 13)
        )
        let color = running ? Palette.goldBright : Palette.text
        let attr = makeAttributedString(
            "\(bpm)",
            font: Typography.mono(10.5, .semibold),
            color: color,
            lineBreak: .byClipping
        )
        let size = attr.size()
        attr.draw(at: CGPoint(x: 27, y: (bounds.height - size.height) / 2))
    }
}

// MARK: - Song transport bar

final class SongTransportBarView: PanelView {
    private let store: PianoStore
    private let dot = DotView(size: 6, glows: true)
    private let titleLabel = makeLabel("", font: Typography.serif(13.5, .medium), color: Palette.text)
    private let subtitleLabel = makeLabel("", font: Typography.sans(10, .medium), color: Palette.secondary)
    private let pauseButton = IconButton(symbol: "pause.fill", label: "暂停 / 继续", size: 28)
    private let progressView = ProgressBarView()
    private let clockLabel = makeLabel(
        "00:00 / 00:00",
        font: Typography.mono(10, .semibold),
        color: Palette.goldBright,
        alignment: .right
    )
    private let speedButton: PillButton
    private let loopButton = IconButton(symbol: "repeat", label: "循环播放", size: 28)
    private let stopButton: PillButton
    private var cancellables = Set<AnyCancellable>()
    private var lastSongID: String?

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    init(store: PianoStore) {
        self.store = store
        self.speedButton = PillButton(
            title: "1.0×",
            prominent: false,
            compact: true,
            minWidth: 48
        )
        self.stopButton = PillButton(
            title: "停止",
            symbol: "stop.fill",
            prominent: false,
            compact: true
        )
        super.init(frame: .zero)
        cornerRadius = 10
        fillTop = NSColor(hex: 0x1B1510).withAlphaComponent(0.92)
        fillBottom = NSColor(hex: 0x16120E).withAlphaComponent(0.92)
        borderColor = Palette.gold.withAlphaComponent(0.5)

        dot.color = Palette.songBlueBright
        let textStack = makeVStack([titleLabel, subtitleLabel], spacing: 0)
        clockLabel.setContentHuggingPriority(.required, for: .horizontal)
        clockLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        progressView.fillColors = [Palette.songBlue, Palette.songBlueBright]
        progressView.onSeek = { [weak store] fraction in
            store?.seekSong(to: fraction)
        }
        pauseButton.onClick = { [weak store] in
            store?.toggleSongPause()
        }
        speedButton.toolTip = "切换播放倍速（0.5× / 0.75× / 1.0× / 1.25×）"
        speedButton.onClick = { [weak store] in
            store?.cycleSongSpeed()
        }
        loopButton.onClick = { [weak store] in
            store?.toggleSongLoop()
        }
        stopButton.onClick = { [weak store] in
            store?.stopSong()
        }

        let row = makeHStack(
            [
                dot,
                textStack,
                SpacerView(),
                pauseButton,
                progressView,
                clockLabel,
                speedButton,
                loopButton,
                stopButton,
            ],
            spacing: 8
        )
        addSubview(row)
        row.pinEdges(to: self, insets: NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 10))

        let progressWidth = progressView.widthAnchor.constraint(equalToConstant: 190)
        progressWidth.priority = .init(750)
        NSLayoutConstraint.activate([
            progressView.widthAnchor.constraint(greaterThanOrEqualToConstant: 100),
            progressWidth,
            progressView.heightAnchor.constraint(equalToConstant: 16),
            clockLabel.widthAnchor.constraint(equalToConstant: 82),
        ])

        Publishers.CombineLatest4(
            store.$playingSong.removeDuplicates(),
            store.$songPaused.removeDuplicates(),
            store.$songSpeed.removeDuplicates(),
            store.$songLoopEnabled.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.refresh() }
        .store(in: &cancellables)

        store.$songProgress
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshProgress() }
            .store(in: &cancellables)

        refresh()
    }

    func refresh() {
        guard let song = store.playingSong else { return }
        if lastSongID != song.id {
            lastSongID = song.id
            updateLabel(titleLabel, text: song.title, font: Typography.serif(13.5, .medium), color: Palette.text)
            updateLabel(
                subtitleLabel,
                text: "\(song.composer) · \(song.bpm) BPM",
                font: Typography.sans(10, .medium),
                color: Palette.secondary
            )
        }
        pauseButton.symbolName = store.songPaused ? "play.fill" : "pause.fill"
        pauseButton.isActive = store.songPaused
        pauseButton.setAccessibilityLabel(store.songPaused ? "继续播放" : "暂停播放")
        pauseButton.toolTip = store.songPaused ? "继续播放" : "暂停播放"

        let speedText = store.songSpeed == floor(store.songSpeed)
            ? String(format: "%.1f×", store.songSpeed)
            : String(format: "%g×", store.songSpeed)
        speedButton.title = speedText
        loopButton.isActive = store.songLoopEnabled
        loopButton.toolTip = store.songLoopEnabled ? "循环播放：已开启" : "循环播放：已关闭"
        refreshProgress()
    }

    private func refreshProgress() {
        guard let song = store.playingSong else { return }
        let totalMs = song.durationSeconds * 1000.0 / max(store.songSpeed, 0.25)
        let elapsedMs = totalMs * min(max(store.songProgress, 0), 1)
        progressView.progress = store.songProgress
        clockLabel.stringValue = "\(Music.formatClock(elapsedMs)) / \(Music.formatClock(totalMs))"
    }
}
