import AppKit
import Combine
import NocturneCore

final class SongsViewController: NSViewController {
    private let store: PianoStore
    private var cancellables = Set<AnyCancellable>()
    private let errorPanel = PanelView()
    private let errorLabel = makeLabel(
        "",
        font: Typography.sans(11),
        color: Palette.secondary,
        lines: 0
    )
    private let gridScroll = GridScrollView()
    private let countBadge = BadgeView(
        text: "0 首内置曲目",
        font: Typography.sans(11, .semibold),
        textColor: Palette.secondary,
        height: 30,
        hPadding: 11
    )
    private var cards: [SongCardView] = []

    init(store: PianoStore) {
        self.store = store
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
            eyebrow: "SONGBOOK",
            title: "示范曲库",
            detail: "\(store.songs.count) 首离线编配练习曲；可原地试听或前往演奏台跟随琴键高亮"
        )
        let headerRow = makeHStack([heading, SpacerView(), countBadge], spacing: 12, alignment: .top)

        errorPanel.cornerRadius = 10
        errorPanel.fillTop = Palette.surface.withAlphaComponent(0.84)
        errorPanel.fillBottom = Palette.surface.withAlphaComponent(0.84)
        errorPanel.borderColor = Palette.line.withAlphaComponent(0.72)
        let warning = SymbolBadgeView(symbol: "exclamationmark.triangle", color: Palette.goldBright, size: 18)
        let errorRow = makeHStack([warning, errorLabel], spacing: 10)
        errorPanel.addSubview(errorRow)
        errorRow.pinEdges(to: errorPanel, insets: NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))

        cards = store.songs.map { SongCardView(song: $0, store: store) }
        gridScroll.setItems(cards, minItemWidth: 330, maxColumns: 3, spacing: 14)
        gridScroll.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)

        let stack = makeVStack([headerRow, errorPanel, gridScroll], spacing: 14)
        view.addSubview(stack)
        stack.pinEdges(
            to: view,
            insets: NSEdgeInsets(top: 28, left: 24, bottom: 8, right: 24)
        )
        NSLayoutConstraint.activate([
            headerRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            errorPanel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            errorRow.widthAnchor.constraint(equalTo: errorPanel.widthAnchor, constant: -28),
            gridScroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            gridScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 180),
            errorLabel.widthAnchor.constraint(equalTo: errorRow.widthAnchor, constant: -28),
        ])

        countBadge.update(
            text: "\(store.songs.count) 首内置曲目",
            font: Typography.sans(11, .semibold),
            color: Palette.secondary
        )
        refreshError()

        store.$songLoadError
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshError() }
            .store(in: &cancellables)
    }

    private func refreshError() {
        if let error = store.songLoadError {
            errorLabel.stringValue = "无法读取曲库：\(error)"
            errorPanel.isHidden = false
        } else {
            errorPanel.isHidden = true
        }
    }
}

final class SongCardView: PanelView {
    let song: Song
    private let store: PianoStore
    private let accent: NSColor
    private let rollView: SongRollPreviewView
    private let previewButton: PillButton
    private let stageButton: IconButton
    private let progressView = ProgressBarView()
    private let percentLabel: NSTextField
    private let progressRow = NSView()
    private var cancellables = Set<AnyCancellable>()
    private var hovering = false
    private var trackingArea: NSTrackingArea?
    private var isPlaying = false

    init(song: Song, store: PianoStore) {
        self.song = song
        self.store = store
        self.accent = song.accentColor
        self.rollView = SongRollPreviewView(song: song, accent: song.accentColor)
        self.previewButton = PillButton(
            title: "原地试听",
            symbol: "play.fill",
            prominent: true,
            compact: true,
            minWidth: 84
        )
        self.stageButton = IconButton(
            symbol: "pianokeys",
            label: "前往演奏台播放",
            size: 28
        )
        self.percentLabel = makeLabel(
            "0%",
            font: Typography.mono(10, .semibold),
            color: song.accentColor,
            alignment: .right
        )
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        cornerRadius = 12
        fillTop = NSColor(hex: 0x15181E)
        fillBottom = NSColor(hex: 0x101218)
        borderColor = NSColor.white.withAlphaComponent(0.08)

        let subtitle = makeLabel(
            song.subtitle,
            font: Typography.sans(10.5, .semibold),
            color: accent,
            tracking: 0.7
        )
        let title = makeLabel(song.title, font: Typography.serif(26, .medium), color: Palette.text)
        let composer = makeLabel(song.composer, font: Typography.sans(11, .medium), color: Palette.secondary)
        let titleStack = makeVStack([subtitle, title, composer], spacing: 3)

        let difficultyBadge = BadgeView(
            text: song.difficulty,
            font: Typography.sans(10, .semibold),
            textColor: accent,
            fill: accent.withAlphaComponent(0.12),
            stroke: accent.withAlphaComponent(0.35),
            height: 22,
            hPadding: 8
        )
        let era = makeLabel(song.era, font: Typography.sans(10, .medium), color: Palette.tertiary, alignment: .right)
        let rightStack = makeVStack([difficultyBadge, era], spacing: 5, alignment: .trailing)
        let headerRow = makeHStack([titleStack, SpacerView(), rightStack], spacing: 8, alignment: .top)

        rollView.translatesAutoresizingMaskIntoConstraints = false

        let actionRow = makeHStack([stageButton, previewButton], spacing: 6)
        let metricRow = makeHStack(
            [
                Self.metric("BPM", "\(song.bpm)"),
                Self.metric("时长", song.durationLabel),
                Self.metric("音域", song.noteRangeLabel),
                SpacerView(),
                actionRow,
            ],
            spacing: 11
        )

        progressRow.translatesAutoresizingMaskIntoConstraints = false
        progressView.fillColors = [accent, accent]
        progressView.trackColor = NSColor.white.withAlphaComponent(0.08)
        progressView.onSeek = { [weak self] fraction in
            guard let self, self.store.playingSong?.id == self.song.id else { return }
            self.store.seekSong(to: fraction)
        }
        percentLabel.setContentHuggingPriority(.required, for: .horizontal)
        percentLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        progressRow.addSubview(progressView)
        progressRow.addSubview(percentLabel)
        NSLayoutConstraint.activate([
            progressView.leadingAnchor.constraint(equalTo: progressRow.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: percentLabel.leadingAnchor, constant: -8),
            progressView.centerYAnchor.constraint(equalTo: progressRow.centerYAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 12),

            percentLabel.trailingAnchor.constraint(equalTo: progressRow.trailingAnchor),
            percentLabel.centerYAnchor.constraint(equalTo: progressRow.centerYAnchor),
            percentLabel.widthAnchor.constraint(equalToConstant: 36),
        ])

        let contentStack = makeVStack([headerRow, rollView, metricRow, progressRow], spacing: 11)
        addSubview(contentStack)
        contentStack.pinEdges(to: self, insets: NSEdgeInsets(top: 15, left: 15, bottom: 15, right: 15))
        NSLayoutConstraint.activate([
            headerRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            rollView.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            rollView.heightAnchor.constraint(equalToConstant: 76),
            metricRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            progressRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            progressRow.heightAnchor.constraint(equalToConstant: 14),
        ])

        previewButton.onClick = { [weak self] in
            guard let self else { return }
            self.store.toggleSong(self.song, navigateToPlay: false)
        }
        stageButton.onClick = { [weak self] in
            guard let self else { return }
            self.store.startSong(self.song, navigateToPlay: true)
        }

        // Targeted Combine subscriptions (post-didSet via RunLoop.main)
        Publishers.CombineLatest(
            store.$playingSong.map { $0?.id }.removeDuplicates(),
            store.$enginePhase.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.refresh() }
        .store(in: &cancellables)

        store.$songProgress
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] progress in
                guard let self, self.isPlaying else { return }
                self.rollView.progress = progress
                self.progressView.progress = progress
                self.percentLabel.stringValue = "\(Int((progress * 100).rounded()))%"
            }
            .store(in: &cancellables)

        refresh()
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
        if store.enginePhase == .ready {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        refresh()
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        guard store.enginePhase == .ready else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        // Ignore clicks handled by sub-controls
        if let hit = hitTest(convert(point, to: superview)),
           hit === previewButton || hit === stageButton || hit === progressView {
            return
        }
        store.toggleSong(song, navigateToPlay: false)
    }

    private static func metric(_ title: String, _ value: String) -> NSView {
        let titleLabel = makeLabel(
            title,
            font: Typography.sans(10, .semibold),
            color: Palette.tertiary,
            tracking: 0.4
        )
        let valueLabel = makeLabel(value, font: Typography.mono(10.5, .semibold), color: Palette.secondary)
        return makeVStack([titleLabel, valueLabel], spacing: 1)
    }

    private func refresh() {
        let playing = store.playingSong?.id == song.id
        let ready = store.enginePhase == .ready
        let playingChanged = isPlaying != playing
        isPlaying = playing

        let top = playing ? NSColor(hex: 0x201B16) : NSColor(hex: 0x15181E)
        let bottom = NSColor(hex: 0x101218)
        let border: NSColor
        let borderWidth: CGFloat
        if playing {
            border = accent.withAlphaComponent(0.70)
            borderWidth = 1.3
        } else {
            border = NSColor.white.withAlphaComponent(hovering ? 0.16 : 0.08)
            borderWidth = 1
        }
        applyStyle(
            fillTop: top,
            fillBottom: bottom,
            border: border,
            borderWidth: borderWidth
        )

        previewButton.title = playing ? "停止试听" : "原地试听"
        previewButton.symbolName = playing ? "stop.fill" : "play.fill"
        previewButton.prominent = !playing
        previewButton.isEnabled = ready
        stageButton.isEnabled = ready
        stageButton.isActive = playing

        // Hide progress row completely when idle so there's zero permanent 24pt dead whitespace
        progressRow.isHidden = !playing
        rollView.progress = playing ? store.songProgress : nil
        progressView.progress = store.songProgress
        percentLabel.stringValue = "\(Int((store.songProgress * 100).rounded()))%"

        if playingChanged {
            superview?.needsLayout = true
        }
    }
}

final class SongRollPreviewView: NSView {
    private let song: Song
    private let accent: NSColor
    var progress: Double? {
        didSet {
            if progress != oldValue {
                needsDisplay = true
            }
        }
    }

    override var isFlipped: Bool { true }

    init(song: Song, accent: NSColor) {
        self.song = song
        self.accent = accent
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, bounds.width > 12, bounds.height > 10 else {
            return
        }
        let rect = bounds
        let radius: CGFloat = 7
        let clip = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.saveGState()
        context.addPath(clip)
        context.clip()

        drawRoundedGradient(
            rect,
            radius: radius,
            colors: [NSColor(hex: 0x0B0D11), NSColor(hex: 0x12141A)]
        )

        // Inset internal grid & notes by horizontal: 6, vertical: 4 so nothing clips at corners
        let plotRect = rect.insetBy(dx: 6, dy: 4)
        let beats = max(song.totalBeats, 1)
        let beatsPerBar = Double(max(song.beatsPerBar, 1))
        let barCount = Int(ceil(beats / beatsPerBar))
        for bar in 0...barCount {
            let x = plotRect.minX + CGFloat(min(Double(bar) * beatsPerBar / beats, 1)) * plotRect.width
            context.move(to: CGPoint(x: x, y: plotRect.minY))
            context.addLine(to: CGPoint(x: x, y: plotRect.maxY))
            context.setStrokeColor(
                NSColor.white.withAlphaComponent(bar % 4 == 0 ? 0.095 : 0.045).cgColor
            )
            context.setLineWidth(0.7)
            context.strokePath()
        }

        let midis = song.notes.map(\.midi)
        let minMidi = midis.min() ?? keyboardLowestMidi
        let maxMidi = midis.max() ?? keyboardHighestMidi
        let span = max(12, maxMidi - minMidi + 4)
        let noteHeight = max(1.8, min(4.2, plotRect.height / CGFloat(span) * 0.72))

        for note in song.notes {
            let x = plotRect.minX + CGFloat(note.beat / beats) * plotRect.width
            let width = max(1.8, CGFloat(max(note.duration, 0.08) / beats) * plotRect.width)
            let normalized = CGFloat(maxMidi - note.midi + 2) / CGFloat(span)
            let y = plotRect.minY + min(max(normalized * plotRect.height, 0), plotRect.height - noteHeight)
            let barRect = CGRect(
                x: x,
                y: y,
                width: min(width, plotRect.maxX - x),
                height: noteHeight
            )
            guard barRect.width > 0.2 else { continue }
            let velocity = Double(note.effectiveVelocity)
            drawRoundedFill(
                barRect,
                radius: noteHeight * 0.5,
                color: accent.withAlphaComponent(0.32 + velocity * 0.62)
            )
        }

        if let progress {
            let clamped = CGFloat(min(max(progress, 0), 1))
            let progressX = plotRect.minX + clamped * plotRect.width
            context.setStrokeColor(Palette.goldBright.cgColor)
            context.setLineWidth(1.25)
            context.move(to: CGPoint(x: progressX, y: plotRect.minY))
            context.addLine(to: CGPoint(x: progressX, y: plotRect.maxY))
            context.strokePath()
            drawRoundedFill(
                CGRect(x: plotRect.minX, y: rect.height - 2.5, width: max(0, progressX - plotRect.minX), height: 2),
                radius: 1,
                color: accent.withAlphaComponent(0.8)
            )
        }

        context.restoreGState()
        drawRoundedStroke(
            rect.insetBy(dx: 0.5, dy: 0.5),
            radius: radius - 0.5,
            color: NSColor.white.withAlphaComponent(0.07),
            lineWidth: 1
        )
    }
}
