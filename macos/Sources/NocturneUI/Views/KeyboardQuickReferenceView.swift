import AppKit

final class MiniKeyMapView: NSView {
    private struct KeyRow {
        let title: String
        let whites: [String]
        let blacks: [Int: String]
    }

    private let rows: [KeyRow] = [
        KeyRow(
            title: "低音八度 · 左手（Z 恒为 C）",
            whites: ["Z", "X", "C", "V", "B", "N", "M"],
            blacks: [1: "S", 2: "D", 4: "G", 5: "H", 6: "J"]
        ),
        KeyRow(
            title: "高音八度 · 右手（Q 为高八度 C）",
            whites: ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P", "[", "]", "\\"],
            blacks: [1: "2", 2: "3", 4: "5", 5: "6", 6: "7", 8: "9", 9: "0", 11: "-", 12: "="]
        ),
    ]

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 138)
    }

    override func draw(_ dirtyRect: NSRect) {
        let maxWhites = rows.map(\.whites.count).max() ?? 13
        let keyWidth = min(34, max(18, bounds.width / CGFloat(maxWhites)))
        let feltHeight: CGFloat = 2.5
        let keyHeight: CGFloat = 42
        let rowStep: CGFloat = 70

        for (rowIndex, row) in rows.enumerated() {
            let rowTop = CGFloat(rowIndex) * rowStep
            drawText(
                row.title,
                font: Typography.sans(10.5, .semibold),
                color: Palette.secondary,
                at: CGPoint(x: 0, y: rowTop)
            )
            let feltTop = rowTop + 18
            let rowWidth = CGFloat(row.whites.count) * keyWidth - 1
            let diagramTop = feltTop + feltHeight

            // Crisp 2.5pt burgundy felt header bar across the top of each miniature row
            drawRoundedGradient(
                CGRect(x: 0, y: feltTop, width: rowWidth, height: feltHeight),
                radius: 0,
                colors: [Palette.burgundyDeep, Palette.burgundy, NSColor(hex: 0x743C45)],
                horizontal: true
            )
            drawRoundedFill(
                CGRect(x: 0, y: diagramTop - 0.6, width: rowWidth, height: 0.6),
                radius: 0,
                color: Palette.gold.withAlphaComponent(0.55)
            )

            // Mini white keys: top-square, bottom-rounded (2.5pt)
            for (index, cap) in row.whites.enumerated() {
                let rect = CGRect(
                    x: CGFloat(index) * keyWidth,
                    y: diagramTop,
                    width: keyWidth - 1,
                    height: keyHeight
                )
                drawBottomRoundedGradient(
                    rect,
                    bottomRadius: 2.5,
                    colors: [
                        NSColor(hex: 0xFCF8F0),
                        NSColor(hex: 0xEFE6D5),
                        NSColor(hex: 0xDCD0BC),
                    ],
                    border: NSColor(hex: 0xB9AC97).withAlphaComponent(0.65),
                    borderWidth: 0.6
                )
                drawCenteredText(
                    cap,
                    font: Typography.mono(9.5, .semibold),
                    color: NSColor(hex: 0x362F27),
                    at: CGPoint(x: rect.midX, y: rect.maxY - 10)
                )
            }

            // Mini black keys: top-square, bottom-rounded (2.2pt)
            let blackWidth = max(11, keyWidth * 0.62)
            let blackHeight = keyHeight * 0.60
            for (anchor, cap) in row.blacks.sorted(by: { $0.key < $1.key }) {
                let centerX = CGFloat(anchor) * keyWidth - 0.5
                let rect = CGRect(
                    x: centerX - blackWidth / 2,
                    y: diagramTop,
                    width: blackWidth,
                    height: blackHeight
                )
                drawBottomRoundedGradient(
                    rect,
                    bottomRadius: 2.2,
                    colors: [
                        NSColor(hex: 0x45372D),
                        NSColor(hex: 0x1B1410),
                        NSColor(hex: 0x0B0908),
                    ],
                    border: Palette.gold.withAlphaComponent(0.28),
                    borderWidth: 0.6
                )
                drawCenteredText(
                    cap,
                    font: Typography.mono(8.5, .bold),
                    color: Palette.goldBright,
                    at: CGPoint(x: rect.midX, y: rect.midY + 1)
                )
            }
        }
    }
}

final class KeyboardQuickReferenceView: NSView {
    private static let shortcuts: [(String, String)] = [
        ("Space", "延音踏板（按住；下方踏板可轻点锁定）"),
        ("Shift", "柔音踏板（按住；下方踏板可轻点锁定）"),
        ("Tab", "选择延音锁定 / 解除"),
        ("⇧ ⌘ K", "全局启动 / 停止节拍器"),
        ("⌘ 1 – 4", "切换工作区（演奏 / 节拍 / 曲库 / 设置）"),
        ("← / →", "音域整体降低 / 升高一个八度"),
        ("⌘ = / - / 0", "放大 / 缩小 / 恢复默认音域"),
        ("Esc", "停止示范曲 / 解除锁定踏板"),
        ("⇧ ⌘ .", "立即停止全部声音"),
    ]

    override var isFlipped: Bool { true }

    init(showHeader: Bool) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        var sections: [NSView] = []
        if showHeader {
            let eyebrow = makeLabel(
                "KEY MAP",
                font: Typography.sans(10, .semibold),
                color: Palette.gold,
                tracking: 2
            )
            let title = makeLabel("电脑键盘演奏", font: Typography.serif(20, .medium), color: Palette.text)
            let detail = WrappingLabel(
                "键位自动锚定至当前可见音域的第一个 C 键（Z 恒为 C，黑键列恒对齐黑键）；方向键可整体移动八度。",
                font: Typography.sans(10.5),
                color: Palette.secondary,
                lineSpacing: 2
            )
            let header = makeVStack([eyebrow, title, detail], spacing: 4)
            sections.append(header)
            detail.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
        }

        let diagram = MiniKeyMapView()
        sections.append(diagram)

        let divider = DividerView()
        sections.append(divider)

        let shortcutRows = Self.shortcuts.map { key, description in
            makeShortcutRow(key: key, description: description)
        }
        let shortcutStack = makeVStack(shortcutRows, spacing: 7)
        sections.append(shortcutStack)

        let stack = makeVStack(sections, spacing: 14)
        addSubview(stack)
        stack.pinEdges(to: self)

        NSLayoutConstraint.activate([
            diagram.widthAnchor.constraint(equalTo: stack.widthAnchor),
            diagram.heightAnchor.constraint(equalToConstant: 138),
            divider.widthAnchor.constraint(equalTo: stack.widthAnchor),
            shortcutStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        for row in shortcutRows {
            row.widthAnchor.constraint(equalTo: shortcutStack.widthAnchor).isActive = true
        }
        if showHeader, let header = sections.first {
            header.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func makeShortcutRow(key: String, description: String) -> NSView {
        let keyLabel = makeLabel(key, font: Typography.mono(10, .semibold), color: Palette.goldBright)
        keyLabel.setContentHuggingPriority(.required, for: .horizontal)
        keyLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        let keyContainer = NSView()
        keyContainer.translatesAutoresizingMaskIntoConstraints = false
        keyContainer.addSubview(keyLabel)
        NSLayoutConstraint.activate([
            keyContainer.widthAnchor.constraint(equalToConstant: 80),
            keyLabel.leadingAnchor.constraint(equalTo: keyContainer.leadingAnchor),
            keyLabel.centerYAnchor.constraint(equalTo: keyContainer.centerYAnchor),
        ])
        let descLabel = makeLabel(description, font: Typography.sans(10.5), color: Palette.secondary)
        let row = makeHStack([keyContainer, descLabel], spacing: 8)
        row.translatesAutoresizingMaskIntoConstraints = false
        descLabel.widthAnchor.constraint(equalTo: row.widthAnchor, constant: -88).isActive = true
        return row
    }
}

final class KeyboardQuickReferenceViewController: NSViewController {
    private let showHeader: Bool

    init(showHeader: Bool) {
        self.showHeader = showHeader
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let root = FlippedView(frame: NSRect(x: 0, y: 0, width: 404, height: 480))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(hex: 0x12151B).cgColor
        root.widthAnchor.constraint(equalToConstant: 404).isActive = true
        view = root

        let content = KeyboardQuickReferenceView(showHeader: showHeader)
        root.addSubview(content)
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: 372),
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            content.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -16),
        ])
        root.frame = NSRect(x: 0, y: 0, width: 404, height: 640)
        root.updateConstraintsForSubtreeIfNeeded()
        root.layoutSubtreeIfNeeded()
        preferredContentSize = NSSize(width: 404, height: max(120, ceil(content.fittingSize.height) + 32))
    }
}
