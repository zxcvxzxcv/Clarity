import AppKit
import CoreImage
import Foundation
import ImageIO

final class EditorRenderer {
    static let shared = EditorRenderer()

    private let ciContext: CIContext

    private init() {
        self.ciContext = CIContext(options: [
            .workingColorSpace: CGColorSpaceCreateDeviceRGB(),
            .useSoftwareRenderer: false
        ])
    }

    /// Loads an EXIF-oriented CGImage from disk.
    func loadOrientedCGImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let rawW = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let rawH = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0
        let maxDim = max(rawW, rawH, 1)

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDim
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Creates a fast downscaled CGImage copy for responsive interactive editing.
    func makePreviewBase(from fullImage: CGImage, maxEdge: CGFloat = 1400) -> CGImage {
        let w = CGFloat(fullImage.width)
        let h = CGFloat(fullImage.height)
        let longest = max(w, h)
        guard longest > maxEdge else { return fullImage }

        let scale = maxEdge / longest
        let outW = max(Int((w * scale).rounded()), 1)
        let outH = max(Int((h * scale).rounded()), 1)

        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return fullImage
        }
        ctx.interpolationQuality = .high
        ctx.draw(fullImage, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        return ctx.makeImage() ?? fullImage
    }

    /// Computes output pixel dimensions after rotate, crop, and optional resize.
    func outputPixelSize(originalWidth: Int, originalHeight: Int, params: EditorParameters, includeResize: Bool = true) -> CGSize {
        let oddRotation = (params.rotationQuarterTurns % 2) != 0
        let rotW = CGFloat(oddRotation ? originalHeight : originalWidth)
        let rotH = CGFloat(oddRotation ? originalWidth : originalHeight)

        let croppedW = max((rotW * params.cropRect.width).rounded(), 1)
        let croppedH = max((rotH * params.cropRect.height).rounded(), 1)

        if includeResize && params.resizeEnabled && params.targetWidth > 0 && params.targetHeight > 0 {
            return CGSize(width: params.targetWidth, height: params.targetHeight)
        }
        return CGSize(width: croppedW, height: croppedH)
    }

    /// Renders the full or preview image.
    /// - Parameter applyCrop: Pass `false` when in the interactive Crop tab so the user sees the full frame under the crop handles.
    /// - Parameter includeTextAndBrush: Pass `false` when in the Crop tab if overlays are applied in cropped space.
    /// - Parameter applyResize: Pass `true` only for final export or export size estimation.
    func render(
        baseImage: CGImage,
        params: EditorParameters,
        applyCrop: Bool,
        includeTextAndBrush: Bool,
        applyResize: Bool
    ) -> CGImage? {
        var ci = CIImage(cgImage: baseImage)

        // 1. Rotation (clockwise in UI) & Flip
        ci = applyTransform(to: ci, turns: params.rotationQuarterTurns, flipH: params.flipHorizontal, flipV: params.flipVertical)

        // 2. Crop (top-left normalized -> CoreImage bottom-left pixel rect)
        if applyCrop && params.hasCrop {
            let ext = ci.extent
            let cropX = ext.origin.x + params.cropRect.minX * ext.width
            let cropW = max(params.cropRect.width * ext.width, 1)
            let cropH = max(params.cropRect.height * ext.height, 1)
            let cropY = ext.origin.y + (1.0 - params.cropRect.minY - params.cropRect.height) * ext.height
            let rect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH).integral
            ci = ci.cropped(to: rect)
            ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.origin.x, y: -ci.extent.origin.y))
        }

        // 3. One-click Filter Preset with intensity blend
        if params.filter != .none, let filterName = params.filter.ciFilterName, params.filterIntensity > 0.001 {
            if let filter = CIFilter(name: filterName) {
                filter.setValue(ci, forKey: kCIInputImageKey)
                if let filtered = filter.outputImage?.cropped(to: ci.extent) {
                    if params.filterIntensity >= 0.999 {
                        ci = filtered
                    } else if let blend = CIFilter(name: "CIDissolveTransition") {
                        blend.setValue(ci, forKey: kCIInputImageKey)
                        blend.setValue(filtered, forKey: kCIInputTargetImageKey)
                        blend.setValue(params.filterIntensity, forKey: kCIInputTimeKey)
                        if let mixed = blend.outputImage?.cropped(to: ci.extent) {
                            ci = mixed
                        }
                    }
                }
            }
        }

        // 3.5. Pixel Art Conversion (edge-preserving, K-Means++, 1px ink outline, despeckle)
        if params.pixelArtEnabled {
            if let prePixelCG = ciContext.createCGImage(ci, from: ci.extent),
               let pixelCG = PixelArtProcessor.apply(
                to: prePixelCG,
                resolution: params.pixelResolution,
                palettePreset: params.pixelPalette,
                colorCount: params.pixelColorCount,
                outlineStrength: params.pixelOutlineStrength,
                stylizeStrength: params.pixelStylize,
                ditherStrength: params.pixelDitherStrength,
                showGrid: params.pixelGridVisible
               ) {
                ci = CIImage(cgImage: pixelCG)
            }
        }

        // 4. Mosaic / Blur Brush Strokes
        if includeTextAndBrush && !params.brushStrokes.isEmpty {
            ci = applyBrushStrokes(to: ci, strokes: params.brushStrokes)
        }

        // 5. Optional Resize (for final export)
        if applyResize && params.resizeEnabled && params.targetWidth > 0 && params.targetHeight > 0 {
            let ext = ci.extent
            let sx = CGFloat(params.targetWidth) / max(ext.width, 1)
            let sy = CGFloat(params.targetHeight) / max(ext.height, 1)
            if abs(sx - 1.0) > 0.001 || abs(sy - 1.0) > 0.001 {
                if let lanczos = CIFilter(name: "CILanczosScaleTransform") {
                    lanczos.setValue(ci, forKey: kCIInputImageKey)
                    lanczos.setValue(sy, forKey: kCIInputScaleKey)
                    lanczos.setValue(sx / max(sy, 0.0001), forKey: kCIInputAspectRatioKey)
                    if let scaled = lanczos.outputImage {
                        ci = scaled
                        ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.origin.x, y: -ci.extent.origin.y))
                    }
                }
            }
        }

        let targetRect = CGRect(origin: .zero, size: ci.extent.size).integral
        guard var renderedCG = ciContext.createCGImage(ci, from: ci.extent) else {
            return nil
        }

        // 6. Text Overlays (drawn via CoreGraphics / AppKit NSAttributedString for crisp typography)
        if includeTextAndBrush && !params.textOverlays.isEmpty {
            if let withText = drawTextOverlays(on: renderedCG, overlays: params.textOverlays) {
                renderedCG = withText
            }
        }

        _ = targetRect
        return renderedCG
    }

    func renderNSImage(
        baseImage: CGImage,
        params: EditorParameters,
        applyCrop: Bool,
        includeTextAndBrush: Bool,
        applyResize: Bool = false
    ) -> NSImage? {
        guard let cg = render(
            baseImage: baseImage,
            params: params,
            applyCrop: applyCrop,
            includeTextAndBrush: includeTextAndBrush,
            applyResize: applyResize
        ) else { return nil }
        return NSImage(cgImage: cg, size: CGSize(width: cg.width, height: cg.height))
    }

    func encodeData(from cgImage: CGImage, format: OutputFormat, jpgQuality: Double) -> Data? {
        let data = NSMutableData()
        let uti: CFString = (format == .jpg) ? "public.jpeg" as CFString : "public.png" as CFString
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, uti, 1, nil) else {
            return nil
        }
        if format == .jpg {
            let props: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: min(max(jpgQuality, 0.1), 1.0)
            ]
            CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        } else {
            CGImageDestinationAddImage(dest, cgImage, nil)
        }
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    // MARK: - Internal Helpers

    private func applyTransform(to image: CIImage, turns: Int, flipH: Bool, flipV: Bool) -> CIImage {
        var ci = image
        let normalizedTurns = ((turns % 4) + 4) % 4

        switch normalizedTurns {
        case 1:
            ci = ci.oriented(.right) // 90° clockwise
        case 2:
            ci = ci.oriented(.down) // 180°
        case 3:
            ci = ci.oriented(.left) // 270° clockwise
        default:
            break
        }

        if flipH {
            ci = ci.oriented(.upMirrored)
        }
        if flipV {
            ci = ci.oriented(.downMirrored)
        }

        if ci.extent.origin != .zero {
            ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.origin.x, y: -ci.extent.origin.y))
        }
        return ci
    }

    private func applyBrushStrokes(to image: CIImage, strokes: [BrushStroke]) -> CIImage {
        let extent = image.extent
        let w = max(Int(extent.width.rounded()), 1)
        let h = max(Int(extent.height.rounded()), 1)
        let minSide = CGFloat(min(w, h))

        var current = image

        // Group consecutive strokes by kind+intensity bucket or apply per kind cleanly
        let mosaicStrokes = strokes.filter { $0.kind == .mosaic }
        let blurStrokes = strokes.filter { $0.kind == .blur }

        if !mosaicStrokes.isEmpty {
            let avgIntensity = mosaicStrokes.map(\.intensity).reduce(0, +) / Double(mosaicStrokes.count)
            let blockScale = max(minSide * CGFloat(0.012 + avgIntensity * 0.042), 6.0)

            if let maskCG = rasterizeStrokeMask(strokes: mosaicStrokes, width: w, height: h),
               let pixFilter = CIFilter(name: "CIPixellate") {
                pixFilter.setValue(current.clampedToExtent(), forKey: kCIInputImageKey)
                pixFilter.setValue(blockScale, forKey: kCIInputScaleKey)
                pixFilter.setValue(CIVector(x: 0, y: 0), forKey: kCIInputCenterKey)
                if let pixellated = pixFilter.outputImage?.cropped(to: extent),
                   let blend = CIFilter(name: "CIBlendWithMask") {
                    blend.setValue(pixellated, forKey: kCIInputImageKey)
                    blend.setValue(current, forKey: kCIInputBackgroundImageKey)
                    blend.setValue(CIImage(cgImage: maskCG), forKey: kCIInputMaskImageKey)
                    if let out = blend.outputImage?.cropped(to: extent) {
                        current = out
                    }
                }
            }
        }

        if !blurStrokes.isEmpty {
            let avgIntensity = blurStrokes.map(\.intensity).reduce(0, +) / Double(blurStrokes.count)
            let blurRadius = max(minSide * CGFloat(0.008 + avgIntensity * 0.032), 4.0)

            if let maskCG = rasterizeStrokeMask(strokes: blurStrokes, width: w, height: h),
               let blurFilter = CIFilter(name: "CIGaussianBlur") {
                blurFilter.setValue(current.clampedToExtent(), forKey: kCIInputImageKey)
                blurFilter.setValue(blurRadius, forKey: kCIInputRadiusKey)
                if let blurred = blurFilter.outputImage?.cropped(to: extent),
                   let blend = CIFilter(name: "CIBlendWithMask") {
                    blend.setValue(blurred, forKey: kCIInputImageKey)
                    blend.setValue(current, forKey: kCIInputBackgroundImageKey)
                    blend.setValue(CIImage(cgImage: maskCG), forKey: kCIInputMaskImageKey)
                    if let out = blend.outputImage?.cropped(to: extent) {
                        current = out
                    }
                }
            }
        }

        return current
    }

    private func rasterizeStrokeMask(strokes: [BrushStroke], width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }

        // Black background = keep original, White = reveal mosaic/blur
        ctx.setFillColor(gray: 0.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(gray: 1.0, alpha: 1.0)
        ctx.setFillColor(gray: 1.0, alpha: 1.0)

        let fw = CGFloat(width)
        let fh = CGFloat(height)
        let minSide = min(fw, fh)

        for stroke in strokes {
            guard !stroke.points.isEmpty else { continue }
            let diameter = max(stroke.normalizedDiameter * minSide, 4.0)
            ctx.setLineWidth(diameter)

            if stroke.points.count == 1 {
                let p = stroke.points[0]
                let cx = p.x * fw
                let cy = (1.0 - p.y) * fh
                ctx.fillEllipse(in: CGRect(x: cx - diameter / 2, y: cy - diameter / 2, width: diameter, height: diameter))
            } else {
                ctx.beginPath()
                let first = stroke.points[0]
                ctx.move(to: CGPoint(x: first.x * fw, y: (1.0 - first.y) * fh))
                for pt in stroke.points.dropFirst() {
                    ctx.addLine(to: CGPoint(x: pt.x * fw, y: (1.0 - pt.y) * fh))
                }
                ctx.strokePath()
            }
        }

        return ctx.makeImage()
    }

    private func drawTextOverlays(on cgImage: CGImage, overlays: [TextOverlayItem]) -> CGImage? {
        let w = cgImage.width
        let h = cgImage.height

        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let nsGraphics = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsGraphics

        let fw = CGFloat(w)
        let fh = CGFloat(h)

        for overlay in overlays {
            let trimmed = overlay.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let fontSize = max(overlay.fontSizeRatio * fh, 12.0)
            let font = overlay.fontStyle.nsFont(size: fontSize)
            let color = overlay.colorPreset.nsColor.withAlphaComponent(overlay.opacity)

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center

            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: paragraph
            ]

            if overlay.hasShadow {
                let shadow = NSShadow()
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.65 * overlay.opacity)
                shadow.shadowBlurRadius = max(fontSize * 0.16, 3.0)
                shadow.shadowOffset = NSSize(width: 0, height: -max(fontSize * 0.05, 1.0))
                attrs[.shadow] = shadow
            }

            let attrString = NSAttributedString(string: overlay.text, attributes: attrs)
            let measured = attrString.boundingRect(
                with: NSSize(width: fw * 0.92, height: fh * 0.92),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )

            let centerX = overlay.position.x * fw
            let centerY = (1.0 - overlay.position.y) * fh

            let drawRect = CGRect(
                x: centerX - measured.width / 2.0,
                y: centerY - measured.height / 2.0,
                width: ceil(measured.width) + 2,
                height: ceil(measured.height) + 2
            )

            if overlay.hasBackdrop {
                let padX = fontSize * 0.42
                let padY = fontSize * 0.22
                let bgRect = drawRect.insetBy(dx: -padX, dy: -padY)
                let radius = min(bgRect.height * 0.28, fontSize * 0.35)
                let path = NSBezierPath(roundedRect: bgRect, xRadius: radius, yRadius: radius)
                let bgColor = (overlay.colorPreset == .black)
                    ? NSColor.white.withAlphaComponent(0.78 * overlay.opacity)
                    : NSColor.black.withAlphaComponent(0.62 * overlay.opacity)
                bgColor.setFill()
                path.fill()
            }

            attrString.draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        }

        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}
