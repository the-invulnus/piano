import AppKit
import Combine
import NocturneCore

final class SoundProfileRowView: HoverControl {
    let profile: SoundProfile
    var isSelected = false {
        didSet {
            if isSelected != oldValue {
                needsDisplay = true
                setAccessibilityValue(isSelected ? "已选择" : "")
            }
        }
    }

    init(profile: SoundProfile) {
        self.profile = profile
        super.init(frame: .zero)
        setAccessibilityLabel("\(profile.title)，\(profile.detail)")
        setAccessibilityValue("")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let fill: NSColor
        let border: NSColor
        if isSelected {
            fill = Palette.gold.withAlphaComponent(isPressed ? 0.17 : 0.12)
            border = Palette.gold.withAlphaComponent(0.45)
        } else {
            fill = NSColor.white.withAlphaComponent(isPressed ? 0.08 : (isHovered ? 0.055 : 0.035))
            border = NSColor.white.withAlphaComponent(isHovered ? 0.11 : 0.06)
        }
        drawRoundedGradient(
            bounds.insetBy(dx: 0.5, dy: 0.5),
            radius: 8,
            colors: [fill, fill],
            border: border,
            borderWidth: 1
        )
        drawGlowDot(
            in: CGRect(x: 10, y: bounds.midY - 3.5, width: 7, height: 7),
            color: profile.dotColor,
            glow: isSelected ? 0.6 : 0.25
        )
        drawText(
            profile.title,
            font: Typography.sans(12, .semibold),
            color: Palette.text,
            at: CGPoint(x: 26, y: 6)
        )
        drawText(
            profile.detail,
            font: Typography.sans(10.5),
            color: Palette.secondary,
            at: CGPoint(x: 26, y: 24)
        )
        if isSelected {
            drawSymbol(
                "checkmark",
                pointSize: 10,
                weight: .bold,
                color: Palette.goldBright,
                in: CGRect(x: bounds.width - 24, y: bounds.midY - 7, width: 14, height: 14)
            )
        }
    }
}

final class SoundProfileListView: NSView {
    private var rows: [SoundProfileRowView] = []
    var selectedProfile: SoundProfile {
        didSet {
            guard selectedProfile != oldValue else { return }
            refreshSelection()
        }
    }

    var onSelect: ((SoundProfile) -> Void)?

    override var isFlipped: Bool { true }

    init(selected: SoundProfile) {
        self.selectedProfile = selected
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .vertical)

        for profile in SoundProfile.allCases {
            let row = SoundProfileRowView(profile: profile)
            row.heightAnchor.constraint(equalToConstant: 48).isActive = true
            row.onClick = { [weak self] in
                guard let self else { return }
                self.selectedProfile = profile
                self.onSelect?(profile)
            }
            rows.append(row)
        }
        let stack = makeVStack(rows, spacing: 6)
        addSubview(stack)
        stack.pinEdges(to: self)
        for row in rows {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        refreshSelection()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 156)
    }

    private func refreshSelection() {
        for row in rows {
            row.isSelected = row.profile == selectedProfile
        }
    }
}

final class SoundQuickPanelViewController: NSViewController {
    private let store: PianoStore
    private let profileList: SoundProfileListView
    private let volumeSlider: LabeledSliderView
    private let velocitySlider: LabeledSliderView
    private let hintsToggle: ToggleRowView
    private var cancellables = Set<AnyCancellable>()

    init(store: PianoStore) {
        self.store = store
        self.profileList = SoundProfileListView(selected: store.profile)
        self.volumeSlider = LabeledSliderView(
            title: "主音量",
            detail: "",
            min: 0,
            max: 1,
            initialValue: store.volume,
            formatter: { "\(Int(($0 * 100).rounded()))%" }
        )
        self.velocitySlider = LabeledSliderView(
            title: "触键力度",
            detail: "",
            min: 0.35,
            max: 1,
            initialValue: store.baseVelocity,
            formatter: { "\(Int(($0 * 100).rounded()))%" }
        )
        self.hintsToggle = ToggleRowView(
            title: "显示电脑键位",
            detail: "在琴键上标出对应的 QWERTY 键帽",
            isOn: store.showKeyboardHints
        )
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let root = FlippedView(frame: NSRect(x: 0, y: 0, width: 296, height: 400))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(hex: 0x12151B).cgColor
        view = root

        let eyebrow = makeLabel(
            "SOUND",
            font: Typography.sans(10, .semibold),
            color: Palette.gold,
            tracking: 2
        )
        let title = makeLabel("声场与触键", font: Typography.serif(20, .medium), color: Palette.text)
        let header = makeVStack([eyebrow, title], spacing: 2)
        let dividerA = DividerView()
        let dividerB = DividerView()
        let stack = makeVStack(
            [header, profileList, dividerA, volumeSlider, velocitySlider, dividerB, hintsToggle],
            spacing: 12
        )
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: 296),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -16),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            profileList.widthAnchor.constraint(equalTo: stack.widthAnchor),
            profileList.heightAnchor.constraint(equalToConstant: 156),
            dividerA.widthAnchor.constraint(equalTo: stack.widthAnchor),
            volumeSlider.widthAnchor.constraint(equalTo: stack.widthAnchor),
            velocitySlider.widthAnchor.constraint(equalTo: stack.widthAnchor),
            dividerB.widthAnchor.constraint(equalTo: stack.widthAnchor),
            hintsToggle.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])

        profileList.onSelect = { [weak store] profile in
            store?.setProfile(profile)
        }
        volumeSlider.onChange = { [weak store] value in
            store?.setVolume(value)
        }
        velocitySlider.onChange = { [weak store] value in
            store?.setBaseVelocity(value)
        }
        hintsToggle.onChange = { [weak store] value in
            store?.setShowKeyboardHints(value)
        }

        root.frame = NSRect(x: 0, y: 0, width: 296, height: 480)
        root.updateConstraintsForSubtreeIfNeeded()
        root.layoutSubtreeIfNeeded()
        preferredContentSize = NSSize(width: 296, height: max(200, ceil(stack.fittingSize.height) + 32))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Publishers.CombineLatest4(
            store.$profile.removeDuplicates(),
            store.$volume.removeDuplicates(),
            store.$baseVelocity.removeDuplicates(),
            store.$showKeyboardHints.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.refresh() }
        .store(in: &cancellables)
        refresh()
    }

    private func refresh() {
        profileList.selectedProfile = store.profile
        volumeSlider.setValue(store.volume)
        velocitySlider.setValue(store.baseVelocity)
        hintsToggle.setOn(store.showKeyboardHints)
    }
}
