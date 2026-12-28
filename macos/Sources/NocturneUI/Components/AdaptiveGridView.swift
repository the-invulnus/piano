import AppKit

final class AdaptiveGridView: NSView {
    var items: [NSView] = [] {
        didSet { rebuild() }
    }

    var spacing: CGFloat = 14
    var minItemWidth: CGFloat = 330
    var maxColumns: Int = 3
    var bottomInset: CGFloat = 20
    var onContentHeightChange: ((CGFloat) -> Void)?
    private var lastHeight: CGFloat = 0

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func rebuild() {
        subviews.forEach { $0.removeFromSuperview() }
        for item in items {
            item.translatesAutoresizingMaskIntoConstraints = true
            addSubview(item)
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        guard width > 1 else { return }
        let columns = min(
            maxColumns,
            max(1, Int(floor((width + spacing) / (minItemWidth + spacing))))
        )
        let itemWidth = floor((width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        var y: CGFloat = 0
        var index = 0

        while index < items.count {
            let end = min(index + columns, items.count)
            let row = Array(items[index..<end])
            var rowHeight: CGFloat = 0

            for item in row {
                item.frame = NSRect(x: 0, y: 0, width: itemWidth, height: 100)
                item.layoutSubtreeIfNeeded()
                let firstPass = ceil(item.fittingSize.height)
                item.frame = NSRect(x: 0, y: 0, width: itemWidth, height: max(firstPass, 10))
                item.layoutSubtreeIfNeeded()
                let secondPass = ceil(item.fittingSize.height)
                rowHeight = max(rowHeight, max(firstPass, secondPass))
            }

            var x: CGFloat = 0
            for item in row {
                item.frame = NSRect(x: x, y: y, width: itemWidth, height: rowHeight)
                item.needsLayout = true
                x += itemWidth + spacing
            }
            y += rowHeight + spacing
            index = end
        }

        let contentHeight = items.isEmpty ? 0 : max(0, y - spacing)
        let totalHeight = contentHeight + bottomInset
        if abs(totalHeight - lastHeight) > 0.5 {
            lastHeight = totalHeight
            onContentHeightChange?(totalHeight)
        }
    }
}

final class GridScrollView: NSScrollView {
    let grid = AdaptiveGridView()
    private let document = FlippedView()
    private var contentHeight: CGFloat = 0

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)
        setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .vertical)
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = false
        autohidesScrollers = true
        scrollerStyle = .overlay
        horizontalScrollElasticity = .none
        verticalScrollElasticity = .automatic
        contentView.drawsBackground = false
        document.translatesAutoresizingMaskIntoConstraints = true
        document.frame = NSRect(x: 0, y: 0, width: 600, height: 1)
        document.addSubview(grid)
        grid.frame = NSRect(x: 0, y: 0, width: 600, height: 1)
        documentView = document

        grid.onContentHeightChange = { [weak self] height in
            guard let self else { return }
            self.contentHeight = height
            self.applyDocumentFrame()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setItems(
        _ items: [NSView],
        minItemWidth: CGFloat,
        maxColumns: Int = 3,
        spacing: CGFloat = 14
    ) {
        grid.minItemWidth = minItemWidth
        grid.maxColumns = maxColumns
        grid.spacing = spacing
        grid.items = items
        applyDocumentFrame()
        grid.needsLayout = true
    }

    override func layout() {
        super.layout()
        applyDocumentFrame()
        if grid.bounds.width > 1 {
            grid.needsLayout = true
            grid.layoutSubtreeIfNeeded()
        }
    }

    private func applyDocumentFrame() {
        let width = contentSize.width
        guard width > 1 else { return }
        let height = max(contentHeight, 1)
        let frame = NSRect(x: 0, y: 0, width: width, height: height)
        if abs(document.frame.width - width) > 0.5 || abs(document.frame.height - height) > 0.5 {
            document.frame = frame
        }
        if abs(grid.frame.width - width) > 0.5 || abs(grid.frame.height - height) > 0.5 {
            grid.frame = frame
        }
    }
}
