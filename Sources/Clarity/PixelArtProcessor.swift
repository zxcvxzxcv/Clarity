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

    var luminance: Double {
        0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b)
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
        case .rpg:
            // Endesga-inspired rich 24-color RPG pixel art palette
            return [
                0x181425, 0x262B44, 0x3A4466, 0x5A6988, 0x8B9BB4, 0xC0CBDC, 0xFFFFFF,
                0x3E2731, 0x733E39, 0xB86F50, 0xE4A672, 0xEAD4AA,
                0x9E2835, 0xE43B44, 0xF77622, 0xFEAE34, 0xFEE761,
                0x193C3E, 0x265C42, 0x3E8948, 0x63C74D,
                0x124E89, 0x0095E9, 0x2CE8F5
            ].map(RGBColor.init)
        case .gameboy:
            return [0x0F380F, 0x306230, 0x8BAC0F, 0x9BBC0F].map(RGBColor.init)
        case .mono:
            return [0x0E0E10, 0x4E4E54, 0xA4A4AC, 0xF2F2F5].map(RGBColor.init)
        case .retro8Bit:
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
        outlineStrength: Double,
        stylizeStrength: Double,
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

        // 1. Sample at 2x dot grid so we can preserve crisp edges without mosaic blur
        let hiW = min(gridW * 2, srcW)
        let hiH = min(gridH * 2, srcH)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard var hiPixels = drawRGBA(source, width: hiW, height: hiH, colorSpace: colorSpace) else {
            return nil
        }

        // 2. Edge-preserving bilateral smoothing on the 2x grid (removes photo grain, keeps crisp shapes)
        if stylizeStrength > 0.05 {
            hiPixels = bilateralSmooth(hiPixels, width: hiW, height: hiH, strength: stylizeStrength)
        }

        // 3. Medoid downsample (2x -> 1x dot grid): picks dominant edge-side color instead of muddy average
        var gridPixels = medoidDownsample(from: hiPixels, srcW: hiW, srcH: hiH, dstW: gridW, dstH: gridH)

        // 4. Pixel-art contrast S-curve + saturation lift (separates colors into clean art ramps)
        if stylizeStrength > 0.01 {
            applyPixelArtColorPop(&gridPixels, strength: stylizeStrength)
        }

        // 5. Compute Sobel luminance edge map BEFORE quantization for crisp 1px pixel-art outlines
        let edgeMap: [Double]
        if outlineStrength > 0.02 {
            edgeMap = computeSobelEdges(gridPixels, width: gridW, height: gridH)
        } else {
            edgeMap = []
        }

        // 6. Build palette: K-Means++ adaptive quantization for .auto, curated game palettes otherwise
        let palette: [RGBColor]
        if palettePreset == .auto {
            palette = buildKMeansPalette(from: gridPixels, k: max(min(colorCount, 64), 3))
        } else {
            palette = paletteColors(for: palettePreset)
        }
        guard !palette.isEmpty else { return nil }

        // Darkest palette ink color for outline snapping
        let darkestPaletteColor = palette.min(by: { $0.luminance < $1.luminance }) ?? RGBColor(r: 18, g: 18, b: 24)

        // 7. Quantize each dot to palette index with optional ordered dithering
        var paletteIndices = [Int](repeating: -1, count: gridW * gridH)
        var alphas = [UInt8](repeating: 255, count: gridW * gridH)
        let spread = ditherStrength * (palette.count <= 8 ? 50.0 : (palette.count <= 16 ? 34.0 : 22.0))

        for y in 0..<gridH {
            let bayerRow = bayer4x4[y & 3]
            for x in 0..<gridW {
                let pIdx = y * gridW + x
                let off = pIdx * 4
                let a = gridPixels[off + 3]
                alphas[pIdx] = a
                if a < 24 {
                    paletteIndices[pIdx] = -1
                    continue
                }

                let dither = bayerRow[x & 3] * spread
                let r = clampByte(Double(gridPixels[off]) + dither)
                let g = clampByte(Double(gridPixels[off + 1]) + dither)
                let b = clampByte(Double(gridPixels[off + 2]) + dither)

                paletteIndices[pIdx] = nearestColorIndex(r: r, g: g, b: b, in: palette)
            }
        }

        // 8. Despeckle isolated 1-pixel noise so color regions form clean artist-like clusters
        if stylizeStrength > 0.25 && ditherStrength < 0.35 {
            despeckleClusters(&paletteIndices, width: gridW, height: gridH)
        }

        // 9. Write quantized pixels + crisp 1px tinted ink outlines
        var outPixels = [UInt8](repeating: 0, count: gridW * gridH * 4)
        // Higher outlineStrength lowers the edge threshold so more clean 1px outlines appear
        let edgeThreshold = 1.0 - outlineStrength * 0.72 // range ~0.28 ... 0.98

        for y in 0..<gridH {
            for x in 0..<gridW {
                let pIdx = y * gridW + x
                let off = pIdx * 4
                let palIdx = paletteIndices[pIdx]
                if palIdx < 0 {
                    outPixels[off] = 0
                    outPixels[off + 1] = 0
                    outPixels[off + 2] = 0
                    outPixels[off + 3] = 0
                    continue
                }

                var color = palette[palIdx]

                // Apply 1px dark ink outline on strong silhouette boundaries
                if !edgeMap.isEmpty {
                    let edgeVal = edgeMap[pIdx]
                    if edgeVal > edgeThreshold {
                        // Tint-preserve outline: darken local color toward darkest ink rather than harsh flat black
                        let inkMix = min(0.55 + outlineStrength * 0.42, 0.92)
                        let tr = Int((Double(color.r) * (1.0 - inkMix) + Double(darkestPaletteColor.r) * inkMix).rounded())
                        let tg = Int((Double(color.g) * (1.0 - inkMix) + Double(darkestPaletteColor.g) * inkMix).rounded())
                        let tb = Int((Double(color.b) * (1.0 - inkMix) + Double(darkestPaletteColor.b) * inkMix).rounded())
                        if palettePreset == .auto {
                            // Rich deep tinted outline matching the photo's hue
                            color = RGBColor(r: max(tr, 8), g: max(tg, 8), b: max(tb, 12))
                        } else {
                            // Snap outline to fixed game palette so retro palettes stay 100% authentic
                            let snappedIdx = nearestColorIndex(r: tr, g: tg, b: tb, in: palette)
                            color = palette[snappedIdx]
                        }
                    }
                }

                let a = alphas[pIdx]
                if a < 255 {
                    let s = Double(a) / 255.0
                    outPixels[off] = UInt8(Int((Double(color.r) * s).rounded()))
                    outPixels[off + 1] = UInt8(Int((Double(color.g) * s).rounded()))
                    outPixels[off + 2] = UInt8(Int((Double(color.b) * s).rounded()))
                    outPixels[off + 3] = a
                } else {
                    outPixels[off] = UInt8(color.r)
                    outPixels[off + 1] = UInt8(color.g)
                    outPixels[off + 2] = UInt8(color.b)
                    outPixels[off + 3] = 255
                }
            }
        }

        // 10. Create tiny crisp CGImage and nearest-neighbor upscale to full dimensions
        let bytesPerRow = gridW * 4
        let smallData = Data(outPixels)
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

        // 11. Optional crisp dot grid lines
        if showGrid {
            let cellW = CGFloat(srcW) / CGFloat(gridW)
            let cellH = CGFloat(srcH) / CGFloat(gridH)
            if min(cellW, cellH) >= 4.0 {
                outCtx.setStrokeColor(CGColor(gray: 0.0, alpha: 0.24))
                let lineW = max(min(cellW, cellH) * 0.055, 1.0)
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

    // MARK: - Step Helpers

    private static func drawRGBA(_ image: CGImage, width: Int, height: Int, colorSpace: CGColorSpace) -> [UInt8]? {
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)
        let ok: Bool = buffer.withUnsafeMutableBytes { raw in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(
                    data: ptr,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }

        // Unpremultiply once so all downstream color math works in straight RGB
        for i in stride(from: 0, to: buffer.count, by: 4) {
            let a = buffer[i + 3]
            if a > 0 && a < 255 {
                let inv = 255.0 / Double(a)
                buffer[i] = UInt8(min(Int((Double(buffer[i]) * inv).rounded()), 255))
                buffer[i + 1] = UInt8(min(Int((Double(buffer[i + 1]) * inv).rounded()), 255))
                buffer[i + 2] = UInt8(min(Int((Double(buffer[i + 2]) * inv).rounded()), 255))
            }
        }
        return buffer
    }

    /// 3x3 edge-preserving bilateral filter to flatten noisy photo texture while keeping sharp silhouettes.
    private static func bilateralSmooth(_ input: [UInt8], width: Int, height: Int, strength: Double) -> [UInt8] {
        var current = input
        var next = input
        let passes = strength > 0.55 ? 2 : 1
        let rangeSigmaSq = (28.0 + strength * 26.0) * (28.0 + strength * 26.0) * 3.0

        for _ in 0..<passes {
            for y in 0..<height {
                let y0 = max(y - 1, 0)
                let y1 = min(y + 1, height - 1)
                for x in 0..<width {
                    let cOff = (y * width + x) * 4
                    let ca = current[cOff + 3]
                    if ca < 16 { continue }
                    let cr = Double(current[cOff])
                    let cg = Double(current[cOff + 1])
                    let cb = Double(current[cOff + 2])

                    var wSum = 0.0
                    var rSum = 0.0
                    var gSum = 0.0
                    var bSum = 0.0

                    let x0 = max(x - 1, 0)
                    let x1 = min(x + 1, width - 1)

                    for ny in y0...y1 {
                        for nx in x0...x1 {
                            let nOff = (ny * width + nx) * 4
                            if current[nOff + 3] < 16 { continue }
                            let nr = Double(current[nOff])
                            let ng = Double(current[nOff + 1])
                            let nb = Double(current[nOff + 2])
                            let dr = nr - cr
                            let dg = ng - cg
                            let db = nb - cb
                            let distSq = dr * dr + dg * dg + db * db
                            let spatial = (nx == x && ny == y) ? 1.5 : ((nx == x || ny == y) ? 1.0 : 0.7)
                            let w = spatial * exp(-distSq / rangeSigmaSq)
                            wSum += w
                            rSum += nr * w
                            gSum += ng * w
                            bSum += nb * w
                        }
                    }

                    if wSum > 0 {
                        next[cOff] = UInt8(clampByte(rSum / wSum))
                        next[cOff + 1] = UInt8(clampByte(gSum / wSum))
                        next[cOff + 2] = UInt8(clampByte(bSum / wSum))
                    }
                }
            }
            current = next
        }
        return current
    }

    /// Downsamples 2x -> 1x by choosing the medoid pixel in each block (avoids muddy blended edge pixels!).
    private static func medoidDownsample(from src: [UInt8], srcW: Int, srcH: Int, dstW: Int, dstH: Int) -> [UInt8] {
        var dst = [UInt8](repeating: 0, count: dstW * dstH * 4)
        let scaleX = Double(srcW) / Double(dstW)
        let scaleY = Double(srcH) / Double(dstH)

        var candidates: [(r: Int, g: Int, b: Int, a: UInt8)] = []
        candidates.reserveCapacity(9)

        for dy in 0..<dstH {
            let sy0 = Int(floor(Double(dy) * scaleY))
            let sy1 = min(max(Int(ceil(Double(dy + 1) * scaleY)) - 1, sy0), srcH - 1)

            for dx in 0..<dstW {
                let sx0 = Int(floor(Double(dx) * scaleX))
                let sx1 = min(max(Int(ceil(Double(dx + 1) * scaleX)) - 1, sx0), srcW - 1)

                candidates.removeAll(keepingCapacity: true)
                for sy in sy0...sy1 {
                    for sx in sx0...sx1 {
                        let off = (sy * srcW + sx) * 4
                        candidates.append((Int(src[off]), Int(src[off + 1]), Int(src[off + 2]), src[off + 3]))
                    }
                }

                let dstOff = (dy * dstW + dx) * 4
                if candidates.count == 1 {
                    let c = candidates[0]
                    dst[dstOff] = UInt8(c.r)
                    dst[dstOff + 1] = UInt8(c.g)
                    dst[dstOff + 2] = UInt8(c.b)
                    dst[dstOff + 3] = c.a
                } else {
                    // Pick the medoid candidate (minimizes sum of perceptual distances to peers)
                    var bestIdx = 0
                    var bestScore = Int.max
                    for i in 0..<candidates.count {
                        let ci = candidates[i]
                        var score = 0
                        for j in 0..<candidates.count where i != j {
                            let cj = candidates[j]
                            let dr = ci.r - cj.r
                            let dg = ci.g - cj.g
                            let db = ci.b - cj.b
                            score += 2 * dr * dr + 4 * dg * dg + 3 * db * db
                        }
                        if score < bestScore {
                            bestScore = score
                            bestIdx = i
                        }
                    }
                    let chosen = candidates[bestIdx]
                    dst[dstOff] = UInt8(chosen.r)
                    dst[dstOff + 1] = UInt8(chosen.g)
                    dst[dstOff + 2] = UInt8(chosen.b)
                    dst[dstOff + 3] = chosen.a
                }
            }
        }
        return dst
    }

    /// Boosts saturation and applies a gentle contrast curve so colors separate into vivid pixel-art ramps.
    private static func applyPixelArtColorPop(_ pixels: inout [UInt8], strength: Double) {
        let contrast = 1.0 + strength * 0.24
        let satBoost = 1.0 + strength * 0.34

        for i in stride(from: 0, to: pixels.count, by: 4) {
            if pixels[i + 3] < 16 { continue }
            var r = Double(pixels[i]) / 255.0
            var g = Double(pixels[i + 1]) / 255.0
            var b = Double(pixels[i + 2]) / 255.0

            // Contrast around mid-gray
            r = (r - 0.5) * contrast + 0.5
            g = (g - 0.5) * contrast + 0.5
            b = (b - 0.5) * contrast + 0.5

            // Saturation lift around luminance
            let lum = 0.299 * r + 0.587 * g + 0.114 * b
            r = lum + (r - lum) * satBoost
            g = lum + (g - lum) * satBoost
            b = lum + (b - lum) * satBoost

            pixels[i] = UInt8(clampByte(r * 255.0))
            pixels[i + 1] = UInt8(clampByte(g * 255.0))
            pixels[i + 2] = UInt8(clampByte(b * 255.0))
        }
    }

    /// Sobel edge magnitude normalized to [0, 1] for crisp 1px pixel-art outlines.
    private static func computeSobelEdges(_ pixels: [UInt8], width: Int, height: Int) -> [Double] {
        var lum = [Double](repeating: 0, count: width * height)
        for i in 0..<(width * height) {
            let off = i * 4
            lum[i] = (0.299 * Double(pixels[off]) + 0.587 * Double(pixels[off + 1]) + 0.114 * Double(pixels[off + 2])) / 255.0
        }

        var edges = [Double](repeating: 0, count: width * height)
        guard width >= 3, height >= 3 else { return edges }

        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let tl = lum[(y - 1) * width + (x - 1)]
                let tc = lum[(y - 1) * width + x]
                let tr = lum[(y - 1) * width + (x + 1)]
                let ml = lum[y * width + (x - 1)]
                let mr = lum[y * width + (x + 1)]
                let bl = lum[(y + 1) * width + (x - 1)]
                let bc = lum[(y + 1) * width + x]
                let br = lum[(y + 1) * width + (x + 1)]

                let gx = -tl + tr - 2.0 * ml + 2.0 * mr - bl + br
                let gy = -tl - 2.0 * tc - tr + bl + 2.0 * bc + br
                let mag = min(hypot(gx, gy) / 1.8, 1.0)
                edges[y * width + x] = mag
            }
        }
        return edges
    }

    /// Removes isolated single-pixel speckles so flat surfaces look cleanly hand-pixeled.
    private static func despeckleClusters(_ indices: inout [Int], width: Int, height: Int) {
        guard width >= 3, height >= 3 else { return }
        let snapshot = indices

        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let idx = y * width + x
                let center = snapshot[idx]
                if center < 0 { continue }

                let up = snapshot[(y - 1) * width + x]
                let down = snapshot[(y + 1) * width + x]
                let left = snapshot[y * width + (x - 1)]
                let right = snapshot[y * width + (x + 1)]

                // If center matches none of its 4 cardinal neighbors, replace with majority neighbor
                if center != up && center != down && center != left && center != right {
                    let neighbors = [up, down, left, right].filter { $0 >= 0 }
                    if neighbors.count >= 3 {
                        var counts: [Int: Int] = [:]
                        for n in neighbors { counts[n, default: 0] += 1 }
                        if let (majority, freq) = counts.max(by: { $0.value < $1.value }), freq >= 2 {
                            indices[idx] = majority
                        }
                    }
                }
            }
        }
    }

    // MARK: - K-Means++ Perceptual Color Quantization

    private static func buildKMeansPalette(from pixels: [UInt8], k: Int) -> [RGBColor] {
        let total = pixels.count / 4
        let step = max(total / 4096, 1)
        var samples: [RGBColor] = []
        samples.reserveCapacity(min(total, 4096))

        var i = 0
        while i < total {
            let off = i * 4
            if pixels[off + 3] >= 24 {
                samples.append(RGBColor(r: Int(pixels[off]), g: Int(pixels[off + 1]), b: Int(pixels[off + 2])))
            }
            i += step
        }

        guard !samples.isEmpty else {
            return [RGBColor(r: 0, g: 0, b: 0), RGBColor(r: 255, g: 255, b: 255)]
        }

        let targetK = min(k, samples.count)

        // Deterministic K-Means++ farthest-point initialization (guarantees key accents & highlights!)
        var centroids: [RGBColor] = []
        centroids.reserveCapacity(targetK)

        // Start with darkest-to-average anchor for crisp shadow reproduction
        let first = samples.min(by: { $0.luminance < $1.luminance }) ?? samples[0]
        centroids.append(first)

        var minDistSq = [Int](repeating: Int.max, count: samples.count)
        while centroids.count < targetK {
            let last = centroids.last!
            var farthestIdx = 0
            var farthestDist = -1

            for idx in 0..<samples.count {
                let d = perceptualDistSq(samples[idx], last)
                if d < minDistSq[idx] {
                    minDistSq[idx] = d
                }
                if minDistSq[idx] > farthestDist {
                    farthestDist = minDistSq[idx]
                    farthestIdx = idx
                }
            }

            if farthestDist <= 0 { break }
            centroids.append(samples[farthestIdx])
        }

        // 10 Lloyd refinement iterations
        let actualK = centroids.count
        var sumR = [Int](repeating: 0, count: actualK)
        var sumG = [Int](repeating: 0, count: actualK)
        var sumB = [Int](repeating: 0, count: actualK)
        var counts = [Int](repeating: 0, count: actualK)

        for _ in 0..<10 {
            for c in 0..<actualK {
                sumR[c] = 0; sumG[c] = 0; sumB[c] = 0; counts[c] = 0
            }

            for s in samples {
                let best = nearestColorIndex(r: s.r, g: s.g, b: s.b, in: centroids)
                sumR[best] += s.r
                sumG[best] += s.g
                sumB[best] += s.b
                counts[best] += 1
            }

            var moved = false
            for c in 0..<actualK where counts[c] > 0 {
                let nr = sumR[c] / counts[c]
                let ng = sumG[c] / counts[c]
                let nb = sumB[c] / counts[c]
                let nextColor = RGBColor(r: nr, g: ng, b: nb)
                if nextColor != centroids[c] {
                    centroids[c] = nextColor
                    moved = true
                }
            }
            if !moved { break }
        }

        return centroids
    }

    @inline(__always)
    private static func perceptualDistSq(_ a: RGBColor, _ b: RGBColor) -> Int {
        let dr = a.r - b.r
        let dg = a.g - b.g
        let db = a.b - b.b
        return 2 * dr * dr + 4 * dg * dg + 3 * db * db
    }

    @inline(__always)
    private static func nearestColorIndex(r: Int, g: Int, b: Int, in palette: [RGBColor]) -> Int {
        var bestIdx = 0
        var bestDist = Int.max
        for idx in 0..<palette.count {
            let c = palette[idx]
            let dr = r - c.r
            let dg = g - c.g
            let db = b - c.b
            let dist = 2 * dr * dr + 4 * dg * dg + 3 * db * db
            if dist < bestDist {
                bestDist = dist
                bestIdx = idx
                if dist == 0 { break }
            }
        }
        return bestIdx
    }

    @inline(__always)
    private static func clampByte(_ val: Double) -> Int {
        min(max(Int(val.rounded()), 0), 255)
    }
}
