#!/usr/bin/env swift

import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

private let canvasSize: CGFloat = 1024

private func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

private func roundedPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(
        roundedRect: rect,
        cornerWidth: radius,
        cornerHeight: radius,
        transform: nil
    )
}

private func drawGradient(
    in context: CGContext,
    path: CGPath,
    colors: [CGColor],
    locations: [CGFloat],
    start: CGPoint,
    end: CGPoint
) {
    guard let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: colors as CFArray,
        locations: locations
    ) else { return }
    context.saveGState()
    context.addPath(path)
    context.clip()
    context.drawLinearGradient(
        gradient,
        start: start,
        end: end,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.restoreGState()
}

private func drawIcon(in context: CGContext) {
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.interpolationQuality = .high

    let artRect = CGRect(x: 86, y: 84, width: 852, height: 852)
    let artPath = roundedPath(artRect, radius: 194)

    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -22),
        blur: 38,
        color: color(0x000000, 0.52)
    )
    context.addPath(artPath)
    context.setFillColor(color(0x090A0D))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(artPath)
    context.clip()

    drawGradient(
        in: context,
        path: CGPath(rect: artRect, transform: nil),
        colors: [
            color(0x2D2925),
            color(0x181A1D),
            color(0x090B0F),
        ],
        locations: [0, 0.46, 1],
        start: CGPoint(x: 188, y: 920),
        end: CGPoint(x: 824, y: 116)
    )

    if let sRGB = CGColorSpace(name: CGColorSpace.sRGB) {
        if let warm = CGGradient(
            colorsSpace: sRGB,
            colors: [color(0xE5A55F, 0.23), color(0xE5A55F, 0)] as CFArray,
            locations: [0, 1]
        ) {
            context.drawRadialGradient(
                warm,
                startCenter: CGPoint(x: 592, y: 456),
                startRadius: 0,
                endCenter: CGPoint(x: 592, y: 456),
                endRadius: 470,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        if let burgundy = CGGradient(
            colorsSpace: sRGB,
            colors: [color(0x7B303A, 0.22), color(0x7B303A, 0)] as CFArray,
            locations: [0, 1]
        ) {
            context.drawRadialGradient(
                burgundy,
                startCenter: CGPoint(x: 214, y: 798),
                startRadius: 0,
                endCenter: CGPoint(x: 214, y: 798),
                endRadius: 430,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
    }

    let sheetWidths: [CGFloat] = [2.2, 1.5, 2.2, 1.5, 2.2]
    let sheetOpacity: [CGFloat] = [0.045, 0.03, 0.045, 0.03, 0.045]
    for index in 0..<5 {
        let y = 452 + CGFloat(4 - index) * 28
        let line = CGRect(x: 154, y: y, width: 716, height: sheetWidths[index])
        context.setFillColor(color(0xF3D9AA, sheetOpacity[index]))
        context.fill(line)
    }

    let barWidth: CGFloat = 66
    let barGap: CGFloat = 46
    let barHeights: [CGFloat] = [302, 500, 404, 452, 250]
    let baseline: CGFloat = 260
    let totalWidth = CGFloat(barHeights.count) * barWidth + CGFloat(barHeights.count - 1) * barGap
    let firstX = (canvasSize - totalWidth) / 2
    var barPaths: [CGPath] = []

    for (index, height) in barHeights.enumerated() {
        let x = firstX + CGFloat(index) * (barWidth + barGap)
        let rect = CGRect(x: x, y: baseline, width: barWidth, height: height)
        barPaths.append(roundedPath(rect, radius: barWidth / 2))
    }

    let shelfRect = CGRect(x: 218, y: 236, width: canvasSize - 436, height: 5)
    context.saveGState()
    context.setShadow(offset: .zero, blur: 18, color: color(0xE7B56B, 0.34))
    context.setFillColor(color(0xE7B56B, 0.18))
    context.addPath(roundedPath(shelfRect, radius: 2.5))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -12),
        blur: 20,
        color: color(0x000000, 0.42)
    )
    for path in barPaths {
        context.addPath(path)
        context.setFillColor(color(0xA36A34))
        context.fillPath()
    }
    context.restoreGState()

    let barGradientStart = CGPoint(x: 512, y: 762)
    let barGradientEnd = CGPoint(x: 512, y: 260)
    for path in barPaths {
        context.saveGState()
        context.addPath(path)
        context.clip()
        if let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [
                color(0xFFF4D8),
                color(0xF4D39B),
                color(0xD7A15E),
                color(0xA76C32),
            ] as CFArray,
            locations: [0, 0.28, 0.7, 1]
        ) {
            context.drawLinearGradient(
                gradient,
                start: barGradientStart,
                end: barGradientEnd,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        context.restoreGState()
    }

    for path in barPaths {
        context.addPath(path)
        context.setStrokeColor(color(0xFFF6DF, 0.38))
        context.setLineWidth(2)
        context.strokePath()
    }

    context.restoreGState()

    let rim = roundedPath(artRect.insetBy(dx: 2.5, dy: 2.5), radius: 191)
    context.addPath(rim)
    context.setStrokeColor(color(0xFFE8C0, 0.17))
    context.setLineWidth(3)
    context.strokePath()

    let inner = roundedPath(artRect.insetBy(dx: 11, dy: 11), radius: 184)
    context.addPath(inner)
    context.setStrokeColor(color(0x000000, 0.28))
    context.setLineWidth(4)
    context.strokePath()
}

private func renderPNG(size: Int, to url: URL) throws {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw NSError(domain: "NocturneIcon", code: 1)
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics
    let context = graphics.cgContext
    context.clear(CGRect(x: 0, y: 0, width: size, height: size))
    context.scaleBy(x: CGFloat(size) / canvasSize, y: CGFloat(size) / canvasSize)
    drawIcon(in: context)
    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "NocturneIcon", code: 2)
    }
    try data.write(to: url)
}

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: make-icon.swift <output.icns>\n", stderr)
    exit(64)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let fileManager = FileManager.default
let iconsetURL = fileManager.temporaryDirectory
    .appendingPathComponent("NocturneAppIcon-\(UUID().uuidString).iconset", isDirectory: true)
try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: iconsetURL) }

let variants: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, size) in variants {
    try renderPNG(size: size, to: iconsetURL.appendingPathComponent(name))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    fputs("iconutil failed with status \(iconutil.terminationStatus)\n", stderr)
    exit(1)
}
print("Wrote \(outputURL.path)")
