import AppKit
import Foundation

func renderIcon(pixelSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    rep.size = NSSize(width: pixelSize, height: pixelSize)

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }
    NSGraphicsContext.current = ctx

    let s = CGFloat(pixelSize)
    let pad = s * 0.09
    let bgRect = NSRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let corner = bgRect.width * 0.225
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: corner, yRadius: corner)

    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.14, green: 0.56, blue: 0.99, alpha: 1.0),
        NSColor(calibratedRed: 0.08, green: 0.34, blue: 0.84, alpha: 1.0)
    ])
    gradient?.draw(in: bgPath, angle: -90)

    let boardW = s * 0.48
    let boardH = s * 0.54
    let boardX = (s - boardW) / 2
    let boardY = s * 0.19
    let boardRect = NSRect(x: boardX, y: boardY, width: boardW, height: boardH)
    let boardPath = NSBezierPath(roundedRect: boardRect, xRadius: s * 0.06, yRadius: s * 0.06)
    NSColor.white.withAlphaComponent(0.95).setFill()
    boardPath.fill()

    let clipW = s * 0.22
    let clipH = s * 0.09
    let clipRect = NSRect(x: (s - clipW) / 2, y: boardRect.maxY - clipH * 0.45, width: clipW, height: clipH)
    let clipPath = NSBezierPath(roundedRect: clipRect, xRadius: s * 0.035, yRadius: s * 0.035)
    NSColor(calibratedRed: 0.86, green: 0.92, blue: 1.0, alpha: 1.0).setFill()
    clipPath.fill()

    NSColor(calibratedRed: 0.12, green: 0.45, blue: 0.92, alpha: 0.85).setFill()
    let lineH = max(2.0, s * 0.038)
    let lineX = boardX + boardW * 0.16
    let widths: [CGFloat] = [0.68, 0.54, 0.62]
    for (i, factor) in widths.enumerated() {
        let lineY = boardRect.maxY - boardH * (0.30 + CGFloat(i) * 0.19)
        let r = NSRect(x: lineX, y: lineY, width: boardW * factor, height: lineH)
        NSBezierPath(roundedRect: r, xRadius: lineH / 2, yRadius: lineH / 2).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"

let chunkSpecs: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024)
]

var chunksData = Data()
for (ostype, size) in chunkSpecs {
    guard let png = renderIcon(pixelSize: size) else { continue }
    chunksData.append(contentsOf: ostype.utf8)
    appendUInt32BE(UInt32(8 + png.count), to: &chunksData)
    chunksData.append(png)
}

var icnsData = Data()
icnsData.append(contentsOf: "icns".utf8)
appendUInt32BE(UInt32(8 + chunksData.count), to: &icnsData)
icnsData.append(chunksData)

try icnsData.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
