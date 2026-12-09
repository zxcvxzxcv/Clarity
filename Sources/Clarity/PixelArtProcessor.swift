import CoreGraphics
import Foundation

struct RGBColor: Equatable, Sendable {
    let r: Int
    let g: Int
    let b: Int

    init(_ hex: UInt32) {
        self.r = Int((hex >> 16) & 0xFF)
        self.g = Int((hex >> 8) & 0xFF)
        self.b = Int(hex & 0xFF)
    }

    init(r: Int, g: Int, b: Int) {
        self.r = r
        self.g = g
        self.b = b
    }
}

enum PixelArtProcessor {
    // 4x4 Bayer threshold matrix normalized to [-0.5, +0.5]
    private static let bayer4x4: [[Double]] = [
        [ 0.0/16.0 - 0.5,  8.0/16.0 - 0.5,  2.0/16.0 - 0.5, 10.0/16.0 - 0.5],
        [12.0/16.0 - 0.5,  4.0/16.0 - 0.5, 14.0/16.0 - 0.5,  6.0/16.0 - 0.5],
        [ 3.0/16.0 - 0.5, 11.0/16.0 - 0.5,  1.0/16.0 - 0.5,  9.0/16.0 - 0.5],
        [15.0/16.0 - 0.5,  7.0/16.0 - 0.5, 13.0/16.0 - 0.5,  5.0/16.0 - 0.5]
    ]

    static func paletteColors(for preset: PixelPalettePreset) -> [RGBColor] {
        switch preset {
        case .auto:
            return []
        case .gameboy:
            return [0x0F380F, 0x306230, 0x8BAC0F, 0x9BBC0F].map(RGBColor.init)
        case .mono:
            return [0x0E0E10, 0x4E4E54, 0xA4A4AC, 0xF2F2F5].map(RGBColor.init)
        case .retro8Bit:
            // PICO-8 inspired classic 16-color palette
            return [
                0x000000, 0x1D2B53, 0x7E2553, 0x008751,
                0xAB5236, 0x5F574F, 0xC2C3C7, 0xFFF1E8,
                0xFF004D, 0xFFA300, 0xFFEC27, 0x00E436,
                0x29ADFF, 0x83769C, 0xFF77A8, 0xFFCCAA
            ].map(RGBColor.init)
        case .pastel:
            return [
                0x2B2D42, 0x5C5D72, 0x8D99AE, 0xEDF2F4,
                0xF7D1CD, 0xE8C2CA, 0xD1B3C4, 0xB392AC,
                0xA2D2FF, 0xBDE0FE, 0xCDB4DB, 0xFFC8DD,
                0xFFAFCC, 0xFDE4CF, 0xCFBAF0, 0xB9FBC0
            ].map(RGBColor.init)
        case .cyber:
            return [
                0x0A0814, 0x1B1330, 0x381D52, 0x6A2678,
                0xB52B8A, 0xFF3E8A, 0xFF9F68, 0xFFE69A,
                0x0D3B5E, 0x117A9B, 0x1EE3CF, 0xE8F9FD
            ].map(RGBColor.init)
        }
    }

    static func apply(
        to source: CGImage,
        resolution: Int,
        palettePreset: PixelPalettePreset,
        colorCount: Int,
        ditherStrength: Double,
        showGrid: Bool
    ) -> CGImage? {
        let srcW = source.width
        let srcH = source.height
        guard srcW > 0, srcH > 0 else { return nil }

        let targetLongest = min(max(resolution, 16), max(srcW, srcH))
        let gridW: Int
        let gridH: Int
        if srcW >= srcH {
            gridW = targetLongest
            gridH = max(Int((Double(srcH) * Double(targetLongest) / Double(srcW)).rounded()), 1)
        } else {
            gridH = targetLongest
            gridW = max(Int((Double(srcW) * Double(targetLongest) / Double(srcH)).rounded()), 1)
        }

        // 1. Area-average downsample into gridW x gridH RGBA8 buffer
        let bytesPerRow = gridW * 4
        var pixels = [UInt8](repeating: 0, count: gridH * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        let didDraw: Bool = pixels.withUnsafeMutableBytes { rawBuf in
            guard let basePtr = rawBuf.baseAddress,
                  let ctx = CGContext(
                    data: basePtr,
                    width: gridW,
                    height: gridH,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .medium
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: gridW, height: gridH))
            return true
        }
        guard didDraw else { return nil }

        // 2. Determine target palette (Median-Cut for .auto, fixed for retro presets)
        let palette: [RGBColor]
        if palettePreset == .auto {
            palette = buildMedianCutPalette(from: pixels, maxColors: max(min(colorCount, 64), 2))
        } else {
            palette = paletteColors(for: palettePreset)
        }
        guard !palette.isEmpty else { return nil }

        // 3. Apply 4x4 Bayer ordered dithering + perceptual nearest-color quantization
        let spread = ditherStrength * (palette.count <= 8 ? 58.0 : (palette.count <= 16 ? 42.0 : 28.0))
        for y in 0..<gridH {
            let bayerRow = bayer4x4[y & 3]
            for x in 0..<gridW {
                let offset = (y * gridW + x) * 4
                let a = pixels[offset + 3]
                if a < 16 {
                    pixels[offset] = 0
                    pixels[offset + 1] = 0
                    pixels[offset + 2] = 0
                    pixels[offset + 3] = 0
                    continue
                }

                // Unpremultiply if needed
                let rIn: Double
                let gIn: Double
                let bIn: Double
                if a < 255 {
                    let invA = 255.0 / Double(a)
                    rIn = min(Double(pixels[offset]) * invA, 255.0)
                    gIn = min(Double(pixels[offset + 1]) * invA, 255.0)
                    bIn = min(Double(pixels[offset + 2]) * invA, 255.0)
                } else {
                    rIn = Double(pixels[offset])
                    gIn = Double(pixels[offset + 1])
                    bIn = Double(pixels[offset + 2])
                }

                let ditherOffset = bayerRow[x & 3] * spread
                let r = min(max(Int((rIn + ditherOffset).rounded()), 0), 255)
                let g = min(max(Int((gIn + ditherOffset).rounded()), 0), 255)
                let b = min(max(Int((bIn + ditherOffset).rounded()), 0), 255)

                let matched = nearestColor(r: r, g: g, b: b, in: palette)
                if a < 255 {
                    let scaleA = Double(a) / 255.0
                    pixels[offset] = UInt8(Int((Double(matched.r) * scaleA).rounded()))
                    pixels[offset + 1] = UInt8(Int((Double(matched.g) * scaleA).rounded()))
                    pixels[offset + 2] = UInt8(Int((Double(matched.b) * scaleA).rounded()))
                } else {
                    pixels[offset] = UInt8(matched.r)
                    pixels[offset + 1] = UInt8(matched.g)
                    pixels[offset + 2] = UInt8(matched.b)
                }
            }
        }

        // 4. Create crisp tiny pixel-art CGImage
        let smallData = Data(pixels)
        guard let provider = CGDataProvider(data: smallData as CFData),
              let tinyCG = CGImage(
                width: gridW,
                height: gridH,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            return nil
        }

        // 5. Nearest-neighbor upscale back to full image dimensions
        guard let outCtx = CGContext(
            data: nil,
            width: srcW,
            height: srcH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return tinyCG
        }

        outCtx.interpolationQuality = .none
        outCtx.setShouldAntialias(false)
        outCtx.draw(tinyCG, in: CGRect(x: 0, y: 0, width: srcW, height: srcH))

        // 6. Optional subtle dot grid lines
        if showGrid {
            let cellW = CGFloat(srcW) / CGFloat(gridW)
            let cellH = CGFloat(srcH) / CGFloat(gridH)
            if min(cellW, cellH) >= 4.0 {
                outCtx.setStrokeColor(CGColor(gray: 0.0, alpha: 0.24))
                let lineW = max(min(cellW, cellH) * 0.06, 1.0)
                outCtx.setLineWidth(lineW)
                for col in 1..<gridW {
                    let x = (CGFloat(col) * cellW).rounded()
                    outCtx.move(to: CGPoint(x: x, y: 0))
                    outCtx.addLine(to: CGPoint(x: x, y: CGFloat(srcH)))
                }
                for row in 1..<gridH {
                    let y = (CGFloat(row) * cellH).rounded()
                    outCtx.move(to: CGPoint(x: 0, y: y))
                    outCtx.addLine(to: CGPoint(x: CGFloat(srcW), y: y))
                }
                outCtx.strokePath()
            }
        }

        return outCtx.makeImage()
    }

    // MARK: - Perceptual Nearest Color & Median-Cut Quantization

    private static func nearestColor(r: Int, g: Int, b: Int, in palette: [RGBColor]) -> RGBColor {
        var best = palette[0]
        var bestDist = Int.max
        for c in palette {
            let dr = r - c.r
            let dg = g - c.g
            let db = b - c.b
            // Weighted perceptual RGB distance
            let dist = 2 * dr * dr + 4 * dg * dg + 3 * db * db
            if dist < bestDist {
                bestDist = dist
                best = c
                if dist == 0 { break }
            }
        }
        return best
    }

    private struct ColorBucket {
        var colors: [RGBColor]

        var maxChannelRange: (channel: Int, range: Int) {
            var minR = 255, maxR = 0
            var minG = 255, maxG = 0
            var minB = 255, maxB = 0
            for c in colors {
                if c.r < minR { minR = c.r }; if c.r > maxR { maxR = c.r }
                if c.g < minG { minG = c.g }; if c.g > maxG { maxG = c.g }
                if c.b < minB { minB = c.b }; if c.b > maxB { maxB = c.b }
            }
            let rRange = maxR - minR
            let gRange = maxG - minG
            let bRange = maxB - minB
            if gRange >= rRange && gRange >= bRange { return (1, gRange) }
            if rRange >= gRange && rRange >= bRange { return (0, rRange) }
            return (2, bRange)
        }

        var averageColor: RGBColor {
            guard !colors.isEmpty else { return RGBColor(r: 0, g: 0, b: 0) }
            var sumR = 0, sumG = 0, sumB = 0
            for c in colors {
                sumR += c.r
                sumG += c.g
                sumB += c.b
            }
            let n = colors.count
            return RGBColor(r: sumR / n, g: sumG / n, b: sumB / n)
        }
    }

    private static func buildMedianCutPalette(from pixels: [UInt8], maxColors: Int) -> [RGBColor] {
        let totalPixels = pixels.count / 4
        let strideStep = max(totalPixels / 8192, 1)
        var samples: [RGBColor] = []
        samples.reserveCapacity(min(totalPixels, 8192))

        var idx = 0
        while idx < totalPixels {
            let off = idx * 4
            if pixels[off + 3] >= 16 {
                samples.append(RGBColor(r: Int(pixels[off]), g: Int(pixels[off + 1]), b: Int(pixels[off + 2])))
            }
            idx += strideStep
        }

        guard !samples.isEmpty else {
            return [RGBColor(r: 0, g: 0, b: 0), RGBColor(r: 255, g: 255, b: 255)]
        }

        var buckets = [ColorBucket(colors: samples)]
        while buckets.count < maxColors {
            // Find splittable bucket with largest color channel range
            var bestIdx: Int?
            var bestRange = 0
            var bestChannel = 0
            for i in buckets.indices {
                guard buckets[i].colors.count >= 2 else { continue }
                let (ch, range) = buckets[i].maxChannelRange
                if range > bestRange {
                    bestRange = range
                    bestChannel = ch
                    bestIdx = i
                }
            }

            guard let splitIdx = bestIdx, bestRange > 0 else { break }

            var target = buckets.remove(at: splitIdx)
            switch bestChannel {
            case 0: target.colors.sort { $0.r < $1.r }
            case 1: target.colors.sort { $0.g < $1.g }
            default: target.colors.sort { $0.b < $1.b }
            }

            let mid = target.colors.count / 2
            let left = Array(target.colors[..<mid])
            let right = Array(target.colors[mid...])
            if !left.isEmpty { buckets.append(ColorBucket(colors: left)) }
            if !right.isEmpty { buckets.append(ColorBucket(colors: right)) }
        }

        return buckets.map(\.averageColor)
    }
}
