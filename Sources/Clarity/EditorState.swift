import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class EditorState: ObservableObject {
    @Published var sourceURL: URL?
    @Published var fileName: String = ""
    @Published var originalPixelSize: CGSize = .zero
    @Published var originalFileSize: Int64 = 0

    @Published var activeTab: EditorToolTab = .transform
    @Published var autoEnablePixelArtOnNextLoad: Bool = false
    @Published var selectedAspectRatio: CropAspectRatio = .free
    @Published var params: EditorParameters = EditorParameters()

    // Brush tool settings
    @Published var brushKind: BrushEffectKind = .mosaic
    @Published var brushDiameter: Double = 0.075 // fraction of min(w, h)
    @Published var brushIntensity: Double = 0.65

    // Text selection
    @Published var selectedTextID: UUID?

    // Resize lock
    @Published var lockAspectRatio: Bool = true
    @Published var widthText: String = ""
    @Published var heightText: String = ""

    // Preview & export state
    @Published var previewImage: NSImage?
    @Published var originalPreviewImage: NSImage?
    @Published var isPeekingOriginal: Bool = false
    @Published var estimatedExportBytes: Int64?
    @Published var isExporting: Bool = false
    @Published var lastSavedURL: URL?

    // Filter thumbnail cache
    @Published var filterThumbnails: [PhotoFilterPreset: NSImage] = [:]

    private var fullCGImage: CGImage?
    private var previewBaseCGImage: CGImage?
    private var renderWorkTask: Task<Void, Never>?
    private var estimateWorkTask: Task<Void, Never>?

    var hasImage: Bool {
        fullCGImage != nil
    }

    var currentCroppedSize: CGSize {
        EditorRenderer.shared.outputPixelSize(
            originalWidth: Int(originalPixelSize.width),
            originalHeight: Int(originalPixelSize.height),
            params: params,
            includeResize: false
        )
    }

    var finalOutputSize: CGSize {
        EditorRenderer.shared.outputPixelSize(
            originalWidth: Int(originalPixelSize.width),
            originalHeight: Int(originalPixelSize.height),
            params: params,
            includeResize: true
        )
    }

    func openFilePicker() {
        let panel = NSOpenPanel()
        panel.title = "편집할 사진 선택"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [
            .jpeg, .png, .webP, .heic, .heif, .bmp, .tiff, .image
        ]

        if panel.runModal() == .OK, let url = panel.url {
            loadImage(from: url)
        }
    }

    func loadImage(from url: URL) {
        guard SupportedImageFormats.isSupported(url),
              let fullCG = EditorRenderer.shared.loadOrientedCGImage(from: url) else {
            return
        }

        let fm = FileManager.default
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let sizeBytes = (attrs?[.size] as? Int64) ?? 0

        self.sourceURL = url
        self.fileName = url.lastPathComponent
        self.originalPixelSize = CGSize(width: fullCG.width, height: fullCG.height)
        self.originalFileSize = sizeBytes
        self.fullCGImage = fullCG
        let previewBase = EditorRenderer.shared.makePreviewBase(from: fullCG, maxEdge: 1400)
        self.previewBaseCGImage = previewBase
        self.originalPreviewImage = NSImage(cgImage: previewBase, size: CGSize(width: previewBase.width, height: previewBase.height))

        self.params = EditorParameters()
        if autoEnablePixelArtOnNextLoad || activeTab == .pixelArt {
            self.params.pixelArtEnabled = true
            self.params.exportFormat = .png
            self.autoEnablePixelArtOnNextLoad = false
        }
        self.params.targetWidth = fullCG.width
        self.params.targetHeight = fullCG.height
        self.widthText = "\(fullCG.width)"
        self.heightText = "\(fullCG.height)"
        self.selectedAspectRatio = .free
        self.selectedTextID = nil
        self.lastSavedURL = nil
        self.isPeekingOriginal = false
        self.estimatedExportBytes = nil

        generateFilterThumbnails(from: previewBase)
        rerenderPreview(immediate: true)
    }

    func clearImage() {
        sourceURL = nil
        fileName = ""
        fullCGImage = nil
        previewBaseCGImage = nil
        previewImage = nil
        originalPreviewImage = nil
        filterThumbnails = [:]
        params = EditorParameters()
        selectedTextID = nil
        lastSavedURL = nil
        estimatedExportBytes = nil
    }

    func resetAllEdits() {
        guard let fullCG = fullCGImage else { return }
        params = EditorParameters()
        params.targetWidth = fullCG.width
        params.targetHeight = fullCG.height
        widthText = "\(fullCG.width)"
        heightText = "\(fullCG.height)"
        selectedAspectRatio = .free
        selectedTextID = nil
        lastSavedURL = nil
        rerenderPreview(immediate: true)
    }

    // MARK: - Transform & Crop

    func rotateClockwise() {
        params.rotationQuarterTurns = (params.rotationQuarterTurns + 1) % 4
        params.cropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        selectedAspectRatio = .free
        syncResizeFieldsToCroppedSize()
        rerenderPreview(immediate: true)
    }

    func rotateCounterClockwise() {
        params.rotationQuarterTurns = (params.rotationQuarterTurns + 3) % 4
        params.cropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        selectedAspectRatio = .free
        syncResizeFieldsToCroppedSize()
        rerenderPreview(immediate: true)
    }

    func toggleFlipHorizontal() {
        params.flipHorizontal.toggle()
        rerenderPreview(immediate: true)
    }

    func toggleFlipVertical() {
        params.flipVertical.toggle()
        rerenderPreview(immediate: true)
    }

    func applyAspectRatio(_ aspect: CropAspectRatio) {
        selectedAspectRatio = aspect
        guard let targetRatio = aspect.ratio else {
            return
        }

        // Compute centered normalized crop rect matching targetRatio in pixel space
        let odd = (params.rotationQuarterTurns % 2) != 0
        let imgW = CGFloat(odd ? originalPixelSize.height : originalPixelSize.width)
        let imgH = CGFloat(odd ? originalPixelSize.width : originalPixelSize.height)
        guard imgW > 0, imgH > 0 else { return }

        let imgAspect = imgW / imgH
        let normW: CGFloat
        let normH: CGFloat
        if targetRatio > imgAspect {
            normW = 1.0
            normH = imgAspect / targetRatio
        } else {
            normH = 1.0
            normW = targetRatio / imgAspect
        }

        params.cropRect = CGRect(
            x: (1.0 - normW) / 2.0,
            y: (1.0 - normH) / 2.0,
            width: normW,
            height: normH
        )
        syncResizeFieldsToCroppedSize()
    }

    func resetCrop() {
        selectedAspectRatio = .free
        params.cropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        syncResizeFieldsToCroppedSize()
    }

    func syncResizeFieldsToCroppedSize() {
        let cropped = currentCroppedSize
        if !params.resizeEnabled {
            params.targetWidth = Int(cropped.width)
            params.targetHeight = Int(cropped.height)
            widthText = "\(params.targetWidth)"
            heightText = "\(params.targetHeight)"
        }
    }

    // MARK: - Brush (Mosaic / Blur)

    func startBrushStroke(at normalizedPoint: CGPoint) {
        let stroke = BrushStroke(
            kind: brushKind,
            points: [normalizedPoint],
            normalizedDiameter: CGFloat(brushDiameter),
            intensity: brushIntensity
        )
        params.brushStrokes.append(stroke)
        rerenderPreview(immediate: true)
    }

    func appendBrushPoint(_ normalizedPoint: CGPoint) {
        guard !params.brushStrokes.isEmpty else { return }
        let lastIdx = params.brushStrokes.count - 1
        if let prev = params.brushStrokes[lastIdx].points.last {
            let dx = normalizedPoint.x - prev.x
            let dy = normalizedPoint.y - prev.y
            if hypot(dx, dy) < 0.004 { return }
        }
        params.brushStrokes[lastIdx].points.append(normalizedPoint)
        rerenderPreview(immediate: false)
    }

    func finishBrushStroke() {
        rerenderPreview(immediate: true)
    }

    func undoLastBrushStroke() {
        guard !params.brushStrokes.isEmpty else { return }
        params.brushStrokes.removeLast()
        rerenderPreview(immediate: true)
    }

    func clearBrushStrokes() {
        guard !params.brushStrokes.isEmpty else { return }
        params.brushStrokes.removeAll()
        rerenderPreview(immediate: true)
    }

    // MARK: - Text Overlays

    func addTextOverlay() {
        let item = TextOverlayItem(
            text: "텍스트 입력",
            position: CGPoint(x: 0.5, y: 0.84),
            fontSizeRatio: 0.055,
            fontStyle: .sans,
            colorPreset: .white,
            opacity: 0.92,
            hasShadow: true,
            hasBackdrop: false
        )
        params.textOverlays.append(item)
        selectedTextID = item.id
        rerenderPreview(immediate: true)
    }

    var selectedTextIndex: Int? {
        guard let id = selectedTextID else { return params.textOverlays.indices.first }
        return params.textOverlays.firstIndex(where: { $0.id == id })
    }

    func deleteSelectedText() {
        guard let idx = selectedTextIndex else { return }
        params.textOverlays.remove(at: idx)
        selectedTextID = params.textOverlays.last?.id
        rerenderPreview(immediate: true)
    }

    func moveTextOverlay(id: UUID, to normalizedPoint: CGPoint) {
        guard let idx = params.textOverlays.firstIndex(where: { $0.id == id }) else { return }
        params.textOverlays[idx].position = CGPoint(
            x: min(max(normalizedPoint.x, 0.04), 0.96),
            y: min(max(normalizedPoint.y, 0.04), 0.96)
        )
        rerenderPreview(immediate: false)
    }

    // MARK: - Resize Helpers

    func applyQuickResizePercent(_ percent: Double) {
        let cropped = currentCroppedSize
        params.resizeEnabled = (percent < 0.999)
        let w = max(Int((cropped.width * percent).rounded()), 16)
        let h = max(Int((cropped.height * percent).rounded()), 16)
        params.targetWidth = w
        params.targetHeight = h
        widthText = "\(w)"
        heightText = "\(h)"
        scheduleExportEstimate()
    }

    func applyQuickLongEdge(_ maxEdge: Int) {
        let cropped = currentCroppedSize
        let longest = max(cropped.width, cropped.height)
        guard longest > 0 else { return }
        let scale = min(CGFloat(maxEdge) / longest, 1.0)
        params.resizeEnabled = (scale < 0.999)
        let w = max(Int((cropped.width * scale).rounded()), 16)
        let h = max(Int((cropped.height * scale).rounded()), 16)
        params.targetWidth = w
        params.targetHeight = h
        widthText = "\(w)"
        heightText = "\(h)"
        scheduleExportEstimate()
    }

    func updateWidthFromInput(_ text: String) {
        widthText = text
        guard let newW = Int(text), newW >= 16, newW <= 20000 else { return }
        params.targetWidth = newW
        if lockAspectRatio {
            let cropped = currentCroppedSize
            if cropped.width > 0 {
                let newH = max(Int((CGFloat(newW) * cropped.height / cropped.width).rounded()), 16)
                params.targetHeight = newH
                heightText = "\(newH)"
            }
        }
        scheduleExportEstimate()
    }

    func updateHeightFromInput(_ text: String) {
        heightText = text
        guard let newH = Int(text), newH >= 16, newH <= 20000 else { return }
        params.targetHeight = newH
        if lockAspectRatio {
            let cropped = currentCroppedSize
            if cropped.height > 0 {
                let newW = max(Int((CGFloat(newH) * cropped.width / cropped.height).rounded()), 16)
                params.targetWidth = newW
                widthText = "\(newW)"
            }
        }
        scheduleExportEstimate()
    }

    // MARK: - Preview & Export Rendering

    func rerenderPreview(immediate: Bool = false) {
        guard let base = previewBaseCGImage else { return }
        let currentParams = params
        let isCropTab = (activeTab == .transform)

        renderWorkTask?.cancel()
        renderWorkTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(nanoseconds: 24_000_000)
                if Task.isCancelled { return }
            }

            let rendered = await Task.detached(priority: .userInitiated) {
                EditorRenderer.shared.renderNSImage(
                    baseImage: base,
                    params: currentParams,
                    applyCrop: !isCropTab,
                    includeTextAndBrush: !isCropTab,
                    applyResize: false
                )
            }.value

            guard !Task.isCancelled, let self else { return }
            if let rendered {
                self.previewImage = rendered
            }
        }

        if activeTab == .export {
            scheduleExportEstimate()
        }
    }

    func scheduleExportEstimate() {
        guard let fullCG = fullCGImage else { return }
        let currentParams = params

        estimateWorkTask?.cancel()
        estimateWorkTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 160_000_000)
            if Task.isCancelled { return }

            let bytes: Int64? = await Task.detached(priority: .utility) {
                guard let cg = EditorRenderer.shared.render(
                    baseImage: fullCG,
                    params: currentParams,
                    applyCrop: true,
                    includeTextAndBrush: true,
                    applyResize: true
                ),
                let data = EditorRenderer.shared.encodeData(
                    from: cg,
                    format: currentParams.exportFormat,
                    jpgQuality: currentParams.jpgQuality
                ) else { return nil }
                return Int64(data.count)
            }.value

            guard !Task.isCancelled, let self else { return }
            self.estimatedExportBytes = bytes
        }
    }

    private func generateFilterThumbnails(from base: CGImage) {
        let thumbBase = EditorRenderer.shared.makePreviewBase(from: base, maxEdge: 160)
        Task.detached(priority: .utility) { [weak self] in
            var result: [PhotoFilterPreset: NSImage] = [:]
            for preset in PhotoFilterPreset.allCases {
                var p = EditorParameters()
                p.filter = preset
                p.filterIntensity = 1.0
                if let img = EditorRenderer.shared.renderNSImage(
                    baseImage: thumbBase,
                    params: p,
                    applyCrop: false,
                    includeTextAndBrush: false
                ) {
                    result[preset] = img
                }
            }
            await MainActor.run {
                self?.filterThumbnails = result
            }
        }
    }

    /// Exports full-resolution edited image to a temporary file URL (used for Save or Send-to-Upscaler).
    func renderExportData() async -> Data? {
        guard let fullCG = fullCGImage else { return nil }
        let currentParams = params

        isExporting = true
        defer { isExporting = false }

        return await Task.detached(priority: .userInitiated) {
            guard let cg = EditorRenderer.shared.render(
                baseImage: fullCG,
                params: currentParams,
                applyCrop: true,
                includeTextAndBrush: true,
                applyResize: true
            ) else { return nil }

            return EditorRenderer.shared.encodeData(
                from: cg,
                format: currentParams.exportFormat,
                jpgQuality: currentParams.jpgQuality
            )
        }.value
    }

    func saveNextToOriginal(onToast: @escaping (String, Bool) -> Void) {
        guard let sourceURL else { return }
        Task {
            guard let data = await renderExportData() else {
                onToast("이미지 렌더링에 실패했습니다.", true)
                return
            }
            let folder = sourceURL.deletingLastPathComponent()
            let stem = sourceURL.deletingPathExtension().lastPathComponent
            let ext = params.exportFormat.fileExtension
            let suffix = params.pixelArtEnabled ? "pixel" : "edited"
            let dest = uniqueDestinationURL(in: folder, stem: "\(stem)_\(suffix)", ext: ext)

            do {
                try data.write(to: dest)
                lastSavedURL = dest
                onToast("저장 완료: \(dest.lastPathComponent)", false)
            } catch {
                onToast("저장 실패: \(error.localizedDescription)", true)
            }
        }
    }

    func saveAs(onToast: @escaping (String, Bool) -> Void) {
        guard let sourceURL else { return }
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        let ext = params.exportFormat.fileExtension
        let suffix = params.pixelArtEnabled ? "pixel" : "edited"

        let panel = NSSavePanel()
        panel.title = "편집한 사진 저장"
        panel.directoryURL = sourceURL.deletingLastPathComponent()
        panel.nameFieldStringValue = "\(stem)_\(suffix).\(ext)"
        panel.allowedContentTypes = (ext == "jpg") ? [.jpeg] : [.png]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        Task {
            guard let data = await renderExportData() else {
                onToast("이미지 렌더링에 실패했습니다.", true)
                return
            }
            do {
                try data.write(to: destURL)
                lastSavedURL = destURL
                onToast("저장 완료: \(destURL.lastPathComponent)", false)
            } catch {
                onToast("저장 실패: \(error.localizedDescription)", true)
            }
        }
    }

    func renderTempFileForUpscale() async -> URL? {
        guard let fullCG = fullCGImage, let sourceURL else { return nil }
        var exportParams = params
        exportParams.exportFormat = .png

        isExporting = true
        defer { isExporting = false }

        let stem = sourceURL.deletingPathExtension().lastPathComponent
        return await Task.detached(priority: .userInitiated) {
            guard let cg = EditorRenderer.shared.render(
                baseImage: fullCG,
                params: exportParams,
                applyCrop: true,
                includeTextAndBrush: true,
                applyResize: true
            ),
            let data = EditorRenderer.shared.encodeData(from: cg, format: .png, jpgQuality: 1.0) else {
                return nil
            }
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(stem)_edited_\(Int(Date().timeIntervalSince1970)).png")
            do {
                try data.write(to: tmp)
                return tmp
            } catch {
                return nil
            }
        }.value
    }

    private func uniqueDestinationURL(in folder: URL, stem: String, ext: String) -> URL {
        let fm = FileManager.default
        var candidate = folder.appendingPathComponent("\(stem).\(ext)")
        var counter = 1
        while fm.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(stem)_\(counter).\(ext)")
            counter += 1
        }
        return candidate
    }
}
