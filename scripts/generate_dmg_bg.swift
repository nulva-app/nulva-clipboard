#!/usr/bin/env swift
import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Renders crisp 1x (660x400) and 2x (1320x800) Retina backgrounds for Nulva Clipboard DMG.
// Usage: swift scripts/generate_dmg_bg.swift <out_1x.png> <out_2x.png>

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: swift generate_dmg_bg.swift <out_1x.png> <out_2x.png>\n", stderr)
    exit(2)
}

let out1x = args[1]
let out2x = args[2]

let widthPt: CGFloat = 660
let heightPt: CGFloat = 400

func render(scale: CGFloat, to path: String) {
    let pxW = Int(widthPt * scale)
    let pxH = Int(heightPt * scale)

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fputs("Failed to allocate bitmap\n", stderr)
        exit(1)
    }
    rep.size = NSSize(width: widthPt, height: heightPt)

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        fputs("Failed to create graphics context\n", stderr)
        exit(1)
    }
    NSGraphicsContext.current = ctx
    ctx.shouldAntialias = true
    ctx.imageInterpolation = .high

    // Note: AppKit coordinates have (0,0) at bottom-left, while Finder DMG icon coordinates
    // have (0,0) at top-left. We convert Finder Y -> AppKit Y via (heightPt - finderY).
    let bounds = NSRect(x: 0, y: 0, width: widthPt, height: heightPt)

    // 1. Clean subtle neutral surface gradient (macOS native installer feel)
    let bgGrad = NSGradient(
        starting: NSColor(calibratedRed: 0.976, green: 0.980, blue: 0.988, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.925, green: 0.941, blue: 0.965, alpha: 1.0)
    )!
    bgGrad.draw(in: bounds, angle: -90)

    // Subtle soft radial blue glow behind center-left
    let glowColor = NSColor(calibratedRed: 0.145, green: 0.388, blue: 0.922, alpha: 0.06)
    let glowGrad = NSGradient(starting: glowColor, ending: glowColor.withAlphaComponent(0.0))!
    glowGrad.draw(
        fromCenter: NSPoint(x: widthPt * 0.5, y: heightPt * 0.52),
        radius: 0,
        toCenter: NSPoint(x: widthPt * 0.5, y: heightPt * 0.52),
        radius: 300,
        options: []
    )

    // 2. Header title & subtitle (top area: Finder y = 30..82)
    let para = NSMutableParagraphStyle()
    para.alignment = .center

    let titleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 22, weight: .semibold),
        .foregroundColor: NSColor(calibratedRed: 0.067, green: 0.094, blue: 0.153, alpha: 1.0),
        .paragraphStyle: para
    ]
    let subtitleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13.5, weight: .regular),
        .foregroundColor: NSColor(calibratedRed: 0.294, green: 0.333, blue: 0.388, alpha: 1.0),
        .paragraphStyle: para
    ]

    NSString(string: "Nulva Clipboard").draw(
        in: NSRect(x: 40, y: heightPt - 62, width: widthPt - 80, height: 30),
        withAttributes: titleAttrs
    )
    NSString(string: "Drag the app icon into Applications to install").draw(
        in: NSRect(x: 40, y: heightPt - 88, width: widthPt - 80, height: 22),
        withAttributes: subtitleAttrs
    )

    // 3. Soft elevated dropzone plates aligned to Finder icon centers (175, 198) and (485, 198)
    // Note: Finder places icon slightly above label, centered around y=198 -> AppKit y = 400 - 198 = 202.
    func drawPlate(centerX: CGFloat, centerYFinder: CGFloat, dashed: Bool) {
        let plateW: CGFloat = 176
        let plateH: CGFloat = 176
        let centerY = heightPt - centerYFinder - 8
        let rect = NSRect(x: centerX - plateW / 2, y: centerY - plateH / 2, width: plateW, height: plateH)
        let path = NSBezierPath(roundedRect: rect, xRadius: 24, yRadius: 24)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(calibratedRed: 0.05, green: 0.10, blue: 0.20, alpha: 0.06)
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        shadow.shadowBlurRadius = 14
        shadow.set()

        NSColor(calibratedWhite: 1.0, alpha: dashed ? 0.72 : 0.88).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        if dashed {
            NSColor(calibratedRed: 0.145, green: 0.388, blue: 0.922, alpha: 0.35).setStroke()
            path.lineWidth = 1.6
            let pattern: [CGFloat] = [6, 5]
            path.setLineDash(pattern, count: 2, phase: 0)
        } else {
            NSColor(calibratedRed: 0.82, green: 0.85, blue: 0.90, alpha: 0.95).setStroke()
            path.lineWidth = 1.2
        }
        path.stroke()
    }

    drawPlate(centerX: 175, centerYFinder: 196, dashed: false)
    drawPlate(centerX: 485, centerYFinder: 196, dashed: true)

    // 4. Clean macOS blue directional arrow centered between the two plates (x=330, Finder y=196)
    let arrowY = heightPt - 196 - 8
    let arrowStartX: CGFloat = 290
    let arrowEndX: CGFloat = 370
    let accent = NSColor(calibratedRed: 0.145, green: 0.388, blue: 0.922, alpha: 0.92)

    let shaft = NSBezierPath()
    shaft.move(to: NSPoint(x: arrowStartX, y: arrowY))
    shaft.line(to: NSPoint(x: arrowEndX - 4, y: arrowY))
    shaft.lineWidth = 3.2
    shaft.lineCapStyle = .round
    accent.setStroke()
    shaft.stroke()

    let head = NSBezierPath()
    head.move(to: NSPoint(x: arrowEndX - 15, y: arrowY + 11))
    head.line(to: NSPoint(x: arrowEndX, y: arrowY))
    head.line(to: NSPoint(x: arrowEndX - 15, y: arrowY - 11))
    head.lineWidth = 3.2
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    accent.setStroke()
    head.stroke()

    // 5. Subtle footer caption
    let footerAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
        .foregroundColor: NSColor(calibratedRed: 0.42, green: 0.46, blue: 0.52, alpha: 1.0),
        .paragraphStyle: para
    ]
    NSString(string: "100% Offline  ·  Encrypted in macOS Keychain  ·  Zero Telemetry").draw(
        in: NSRect(x: 40, y: 22, width: widthPt - 80, height: 18),
        withAttributes: footerAttrs
    )

    NSGraphicsContext.restoreGraphicsState()

    guard let cgImage = rep.cgImage else {
        fputs("Failed to extract CGImage\n", stderr)
        exit(1)
    }
    let dpi = 72.0 * Double(scale)
    let outURL = URL(fileURLWithPath: path)
    guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fputs("Failed to create PNG image destination at \(path)\n", stderr)
        exit(1)
    }
    let props: [CFString: Any] = [
        kCGImagePropertyDPIWidth: dpi,
        kCGImagePropertyDPIHeight: dpi,
    ]
    CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
    if !CGImageDestinationFinalize(dest) {
        fputs("Failed to finalize PNG at \(path)\n", stderr)
        exit(1)
    }
}

render(scale: 1.0, to: out1x)
render(scale: 2.0, to: out2x)
print("Generated DMG backgrounds: \(out1x) (660x400), \(out2x) (1320x800)")
