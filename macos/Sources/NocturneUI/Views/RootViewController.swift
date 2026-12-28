import AppKit
import Combine
import NocturneCore

final class BackdropView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let space = CGColorSpaceCreateDeviceRGB()
        let baseColors = [
            NSColor(hex: 0x101218).cgColor,
            Palette.ink.cgColor,
            NSColor(hex: 0x090A0D).cgColor,
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: space, colors: baseColors, locations: [0, 0.55, 1]) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: bounds.minX, y: bounds.minY),
                end: CGPoint(x: bounds.maxX, y: bounds.maxY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        drawRadialGlow(
            center: CGPoint(x: bounds.maxX, y: bounds.minY),
            startRadius: 20,
            endRadius: 560,
            color: NSColor(hex: 0x7A452B).withAlphaComponent(0.16)
        )
        drawRadialGlow(
            center: CGPoint(x: bounds.minX, y: bounds.maxY),
            startRadius: 30,
            endRadius: 620,
            color: NSColor(hex: 0x431C26).withAlphaComponent(0.18)
        )
    }

    private func drawRadialGlow(
        center: CGPoint,
        startRadius: CGFloat,
        endRadius: CGFloat,
        color: NSColor
    ) {
        guard let context = NSGraphicsContext.current?.cgContext,
              let gradient = CGGradient(
                  colorsSpace: CGColorSpaceCreateDeviceRGB(),
                  colors: [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray,
                  locations: [0, 1]
              ) else { return }
        context.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: startRadius,
            endCenter: center,
            endRadius: endRadius,
            options: []
        )
    }
}

final class RootViewController: NSViewController {
    let store: PianoStore

    private let sidebar = SidebarView()
    private var sidebarWidthConstraint: NSLayoutConstraint?
    private let separator = NSView()
    private let contentContainer = FlippedView()
    private let errorToast = EngineErrorToastView()
    private var controllers: [AppSection: NSViewController] = [:]
    private weak var currentController: NSViewController?
    private var cancellables = Set<AnyCancellable>()

    private let expandedSidebarWidth: CGFloat = 190
    private let collapsedSidebarWidth: CGFloat = 62

    init(store: PianoStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = BackdropView(frame: NSRect(x: 0, y: 0, width: 1260, height: 780))
        view.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        view.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildLayout()
        bind()
        show(section: store.section, animated: false)
        applySidebarCollapsed(store.sidebarCollapsed, animated: false)
        refreshErrorToast()
    }

    private func buildLayout() {
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        separator.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        errorToast.translatesAutoresizingMaskIntoConstraints = false

        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.065).cgColor

        view.addSubview(sidebar)
        view.addSubview(separator)
        view.addSubview(contentContainer)
        view.addSubview(errorToast)

        let widthConstraint = sidebar.widthAnchor.constraint(
            equalToConstant: store.sidebarCollapsed ? collapsedSidebarWidth : expandedSidebarWidth
        )
        sidebarWidthConstraint = widthConstraint

        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: view.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            widthConstraint,

            separator.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            separator.topAnchor.constraint(equalTo: view.topAnchor),
            separator.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            separator.widthAnchor.constraint(equalToConstant: 1),

            contentContainer.leadingAnchor.constraint(equalTo: separator.trailingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentContainer.topAnchor.constraint(equalTo: view.topAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            errorToast.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            errorToast.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -18),
            errorToast.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
        ])
    }

    private func bind() {
        sidebar.configure(store: store)

        store.$section
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] section in
                self?.show(section: section, animated: self?.view.window != nil)
                self?.sidebar.refresh()
            }
            .store(in: &cancellables)

        store.$sidebarCollapsed
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] collapsed in
                self?.applySidebarCollapsed(collapsed, animated: self?.view.window != nil)
            }
            .store(in: &cancellables)

        Publishers.CombineLatest3(
            store.$enginePhase.removeDuplicates(),
            store.$engineMessage.removeDuplicates(),
            store.$diagnostics.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.sidebar.refresh()
            self?.refreshErrorToast()
        }
        .store(in: &cancellables)

        Publishers.CombineLatest(
            store.$playingSong.map { $0?.id }.removeDuplicates(),
            store.$metronome.map(\.running).removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.sidebar.refresh()
        }
        .store(in: &cancellables)
    }

    private func applySidebarCollapsed(_ collapsed: Bool, animated: Bool) {
        let targetWidth = collapsed ? collapsedSidebarWidth : expandedSidebarWidth
        sidebar.setCollapsed(collapsed)
        guard let sidebarWidthConstraint else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                context.allowsImplicitAnimation = true
                sidebarWidthConstraint.animator().constant = targetWidth
                view.layoutSubtreeIfNeeded()
            }
        } else {
            sidebarWidthConstraint.constant = targetWidth
            view.needsLayout = true
        }
    }

    private func controller(for section: AppSection) -> NSViewController {
        if let existing = controllers[section] {
            return existing
        }
        let controller: NSViewController
        switch section {
        case .play:
            controller = PerformanceViewController(store: store)
        case .metronome:
            controller = MetronomeViewController(store: store)
        case .songs:
            controller = SongsViewController(store: store)
        case .settings:
            controller = SettingsViewController(store: store)
        }
        addChild(controller)
        controllers[section] = controller
        return controller
    }

    private func show(section: AppSection, animated: Bool) {
        let next = controller(for: section)
        if currentController === next {
            return
        }

        let previous = currentController
        let nextView = next.view
        if nextView.superview != nil {
            nextView.removeFromSuperview()
        }
        nextView.wantsLayer = true
        nextView.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(nextView)
        NSLayoutConstraint.activate([
            nextView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            nextView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            nextView.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            nextView.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
        ])
        currentController = next

        let oldView = previous?.view
        if animated, let oldView, oldView !== nextView {
            oldView.wantsLayer = true
            nextView.alphaValue = 0
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                oldView.animator().alphaValue = 0
                nextView.animator().alphaValue = 1
            }, completionHandler: {
                Task { @MainActor in
                    let activeView = self.currentController?.view
                    for subview in self.contentContainer.subviews where subview !== activeView {
                        subview.removeFromSuperview()
                    }
                    activeView?.alphaValue = 1
                }
            })
        } else {
            for subview in contentContainer.subviews where subview !== nextView {
                subview.removeFromSuperview()
            }
            nextView.alphaValue = 1
        }
    }

    private func refreshErrorToast() {
        errorToast.refresh(store: store)
        errorToast.isHidden = store.enginePhase != .error
    }
}

// MARK: - Sidebar

final class SidebarView: NSView {
    private weak var store: PianoStore?
    private var items: [SidebarItemView] = []
    private let brandMark = BrandMarkView(size: 30)
    private let brandText = makeVStack([], spacing: 1)
    private let collapseButton = IconButton(
        symbol: "sidebar.left",
        label: "收起 / 展开侧边栏（⌘⌥S）",
        size: 26,
        style: .plain
    )
    private let sectionTitle = makeLabel("工作区", font: Typography.sans(10, .semibold), color: Palette.tertiary, tracking: 1.6)
    private let statusView = EngineStatusView()
    private let credits = makeVStack([], spacing: 2)
    private var isCollapsed = false
    private var collapseExpandedConstraints: [NSLayoutConstraint] = []
    private var collapseCompactConstraints: [NSLayoutConstraint] = []

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        build()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let colors = [
            NSColor(hex: 0x0A0C10).withAlphaComponent(0.92).cgColor,
            NSColor(hex: 0x07090B).withAlphaComponent(0.92).cgColor,
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: bounds.midX, y: bounds.minY),
                end: CGPoint(x: bounds.midX, y: bounds.maxY),
                options: []
            )
        }
    }

    private func build() {
        let name = makeLabel("NOCTURNE", font: Typography.serif(15, .medium), color: Palette.text, tracking: 2.0)
        let sub = makeLabel("夜曲钢琴 · macOS", font: Typography.sans(10, .medium), color: Palette.tertiary)
        brandText.addArrangedSubview(name)
        brandText.addArrangedSubview(sub)

        let brandRow = makeHStack([brandMark, brandText], spacing: 9)
        addSubview(brandRow)
        addSubview(collapseButton)
        addSubview(sectionTitle)

        let navStack = makeVStack([], spacing: 4)
        addSubview(navStack)
        for (index, section) in AppSection.allCases.enumerated() {
            let item = SidebarItemView(section: section, shortcut: "⌘\(index + 1)")
            items.append(item)
            navStack.addArrangedSubview(item)
            item.heightAnchor.constraint(equalToConstant: 38).isActive = true
            item.widthAnchor.constraint(equalTo: navStack.widthAnchor).isActive = true
        }

        statusView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(statusView)

        let creditTitle = makeLabel(
            "SALAMANDER GRAND",
            font: Typography.sans(9.5, .semibold),
            color: Palette.tertiary,
            tracking: 0.9
        )
        let creditDetail = makeLabel(
            "Alexander Holm · CC BY 3.0",
            font: Typography.sans(9.5),
            color: Palette.tertiary.withAlphaComponent(0.82)
        )
        credits.addArrangedSubview(creditTitle)
        credits.addArrangedSubview(creditDetail)
        addSubview(credits)

        collapseExpandedConstraints = [
            collapseButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            collapseButton.topAnchor.constraint(equalTo: topAnchor, constant: 10),
        ]
        collapseCompactConstraints = [
            collapseButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            collapseButton.topAnchor.constraint(equalTo: brandRow.bottomAnchor, constant: 8),
        ]

        NSLayoutConstraint.activate([
            collapseButton.widthAnchor.constraint(equalToConstant: 26),
            collapseButton.heightAnchor.constraint(equalToConstant: 26),

            brandRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            brandRow.topAnchor.constraint(equalTo: topAnchor, constant: 44),
            brandRow.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),

            sectionTitle.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            sectionTitle.topAnchor.constraint(equalTo: brandRow.bottomAnchor, constant: 17),

            navStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            navStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            navStack.topAnchor.constraint(equalTo: brandRow.bottomAnchor, constant: 42),

            credits.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 15),
            credits.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            credits.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),

            statusView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            statusView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            statusView.heightAnchor.constraint(equalToConstant: 44),
            statusView.bottomAnchor.constraint(equalTo: credits.topAnchor, constant: -10),
        ])
        NSLayoutConstraint.activate(collapseExpandedConstraints)
    }

    func configure(store: PianoStore) {
        self.store = store
        collapseButton.onClick = { [weak store] in
            store?.toggleSidebar()
        }
        for item in items {
            item.onClick = { [weak store] in
                store?.navigate(to: item.section)
            }
        }
        refresh()
    }

    func setCollapsed(_ collapsed: Bool) {
        isCollapsed = collapsed
        brandText.isHidden = collapsed
        sectionTitle.isHidden = collapsed
        credits.isHidden = collapsed
        statusView.isCompact = collapsed
        collapseButton.isActive = collapsed
        collapseButton.toolTip = collapsed ? "展开侧边栏（⌘⌥S）" : "收起侧边栏（⌘⌥S）"
        if collapsed {
            NSLayoutConstraint.deactivate(collapseExpandedConstraints)
            NSLayoutConstraint.activate(collapseCompactConstraints)
        } else {
            NSLayoutConstraint.deactivate(collapseCompactConstraints)
            NSLayoutConstraint.activate(collapseExpandedConstraints)
        }
        for item in items {
            item.isCompact = collapsed
            item.needsDisplay = true
        }
        needsLayout = true
    }

    func refresh() {
        guard let store else { return }
        for item in items {
            item.isSelected = store.section == item.section
            switch item.section {
            case .play:
                item.showsIndicator = store.playingSong != nil
            case .metronome:
                item.showsIndicator = store.metronome.running
            default:
                item.showsIndicator = false
            }
            item.needsDisplay = true
        }
        statusView.refresh(store: store)
    }
}

final class SidebarItemView: HoverControl {
    let section: AppSection
    private let shortcut: String
    var isSelected = false
    var showsIndicator = false
    var isCompact = false

    init(section: AppSection, shortcut: String) {
        self.section = section
        self.shortcut = shortcut
        super.init(frame: .zero)
        setAccessibilityLabel(section.title)
        toolTip = "\(section.title)（\(shortcut)）"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        if isSelected {
            drawRoundedGradient(
                bounds.insetBy(dx: 0.5, dy: 0.5),
                radius: 8,
                colors: [
                    Palette.gold.withAlphaComponent(0.16),
                    Palette.gold.withAlphaComponent(0.055),
                ],
                horizontal: true,
                border: Palette.gold.withAlphaComponent(0.28),
                borderWidth: 1
            )
            let indicator = CGRect(x: -1, y: (bounds.height - 19) / 2, width: 2.5, height: 19)
            drawRoundedFill(indicator, radius: 1.25, color: Palette.goldBright)
        } else if isHovered {
            drawRoundedFill(bounds.insetBy(dx: 0.5, dy: 0.5), radius: 8, color: NSColor.white.withAlphaComponent(0.04))
        }

        let symbolColor = isSelected ? Palette.goldBright : Palette.secondary

        if isCompact {
            drawSymbol(
                section.systemImage,
                pointSize: 13.5,
                weight: .semibold,
                color: symbolColor,
                in: CGRect(x: (bounds.width - 17) / 2, y: (bounds.height - 17) / 2, width: 17, height: 17)
            )
            if showsIndicator {
                let dot = CGRect(x: bounds.width - 9, y: 7, width: 5, height: 5)
                fillPath(CGPath(ellipseIn: dot, transform: nil), color: Palette.goldBright)
            }
            return
        }

        drawSymbol(
            section.systemImage,
            pointSize: 12.5,
            weight: .semibold,
            color: symbolColor,
            in: CGRect(x: 10, y: (bounds.height - 15) / 2, width: 15, height: 15)
        )

        let titleFont = Typography.sans(12, isSelected ? .semibold : .medium)
        let titleColor = isSelected ? Palette.text : Palette.secondary
        let titleAttr = makeAttributedString(section.title, font: titleFont, color: titleColor, lineBreak: .byClipping)
        let titleSize = titleAttr.size()
        titleAttr.draw(at: CGPoint(x: 36, y: (bounds.height - titleSize.height) / 2))

        if showsIndicator {
            let dot = CGRect(x: bounds.width - 18, y: (bounds.height - 5) / 2, width: 5, height: 5)
            fillPath(CGPath(ellipseIn: dot, transform: nil), color: Palette.goldBright)
        } else {
            let keyAttr = makeAttributedString(
                shortcut,
                font: Typography.mono(9.5, .medium),
                color: Palette.tertiary.withAlphaComponent(isSelected ? 0.95 : 0.7),
                alignment: .right,
                lineBreak: .byClipping
            )
            let keySize = keyAttr.size()
            keyAttr.draw(at: CGPoint(x: bounds.width - 10 - keySize.width, y: (bounds.height - keySize.height) / 2))
        }
    }
}

final class EngineStatusView: NSView {
    private var title = "正在加载音源"
    private var caption = "准备原生 DSP"
    private var color = Palette.gold
    var isCompact = false {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh(store: PianoStore) {
        switch store.enginePhase {
        case .loading:
            title = "正在加载音源"
            caption = "准备原生 DSP"
            color = Palette.gold
        case .ready:
            title = "SALAMANDER · \(store.diagnostics.samples)"
            caption = store.diagnostics.sampleRateLabel + " · 96 复音"
            color = Palette.green
        case .error:
            title = "音频不可用"
            caption = "打开设置重试"
            color = Palette.danger
        }
        toolTip = "\(title) · \(caption)"
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        drawRoundedGradient(
            bounds.insetBy(dx: 0.5, dy: 0.5),
            radius: 8,
            colors: [NSColor.white.withAlphaComponent(0.032), NSColor.white.withAlphaComponent(0.032)],
            border: NSColor.white.withAlphaComponent(0.06),
            borderWidth: 1
        )
        if isCompact {
            let dot = CGRect(x: bounds.midX - 4, y: bounds.midY - 4, width: 8, height: 8)
            drawGlowDot(in: dot, color: color)
            return
        }
        let dot = CGRect(x: 10, y: bounds.midY - 3, width: 6, height: 6)
        drawGlowDot(in: dot, color: color)
        drawTextInRect(
            title,
            rect: CGRect(x: 23, y: 8, width: max(0, bounds.width - 30), height: 14),
            font: Typography.sans(9.5, .semibold),
            color: Palette.text.withAlphaComponent(0.88)
        )
        drawTextInRect(
            caption,
            rect: CGRect(x: 23, y: 23, width: max(0, bounds.width - 30), height: 14),
            font: Typography.sans(9.5, .medium),
            color: Palette.tertiary
        )
    }
}

final class BrandMarkView: NSView {
    private let dimension: CGFloat

    init(size: CGFloat = 28) {
        self.dimension = size
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: dimension, height: dimension)
    }

    override func draw(_ dirtyRect: NSRect) {
        let bars: [(CGFloat, CGFloat, CGFloat)] = [
            (0.12, 0.48, 0.28),
            (0.32, 0.12, 0.76),
            (0.50, 0.26, 0.48),
            (0.68, 0.38, 0.36),
            (0.85, 0.56, 0.22),
        ]
        let width = bounds.width
        let height = bounds.height
        let barWidth = max(2, width * 0.10)
        for (x, y, barHeight) in bars {
            let rect = CGRect(
                x: x * width,
                y: y * height,
                width: barWidth,
                height: barHeight * height
            )
            drawRoundedGradient(
                rect,
                radius: width * 0.055,
                colors: [Palette.goldBright, Palette.gold]
            )
        }
    }
}

final class EngineErrorToastView: PanelView {
    private let titleLabel = makeLabel("音频引擎未就绪", font: Typography.sans(11.5, .semibold), color: Palette.text)
    private let messageLabel = makeLabel("", font: Typography.sans(10.5), color: Palette.secondary, lines: 2)
    private var retryButton: PillButton?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        cornerRadius = 10
        fillTop = NSColor(hex: 0x211719)
        fillBottom = NSColor(hex: 0x211719)
        borderColor = Palette.danger.withAlphaComponent(0.42)
        let icon = SymbolBadgeView(symbol: "exclamationmark.triangle.fill", color: Palette.dangerLight, size: 18)
        let textStack = makeVStack([titleLabel, messageLabel], spacing: 2)
        messageLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 300).isActive = true
        let retry = PillButton(title: "重试", compact: true)
        retryButton = retry
        let stack = makeHStack([icon, textStack, SpacerView(), retry], spacing: 10)
        addSubview(stack)
        stack.pinEdges(to: self, insets: NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh(store: PianoStore) {
        messageLabel.stringValue = store.engineMessage
        retryButton?.onClick = { [weak store] in
            store?.retryAudio()
        }
    }
}

final class SymbolBadgeView: NSView {
    private let symbol: String
    private let color: NSColor
    private let dimension: CGFloat

    init(symbol: String, color: NSColor, size: CGFloat = 18) {
        self.symbol = symbol
        self.color = color
        self.dimension = size
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: size).isActive = true
        heightAnchor.constraint(equalToConstant: size).isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        drawSymbol(symbol, pointSize: dimension * 0.7, weight: .semibold, color: color, in: bounds)
    }
}
