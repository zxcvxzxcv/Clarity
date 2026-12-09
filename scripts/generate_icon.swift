#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_icns_path>\n", stderr)
    exit(1)
}

let outputICNS = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)

func renderIcon(size: Int) -> CGImage {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS icon safe inset (~10% padding)
    let inset = s * 0.085
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225

    // Subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.015), blur: s * 0.035, color: CGColor(gray: 0, alpha: 0.35))
    let bgPath = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.addPath(bgPath)
    ctx.setFillColor(CGColor(red: 0.08, green: 0.12, blue: 0.25, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    // Matte obsidian -> graphite -> brushed titanium monochrome gradient
    let colors = [
        CGColor(gray: 0.06, alpha: 1.0),
        CGColor(gray: 0.13, alpha: 1.0),
        CGColor(gray: 0.22, alpha: 1.0)
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.55, 1.0]
    let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations)!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: rect.minX, y: rect.minY),
        end: CGPoint(x: rect.maxX, y: rect.maxY),
        options: []
    )

    // Subtle cool silver radial sheen in top-right
    let glowColors = [
        CGColor(gray: 1.0, alpha: 0.14),
        CGColor(gray: 1.0, alpha: 0.0)
    ] as CFArray
    let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0])!
    ctx.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: rect.midX + rect.width * 0.18, y: rect.midY + rect.height * 0.18),
        startRadius: 0,
        endCenter: CGPoint(x: rect.midX + rect.width * 0.18, y: rect.midY + rect.height * 0.18),
        endRadius: rect.width * 0.55,
        options: []
    )

    // Subtle pixel grid on the left half (symbolizing upscaling from low-res -> crisp HD)
    ctx.saveGState()
    ctx.clip(to: CGRect(x: rect.minX, y: rect.minY, width: rect.width * 0.5, height: rect.height))
    let cell = rect.width / 10.0
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.06))
    for row in 0..<10 {
        for col in 0..<5 {
            if (row + col) % 2 == 0 {
                let cx = rect.minX + CGFloat(col) * cell
                let cy = rect.minY + CGFloat(row) * cell
                ctx.fill(CGRect(x: cx, y: cy, width: cell, height: cell))
            }
        }
    }
    ctx.restoreGState()

    // Crisp vertical split line (Before / After motif)
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.38))
    ctx.setLineWidth(max(s * 0.008, 1.0))
    ctx.move(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.12))
    ctx.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.12))
    ctx.strokePath()
    ctx.restoreGState()

    // Central 4-point AI Clarity Sparkle Star
    func drawSparkle(center: CGPoint, radius: CGFloat, alpha: CGFloat) {
        let path = CGMutablePath()
        let inner = radius * 0.24
        path.move(to: CGPoint(x: center.x, y: center.y + radius))
        path.addQuadCurve(to: CGPoint(x: center.x + radius, y: center.y), control: CGPoint(x: center.x + inner, y: center.y + inner))
        path.addQuadCurve(to: CGPoint(x: center.x, y: center.y - radius), control: CGPoint(x: center.x + inner, y: center.y - inner))
        path.addQuadCurve(to: CGPoint(x: center.x - radius, y: center.y), control: CGPoint(x: center.x - inner, y: center.y - inner))
        path.addQuadCurve(to: CGPoint(x: center.x, y: center.y + radius), control: CGPoint(x: center.x - inner, y: center.y + inner))
        path.closeSubpath()

        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: radius * 0.28, color: CGColor(gray: 1.0, alpha: 0.28))
        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: alpha))
        ctx.fillPath()
        ctx.restoreGState()
    }

    drawSparkle(center: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width * 0.27, alpha: 0.98)
    drawSparkle(center: CGPoint(x: rect.midX + rect.width * 0.24, y: rect.midY + rect.height * 0.22), radius: rect.width * 0.095, alpha: 0.88)
    drawSparkle(center: CGPoint(x: rect.midX - rect.width * 0.23, y: rect.midY - rect.height * 0.22), radius: rect.width * 0.065, alpha: 0.65)

    // Subtle glass top highlight
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(max(s * 0.012, 1.0))
    ctx.addPath(bgPath)
    ctx.strokePath()

    ctx.restoreGState()

    return ctx.makeImage()!
}

// Standard Apple ICNS PNG chunk types (OS X 10.7+ / macOS Retina)
let icnsChunks: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

var pngCache: [Int: Data] = [:]
var body = Data()

for (ostype, px) in icnsChunks {
    let pngData: Data
    if let cached = pngCache[px] {
        pngData = cached
    } else {
        let img = renderIcon(size: px)
        let rep = NSBitmapImageRep(cgImage: img)
        guard let encoded = rep.representation(using: .png, properties: [:]) else {
            fputs("Failed to encode \(px)px PNG\n", stderr)
            exit(1)
        }
        pngCache[px] = encoded
        pngData = encoded
    }

    var chunkSize = UInt32(8 + pngData.count).bigEndian
    body.append(contentsOf: ostype.utf8)
    withUnsafeBytes(of: &chunkSize) { body.append(contentsOf: $0) }
    body.append(pngData)
}

var icnsData = Data()
var totalSize = UInt32(8 + body.count).bigEndian
icnsData.append(contentsOf: "icns".utf8)
withUnsafeBytes(of: &totalSize) { icnsData.append(contentsOf: $0) }
icnsData.append(body)

try icnsData.write(to: outputICNS)
