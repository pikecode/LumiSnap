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

    // Draw in a 1024-unit square, with positive Y pointing up.
    let scale = s / 1024
    ctx.scaleBy(x: scale, y: scale)
    let compact = size <= 32
    func pixel(_ n: CGFloat) -> CGFloat { (n * scale).rounded() / scale }
    func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(rgb >> 16) / 255,
                green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }
    func gradient(_ colors: [CGColor], from start: CGPoint, to end: CGPoint) {
        let fill = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: nil)!
        ctx.drawLinearGradient(fill, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func glow(_ center: CGPoint, radius: CGFloat, rgb: Int, alpha: CGFloat) {
        let colors = [color(rgb, alpha), color(rgb, alpha * 0.4), color(rgb, 0)]
        let fill = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: nil)!
        ctx.drawRadialGradient(fill, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    // Keep the rim inside the silhouette. Shadows in a bitmap context use device pixels.
    func surface(_ path: CGPath, shadow: CGFloat, rim: CGFloat, draw: () -> Void) {
        if !compact {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -shadow * scale), blur: shadow * 1.8 * scale,
                          color: color(0x031452, 0.42))
            ctx.setFillColor(color(0x183FA6))
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        draw()
        if !compact {
            ctx.addPath(path)
            ctx.setLineWidth(rim * 2)
            ctx.replacePathWithStrokedPath()
            ctx.clip()
            let bounds = path.boundingBoxOfPath
            gradient([color(0xFFFFFF, 0.85), color(0xFFFFFF, 0.12), color(0xFFFFFF, 0.4)],
                     from: CGPoint(x: bounds.midX, y: bounds.maxY),
                     to: CGPoint(x: bounds.midX, y: bounds.minY))
        }
        ctx.restoreGState()
    }

    // Smooth corners with a longer transition into the straight edges.
    let base = CGMutablePath()
    let margin = compact ? pixel(88) : 100
    let half = 512 - margin
    base.move(to: CGPoint(x: 512, y: margin))
    for quadrant in 0..<4 {
        let transform = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: CGFloat(quadrant) * .pi / 2)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * half, y: y * half).applying(transform)
        }
        base.addLine(to: point(0.34, -1))
        base.addCurve(to: point(0.873, -0.873), control1: point(0.63, -1), control2: point(0.768, -0.978))
        base.addCurve(to: point(1, -0.34), control1: point(0.978, -0.768), control2: point(1, -0.63))
        base.addLine(to: point(1, 0))
    }
    base.closeSubpath()
    surface(base, shadow: 18, rim: 4) {
        gradient([color(0x119FFF), color(0x1655EF), color(0x191BA8)],
                 from: CGPoint(x: 280, y: 924), to: CGPoint(x: 720, y: 100))
        glow(CGPoint(x: 118, y: 868), radius: 565, rgb: 0x67F7FF, alpha: 0.78)
        glow(CGPoint(x: 860, y: 180), radius: 491, rgb: 0x974CFF, alpha: 0.74)
        glow(CGPoint(x: 735, y: 806), radius: 401, rgb: 0x293AEE, alpha: 0.56)
    }

    // Align both sides of every gutter independently at small sizes.
    let x = pixel(216), y = pixel(compact ? 220 : 240)
    let gap = max(1 / scale, pixel(38))
    let split = pixel(512 - gap / 2)
    let right = split + gap
    let radius: CGFloat = compact ? 48 : 58
    func pane(_ rect: CGRect, _ colors: [CGColor]) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        surface(path, shadow: 15, rim: 5) {
            gradient(colors, from: CGPoint(x: rect.minX, y: rect.maxY), to: CGPoint(x: rect.maxX, y: rect.minY))
            if !compact {
                // One continuous reflection across the three panes.
                ctx.setFillColor(color(0xFFFFFF, 0.22))
                ctx.fillEllipse(in: CGRect(x: -1040, y: 444, width: 2060, height: 1470))
            }
        }
    }
    pane(CGRect(x: x, y: y, width: split - x, height: 1024 - 2 * y),
         [color(0xFFFFFF), color(0xE3F4FF), color(0x96C6FF)])
    pane(CGRect(x: right, y: right, width: 1024 - x - right, height: 1024 - y - right),
         [color(0x9CFFFB), color(0x1DE5F9), color(0x0AABFF)])
    pane(CGRect(x: right, y: y, width: 1024 - x - right, height: split - y),
         [color(0xF6FFFF), color(0xD6E9FF), color(0xACBEFF)])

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
