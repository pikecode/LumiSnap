#!/usr/bin/env swift
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output.iconset_dir>\n", stderr)
    exit(1)
}

let iconsetDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

func renderIcon(size: Int) -> CGImage? {
    let s = CGFloat(size)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil, width: size, height: size,
        bitsPerComponent: 8, bytesPerRow: 0, space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS squircle-like rounded background
    let inset = s * 0.08
    let bgRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = bgRect.width * 0.225
    let bgPath = CGPath(roundedRect: bgRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    // Rich midnight indigo -> royal azure -> luminous sky gradient (harmonized with Lumi family)
    let colors = [
        CGColor(srgbRed: 0.09, green: 0.12, blue: 0.34, alpha: 1.0),
        CGColor(srgbRed: 0.16, green: 0.36, blue: 0.86, alpha: 1.0),
        CGColor(srgbRed: 0.24, green: 0.68, blue: 0.96, alpha: 1.0)
    ] as CFArray
    let locs: [CGFloat] = [0.0, 0.55, 1.0]
    if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: locs) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: bgRect.minX, y: bgRect.minY),
            end: CGPoint(x: bgRect.maxX, y: bgRect.maxY),
            options: []
        )
    }

    // Soft radial luminous glow in upper right
    let glowColors = [
        CGColor(srgbRed: 0.62, green: 0.94, blue: 1.0, alpha: 0.36),
        CGColor(srgbRed: 0.62, green: 0.94, blue: 1.0, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0, 1]) {
        let center = CGPoint(x: bgRect.maxX * 0.82, y: bgRect.maxY * 0.82)
        ctx.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: bgRect.width * 0.6, options: [])
    }
    ctx.restoreGState()

    // Subtle glass rim
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.28))
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.addPath(bgPath)
    ctx.strokePath()

    // Inner magnetic split-pane composition (1 left tall pane + 2 stacked right panes)
    let pad = s * 0.23
    let gap = s * 0.052
    let gridRect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let tileRadius = s * 0.050

    let leftW = (gridRect.width - gap) * 0.48
    let rightW = gridRect.width - gap - leftW
    let rightH = (gridRect.height - gap) * 0.5

    // Note: CoreGraphics origin is bottom-left
    let leftPane = CGRect(x: gridRect.minX, y: gridRect.minY, width: leftW, height: gridRect.height)
    let topRightPane = CGRect(x: gridRect.minX + leftW + gap, y: gridRect.minY + rightH + gap, width: rightW, height: rightH)
    let bottomRightPane = CGRect(x: gridRect.minX + leftW + gap, y: gridRect.minY, width: rightW, height: rightH)

    // Left hero window pane (crisp frosted white)
    let leftPath = CGPath(roundedRect: leftPane, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)
    ctx.setFillColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.96))
    ctx.addPath(leftPath)
    ctx.fillPath()

    // Subtle window traffic-light accent dots on top-left of hero pane (only visible at >= 64px)
    if size >= 64 {
        let dotR = s * 0.016
        let dotY = leftPane.maxY - s * 0.055
        let startX = leftPane.minX + s * 0.055
        let dotColors: [CGColor] = [
            CGColor(srgbRed: 0.20, green: 0.45, blue: 0.90, alpha: 0.45),
            CGColor(srgbRed: 0.20, green: 0.45, blue: 0.90, alpha: 0.28)
        ]
        for (idx, dc) in dotColors.enumerated() {
            let cx = startX + CGFloat(idx) * dotR * 2.9
            ctx.setFillColor(dc)
            ctx.fillEllipse(in: CGRect(x: cx - dotR, y: dotY - dotR, width: dotR * 2, height: dotR * 2))
        }
    }

    // Top-right pane (translucent glass highlight)
    let topRightPath = CGPath(roundedRect: topRightPane, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)
    ctx.setFillColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.56))
    ctx.addPath(topRightPath)
    ctx.fillPath()
    ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.72))
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.addPath(topRightPath)
    ctx.strokePath()

    // Bottom-right pane (snapping target dashed-feel glass frame with bright glow)
    let bottomRightPath = CGPath(roundedRect: bottomRightPane, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)
    ctx.setFillColor(CGColor(srgbRed: 0.45, green: 0.92, blue: 1.0, alpha: 0.30))
    ctx.addPath(bottomRightPath)
    ctx.fillPath()
    ctx.setStrokeColor(CGColor(srgbRed: 0.85, green: 0.98, blue: 1.0, alpha: 0.95))
    ctx.setLineWidth(max(1.2, s * 0.022))
    ctx.addPath(bottomRightPath)
    ctx.strokePath()

    return ctx.makeImage()
}

let specs: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, name) in specs {
    guard let img = renderIcon(size: px) else { continue }
    let outURL = iconsetDir.appendingPathComponent(name)
    guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else { continue }
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
}
print("Generated iconset in \(iconsetDir.path)")
