import AppKit

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

enum Palette {
    static let ink = NSColor(hex: 0x07080A)
    static let deep = NSColor(hex: 0x0B0D11)
    static let surface = NSColor(hex: 0x11141A)
    static let raised = NSColor(hex: 0x181C24)
    static let line = NSColor(hex: 0x2A2E37)
    static let gold = NSColor(hex: 0xCBA36A)
    static let goldBright = NSColor(hex: 0xF1D29A)
    static let goldDeep = NSColor(hex: 0x8A6232)
    static let burgundy = NSColor(hex: 0x6D3B42)
    static let burgundyDeep = NSColor(hex: 0x281216)
    static let text = NSColor(hex: 0xF2EEE5)
    static let secondary = NSColor(hex: 0xA4A8B2)
    static let tertiary = NSColor(hex: 0x9097A3)
    static let green = NSColor(hex: 0x84B59A)
    static let danger = NSColor(hex: 0xDA7B75)
    static let dangerLight = NSColor(hex: 0xE4A09A)
    static let goldMuted = NSColor(hex: 0xE7B56B)
    static let sage = NSColor(hex: 0x9FB8A6)
    static let sageDeep = NSColor(hex: 0x8FB49A)
    static let rose = NSColor(hex: 0xCB8A91)
    static let blue = NSColor(hex: 0x8FA7C6)
    static let songBlue = NSColor(hex: 0x6AA9E8)
    static let songBlueBright = NSColor(hex: 0xAED4FA)
    static let songBlueDeep = NSColor(hex: 0x3D6DA8)
    static let sustainAmber = NSColor(hex: 0xE6A94F)
}

enum Typography {
    static func serif(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        font(size: size, weight: weight, design: .serif)
    }

    static func sans(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func mono(_ size: CGFloat, _ weight: NSFont.Weight = .medium) -> NSFont {
        font(size: size, weight: weight, design: .monospaced)
    }

    private static func font(
        size: CGFloat,
        weight: NSFont.Weight,
        design: NSFontDescriptor.SystemDesign
    ) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(design),
              let font = NSFont(descriptor: descriptor, size: size) else {
            return base
        }
        return font
    }
}

func makeAttributedString(
    _ text: String,
    font: NSFont,
    color: NSColor,
    tracking: CGFloat = 0,
    lineSpacing: CGFloat = 0,
    alignment: NSTextAlignment = .left,
    lineBreak: NSLineBreakMode = .byWordWrapping
) -> NSAttributedString {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    paragraph.lineSpacing = lineSpacing
    paragraph.lineBreakMode = lineBreak
    var attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: paragraph,
    ]
    if tracking != 0 {
        attributes[.kern] = tracking
    }
    return NSAttributedString(string: text, attributes: attributes)
}

func makeLabel(
    _ text: String,
    font: NSFont,
    color: NSColor,
    tracking: CGFloat = 0,
    lineSpacing: CGFloat = 0,
    alignment: NSTextAlignment = .left,
    lines: Int = 1
) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.translatesAutoresizingMaskIntoConstraints = false
    field.isEditable = false
    field.isSelectable = false
    field.drawsBackground = false
    field.isBordered = false
    field.focusRingType = .none
    field.alignment = alignment
    field.font = font
    field.textColor = color
    field.maximumNumberOfLines = lines == 1 ? 1 : 0
    field.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
    field.attributedStringValue = makeAttributedString(
        text,
        font: font,
        color: color,
        tracking: tracking,
        lineSpacing: lineSpacing,
        alignment: alignment,
        lineBreak: lines == 1 ? .byTruncatingTail : .byWordWrapping
    )
    field.cell?.wraps = lines != 1
    field.cell?.isScrollable = false
    field.cell?.usesSingleLineMode = lines == 1
    field.cell?.truncatesLastVisibleLine = lines == 1
    field.setContentHuggingPriority(.defaultLow, for: .horizontal)
    field.setContentHuggingPriority(.required, for: .vertical)
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    field.setContentCompressionResistancePriority(.required, for: .vertical)
    return field
}

final class WrappingLabel: NSTextField {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    convenience init(
        _ text: String,
        font: NSFont,
        color: NSColor,
        lineSpacing: CGFloat = 0,
        alignment: NSTextAlignment = .left
    ) {
        self.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isEditable = false
        isSelectable = false
        drawsBackground = false
        isBordered = false
        focusRingType = .none
        self.font = font
        self.textColor = color
        maximumNumberOfLines = 0
        lineBreakMode = .byWordWrapping
        cell?.wraps = true
        cell?.isScrollable = false
        cell?.usesSingleLineMode = false
        attributedStringValue = makeAttributedString(
            text,
            font: font,
            color: color,
            lineSpacing: lineSpacing,
            alignment: alignment,
            lineBreak: .byWordWrapping
        )
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    override var intrinsicContentSize: NSSize {
        let width = bounds.width > 1
            ? bounds.width
            : (preferredMaxLayoutWidth > 1 ? preferredMaxLayoutWidth : 340)
        if let cell {
            let size = cell.cellSize(
                forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)
            )
            return NSSize(width: NSView.noIntrinsicMetric, height: ceil(size.height) + 2)
        }
        let rect = attributedStringValue.boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        return NSSize(width: NSView.noIntrinsicMetric, height: ceil(rect.height) + 4)
    }

    override func layout() {
        super.layout()
        if bounds.width > 1, abs(preferredMaxLayoutWidth - bounds.width) > 0.5 {
            preferredMaxLayoutWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = abs(newSize.width - frame.width) > 0.5
        super.setFrameSize(newSize)
        if changed, newSize.width > 1 {
            preferredMaxLayoutWidth = newSize.width
            invalidateIntrinsicContentSize()
        }
    }
}

func updateLabel(
    _ field: NSTextField,
    text: String,
    font: NSFont,
    color: NSColor,
    tracking: CGFloat = 0,
    lineSpacing: CGFloat = 0,
    alignment: NSTextAlignment? = nil,
    lines: Int = 1
) {
    if let alignment {
        field.alignment = alignment
    }
    field.font = font
    field.textColor = color
    let targetAlignment = alignment ?? field.alignment
    field.attributedStringValue = makeAttributedString(
        text,
        font: font,
        color: color,
        tracking: tracking,
        lineSpacing: lineSpacing,
        alignment: targetAlignment,
        lineBreak: lines == 1 ? .byTruncatingTail : .byWordWrapping
    )
}

func makeVStack(
    _ views: [NSView],
    spacing: CGFloat,
    alignment: NSLayoutConstraint.Attribute = .leading
) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.orientation = .vertical
    stack.alignment = alignment
    stack.spacing = spacing
    stack.detachesHiddenViews = true
    stack.setHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
    stack.setHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)
    return stack
}

func makeHStack(
    _ views: [NSView],
    spacing: CGFloat,
    alignment: NSLayoutConstraint.Attribute = .centerY,
    distribution: NSStackView.Distribution = .fill
) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.orientation = .horizontal
    stack.alignment = alignment
    stack.distribution = distribution
    stack.spacing = spacing
    stack.detachesHiddenViews = true
    stack.setHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
    stack.setHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)
    return stack
}

extension NSView {
    func pinEdges(to other: NSView, insets: NSEdgeInsets = NSEdgeInsets()) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -insets.right),
            topAnchor.constraint(equalTo: other.topAnchor, constant: insets.top),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -insets.bottom),
        ])
    }
}

class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class SpacerView: NSView {
    init(horizontal: Bool = true) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        if horizontal {
            setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
            setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        }
        setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)
        setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

final class DividerView: NSView {
    var color: NSColor = Palette.line {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        NSRect(x: 0, y: floor((bounds.height - 1) / 2), width: bounds.width, height: 1).fill()
    }
}

// MARK: - Drawing helpers

/// Builds a path with square top corners (minY) and micro-rounded bottom corners (maxY)
/// for flipped AppKit coordinates.
func makeBottomRoundedPath(_ rect: CGRect, bottomRadius: CGFloat) -> CGPath {
    let r = max(0, min(bottomRadius, rect.width / 2, rect.height / 2))
    let path = CGMutablePath()
    path.move(to: CGPoint(x: rect.minX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
    if r > 0.01 {
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addArc(
            tangent1End: CGPoint(x: rect.maxX, y: rect.maxY),
            tangent2End: CGPoint(x: rect.maxX - r, y: rect.maxY),
            radius: r
        )
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addArc(
            tangent1End: CGPoint(x: rect.minX, y: rect.maxY),
            tangent2End: CGPoint(x: rect.minX, y: rect.maxY - r),
            radius: r
        )
    } else {
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
    }
    path.closeSubpath()
    return path
}

func drawBottomRoundedFill(_ rect: CGRect, bottomRadius: CGFloat, color: NSColor) {
    guard let context = NSGraphicsContext.current?.cgContext, rect.width > 0, rect.height > 0 else { return }
    let path = makeBottomRoundedPath(rect, bottomRadius: bottomRadius)
    context.saveGState()
    context.addPath(path)
    context.setFillColor(color.cgColor)
    context.fillPath()
    context.restoreGState()
}

func drawBottomRoundedGradient(
    _ rect: CGRect,
    bottomRadius: CGFloat,
    colors: [NSColor],
    border: NSColor? = nil,
    borderWidth: CGFloat = 1
) {
    guard let context = NSGraphicsContext.current?.cgContext,
          !colors.isEmpty,
          rect.width > 0,
          rect.height > 0 else { return }
    let path = makeBottomRoundedPath(rect, bottomRadius: bottomRadius)
    context.saveGState()
    context.addPath(path)
    context.clip()
    let cgColors = colors.map(\.cgColor) as CFArray
    if let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: cgColors,
        locations: nil
    ) {
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.midX, y: rect.minY),
            end: CGPoint(x: rect.midX, y: rect.maxY),
            options: []
        )
    } else if let first = colors.first {
        context.setFillColor(first.cgColor)
        context.fill(rect)
    }
    context.restoreGState()
    if let border, borderWidth > 0 {
        let inset = borderWidth / 2
        let strokeRect = rect.insetBy(dx: inset, dy: inset)
        if strokeRect.width > 0, strokeRect.height > 0 {
            let strokePathObj = makeBottomRoundedPath(strokeRect, bottomRadius: max(0, bottomRadius - inset))
            strokePath(strokePathObj, color: border, lineWidth: borderWidth)
        }
    }
}

func drawRoundedFill(_ rect: CGRect, radius: CGFloat, color: NSColor) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    let path = CGPath(
        roundedRect: rect,
        cornerWidth: min(radius, rect.width / 2),
        cornerHeight: min(radius, rect.height / 2),
        transform: nil
    )
    context.saveGState()
    context.addPath(path)
    context.setFillColor(color.cgColor)
    context.fillPath()
    context.restoreGState()
}

func drawRoundedStroke(
    _ rect: CGRect,
    radius: CGFloat,
    color: NSColor,
    lineWidth: CGFloat
) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    let inset = lineWidth / 2
    let adjusted = rect.insetBy(dx: inset, dy: inset)
    guard adjusted.width > 0, adjusted.height > 0 else { return }
    let path = CGPath(
        roundedRect: adjusted,
        cornerWidth: max(0, min(radius, adjusted.width / 2)),
        cornerHeight: max(0, min(radius, adjusted.height / 2)),
        transform: nil
    )
    context.saveGState()
    context.addPath(path)
    context.setStrokeColor(color.cgColor)
    context.setLineWidth(lineWidth)
    context.strokePath()
    context.restoreGState()
}

func drawRoundedGradient(
    _ rect: CGRect,
    radius: CGFloat,
    colors: [NSColor],
    horizontal: Bool = false,
    border: NSColor? = nil,
    borderWidth: CGFloat = 1
) {
    guard let context = NSGraphicsContext.current?.cgContext, !colors.isEmpty else { return }
    let cornerW = min(radius, rect.width / 2)
    let cornerH = min(radius, rect.height / 2)
    let path = CGPath(
        roundedRect: rect,
        cornerWidth: cornerW,
        cornerHeight: cornerH,
        transform: nil
    )
    context.saveGState()
    context.addPath(path)
    context.clip()
    let cgColors = colors.map(\.cgColor) as CFArray
    if let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: cgColors,
        locations: nil
    ) {
        let start = horizontal
            ? CGPoint(x: rect.minX, y: rect.midY)
            : CGPoint(x: rect.midX, y: rect.minY)
        let end = horizontal
            ? CGPoint(x: rect.maxX, y: rect.midY)
            : CGPoint(x: rect.midX, y: rect.maxY)
        context.drawLinearGradient(gradient, start: start, end: end, options: [])
    } else if let first = colors.first {
        context.setFillColor(first.cgColor)
        context.fill(rect)
    }
    context.restoreGState()
    if let border, borderWidth > 0 {
        drawRoundedStroke(rect, radius: radius, color: border, lineWidth: borderWidth)
    }
}

func drawGlowDot(in rect: CGRect, color: NSColor, glow: CGFloat = 0.55) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    context.saveGState()
    context.setShadow(
        offset: .zero,
        blur: max(3, rect.width * 0.9),
        color: color.withAlphaComponent(glow).cgColor
    )
    context.setFillColor(color.cgColor)
    context.fillEllipse(in: rect)
    context.restoreGState()
}

func drawCenteredText(
    _ text: String,
    font: NSFont,
    color: NSColor,
    tracking: CGFloat = 0,
    at center: CGPoint
) {
    let attr = makeAttributedString(
        text,
        font: font,
        color: color,
        tracking: tracking,
        alignment: .center,
        lineBreak: .byClipping
    )
    let size = attr.size()
    attr.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
}

func drawText(
    _ text: String,
    font: NSFont,
    color: NSColor,
    tracking: CGFloat = 0,
    at point: CGPoint
) {
    let attr = makeAttributedString(
        text,
        font: font,
        color: color,
        tracking: tracking,
        alignment: .left,
        lineBreak: .byClipping
    )
    attr.draw(at: point)
}

func drawTextInRect(
    _ text: String,
    rect: CGRect,
    font: NSFont,
    color: NSColor,
    alignment: NSTextAlignment = .left,
    tracking: CGFloat = 0,
    lineSpacing: CGFloat = 0,
    lineBreak: NSLineBreakMode = .byTruncatingTail
) {
    let attr = makeAttributedString(
        text,
        font: font,
        color: color,
        tracking: tracking,
        lineSpacing: lineSpacing,
        alignment: alignment,
        lineBreak: lineBreak
    )
    attr.draw(
        with: rect,
        options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
        context: nil
    )
}

func fillPath(_ path: CGPath, color: NSColor) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    context.saveGState()
    context.addPath(path)
    context.setFillColor(color.cgColor)
    context.fillPath()
    context.restoreGState()
}

func strokePath(_ path: CGPath, color: NSColor, lineWidth: CGFloat) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    context.saveGState()
    context.addPath(path)
    context.setStrokeColor(color.cgColor)
    context.setLineWidth(lineWidth)
    context.strokePath()
    context.restoreGState()
}

func tintedSymbol(
    _ name: String,
    pointSize: CGFloat,
    weight: NSFont.Weight = .semibold,
    color: NSColor
) -> NSImage? {
    guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
        return nil
    }
    let sizing = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    let palette = NSImage.SymbolConfiguration(paletteColors: [color])
    return base.withSymbolConfiguration(sizing.applying(palette))
}

func drawSymbol(
    _ name: String,
    pointSize: CGFloat,
    weight: NSFont.Weight = .semibold,
    color: NSColor,
    in rect: CGRect,
    fraction: CGFloat = 1
) {
    guard let image = tintedSymbol(name, pointSize: pointSize, weight: weight, color: color) else {
        return
    }
    let size = image.size
    let scale = min(rect.width / max(size.width, 1), rect.height / max(size.height, 1))
    let drawSize = NSSize(width: size.width * scale, height: size.height * scale)
    let drawRect = NSRect(
        x: rect.midX - drawSize.width / 2,
        y: rect.midY - drawSize.height / 2,
        width: drawSize.width,
        height: drawSize.height
    )
    image.draw(
        in: drawRect,
        from: .zero,
        operation: .sourceOver,
        fraction: fraction,
        respectFlipped: true,
        hints: [.interpolation: NSImageInterpolation.high]
    )
}
