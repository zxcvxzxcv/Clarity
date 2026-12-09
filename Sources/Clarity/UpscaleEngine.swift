import AppKit
import Foundation
import ImageIO

enum UpscaleEngineError: LocalizedError {
    case engineNotFound
    case imageLoadFailed
    case preprocessFailed
    case processFailed(String)
    case postprocessFailed
    case cancelled

    var errorDescription: String? {
        switch self {
        case .engineNotFound:
            return "AI 업스케일 엔진(realesrgan-ncnn-vulkan)을 찾을 수 없습니다."
        case .imageLoadFailed:
            return "이미지 파일을 읽을 수 없습니다."
        case .preprocessFailed:
            return "이미지 포맷 변환 중 오류가 발생했습니다."
        case .processFailed(let detail):
            return detail.isEmpty ? "AI 업스케일 처리에 실패했습니다." : "AI 업스케일 실패: \(detail)"
        case .postprocessFailed:
            return "결과 이미지 저장 처리에 실패했습니다."
        case .cancelled:
            return "작업이 취소되었습니다."
        }
    }
}

struct UpscaleResult {
    let outputURL: URL
    let image: NSImage
    let pixelSize: CGSize
    let fileSize: Int64
}

final class StderrAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var partialBuffer = ""
    private var errorLines: [String] = []

    func append(chunk: String) -> [String] {
        lock.withLock {
            partialBuffer += chunk
            let parts = partialBuffer.components(separatedBy: CharacterSet.newlines)
            partialBuffer = parts.last ?? ""
            return Array(parts.dropLast())
        }
    }

    func recordError(_ line: String) {
        lock.withLock {
            errorLines.append(line)
        }
    }

    func joinedErrors() -> String {
        lock.withLock {
            errorLines.joined(separator: " / ")
        }
    }
}

final class UpscaleEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var activeProcess: Process?
    private var isCancelledFlag = false

    let workRootDir: URL

    init() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClarityUpscaler_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.workRootDir = dir
    }

    deinit {
        cleanup()
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: workRootDir)
    }

    func cancel() {
        let proc: Process? = lock.withLock {
            isCancelledFlag = true
            return activeProcess
        }
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }

    private func resetCancellation() {
        lock.withLock { isCancelledFlag = false }
    }

    private func checkCancelled() -> Bool {
        lock.withLock { isCancelledFlag }
    }

    private func setActiveProcess(_ proc: Process?) {
        lock.withLock { activeProcess = proc }
    }

    func locateEngine() -> (binary: URL, models: URL)? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("engine", isDirectory: true))
        }

        let execDir = Bundle.main.bundleURL.deletingLastPathComponent()
        candidates.append(execDir.appendingPathComponent("engine", isDirectory: true))
        candidates.append(URL(fileURLWithPath: "/Users/csj/my_project/사진업스케일러/bin", isDirectory: true))

        for dir in candidates {
            let bin = dir.appendingPathComponent("realesrgan-ncnn-vulkan")
            let models = dir.appendingPathComponent("models", isDirectory: true)
            if fm.isExecutableFile(atPath: bin.path) && fm.fileExists(atPath: models.path) {
                return (bin, models)
            }
        }
        return nil
    }

    /// Reads an image with correct EXIF orientation baked into its pixel representation.
    static func loadOrientedImage(from url: URL) -> (image: NSImage, pixelSize: CGSize, needsNormalize: Bool)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let rawW = (props?[kCGImagePropertyPixelWidth] as? CGFloat) ?? 0
        let rawH = (props?[kCGImagePropertyPixelHeight] as? CGFloat) ?? 0
        let orientationRaw = (props?[kCGImagePropertyOrientation] as? UInt32) ?? 1

        let swapped = orientationRaw >= 5 && orientationRaw <= 8
        let orientedSize = swapped ? CGSize(width: rawH, height: rawW) : CGSize(width: rawW, height: rawH)

        let ext = url.pathExtension.lowercased()
        let isNativeFormat = (ext == "jpg" || ext == "jpeg" || ext == "png" || ext == "webp")
        let needsNormalize = !isNativeFormat || orientationRaw != 1

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(Int(max(orientedSize.width, orientedSize.height)), 1)
        ]

        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            let size = CGSize(width: cgImage.width, height: cgImage.height)
            let nsImg = NSImage(cgImage: cgImage, size: size)
            return (nsImg, size, needsNormalize)
        }

        if let nsImg = NSImage(contentsOf: url) {
            let size = orientedSize.width > 0 ? orientedSize : nsImg.size
            return (nsImg, size, needsNormalize)
        }
        return nil
    }

    private func writeNormalizedPNG(from sourceURL: URL, to destinationURL: URL) throws {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else {
            throw UpscaleEngineError.imageLoadFailed
        }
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
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw UpscaleEngineError.preprocessFailed
        }
        guard let dest = CGImageDestinationCreateWithURL(destinationURL as CFURL, "public.png" as CFString, 1, nil) else {
            throw UpscaleEngineError.preprocessFailed
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw UpscaleEngineError.preprocessFailed
        }
    }

    private func downsampleImage(at sourceURL: URL, to targetSize: CGSize, outputURL: URL, format: OutputFormat) throws {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw UpscaleEngineError.postprocessFailed
        }

        let width = max(Int(targetSize.width.rounded()), 1)
        let height = max(Int(targetSize.height.rounded()), 1)

        let colorSpace = cgImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        let hasAlpha: Bool
        switch cgImage.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast:
            hasAlpha = (format == .png)
        default:
            hasAlpha = false
        }

        let bitmapInfo: UInt32 = hasAlpha
            ? CGImageAlphaInfo.premultipliedLast.rawValue
            : CGImageAlphaInfo.noneSkipLast.rawValue

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace.model == .rgb ? colorSpace : CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo
        ) else {
            throw UpscaleEngineError.postprocessFailed
        }

        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let resized = context.makeImage() else {
            throw UpscaleEngineError.postprocessFailed
        }

        let uti: CFString = (format == .jpg) ? "public.jpeg" as CFString : "public.png" as CFString
        guard let dest = CGImageDestinationCreateWithURL(outputURL as CFURL, uti, 1, nil) else {
            throw UpscaleEngineError.postprocessFailed
        }

        if format == .jpg {
            let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.92]
            CGImageDestinationAddImage(dest, resized, props as CFDictionary)
        } else {
            CGImageDestinationAddImage(dest, resized, nil)
        }

        guard CGImageDestinationFinalize(dest) else {
            throw UpscaleEngineError.postprocessFailed
        }
    }

    func upscale(
        sourceURL: URL,
        originalSize: CGSize,
        preset: UpscalePreset,
        format: OutputFormat,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> UpscaleResult {
        resetCancellation()

        guard let engine = locateEngine() else {
            throw UpscaleEngineError.engineNotFound
        }

        return try await Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { throw UpscaleEngineError.cancelled }

            let jobID = UUID().uuidString
            let jobDir = self.workRootDir.appendingPathComponent(jobID, isDirectory: true)
            try FileManager.default.createDirectory(at: jobDir, withIntermediateDirectories: true)

            onProgress(0.03, "이미지 준비 중…")

            // Prepare input (normalize orientation or non-native formats like HEIC/TIFF/BMP)
            let workInputURL: URL
            if let info = Self.loadOrientedImage(from: sourceURL), info.needsNormalize {
                let normalizedURL = jobDir.appendingPathComponent("input_normalized.png")
                try self.writeNormalizedPNG(from: sourceURL, to: normalizedURL)
                workInputURL = normalizedURL
            } else {
                workInputURL = sourceURL
            }

            if self.checkCancelled() { throw UpscaleEngineError.cancelled }

            let needsSupersample2x = (preset.engineScale == 4 && preset.finalScale == 2)
            let engineOutExt = needsSupersample2x ? "png" : format.fileExtension
            let engineOutputURL = jobDir.appendingPathComponent("engine_out.\(engineOutExt)")
            let finalOutputURL = jobDir.appendingPathComponent("result_\(preset.fileTag).\(format.fileExtension)")

            // Auto tile size for large inputs to protect unified memory
            let maxSide = max(originalSize.width, originalSize.height)
            let tileSize = maxSide > 2000 ? 256 : 0

            let process = Process()
            process.executableURL = engine.binary
            process.arguments = [
                "-i", workInputURL.path,
                "-o", engineOutputURL.path,
                "-m", engine.models.path,
                "-n", preset.modelName,
                "-s", "\(preset.engineScale)",
                "-t", "\(tileSize)",
                "-f", engineOutExt
            ]

            let stderrPipe = Pipe()
            let stdoutPipe = Pipe()
            process.standardError = stderrPipe
            process.standardOutput = stdoutPipe

            let accumulator = StderrAccumulator()

            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }

                let completeLines = accumulator.append(chunk: chunk)
                for rawLine in completeLines {
                    let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                    if line.isEmpty { continue }

                    if line.hasSuffix("%"), let pct = Double(line.dropLast()) {
                        let normalized = min(max(pct / 100.0, 0.0), 1.0)
                        let scaled = needsSupersample2x
                            ? (0.05 + normalized * 0.80)
                            : (0.05 + normalized * 0.90)
                        onProgress(scaled, "AI 초해상도 복원 중… \(Int(pct))%")
                    } else if line.localizedCaseInsensitiveContains("error") || line.localizedCaseInsensitiveContains("failed") {
                        accumulator.recordError(line)
                    }
                }
            }

            onProgress(0.06, "Apple Silicon GPU 초기화 중…")

            self.setActiveProcess(process)

            try process.run()
            process.waitUntilExit()

            stderrPipe.fileHandleForReading.readabilityHandler = nil
            stdoutPipe.fileHandleForReading.readabilityHandler = nil

            self.setActiveProcess(nil)

            if self.checkCancelled() {
                try? FileManager.default.removeItem(at: jobDir)
                throw UpscaleEngineError.cancelled
            }

            guard process.terminationStatus == 0,
                  FileManager.default.fileExists(atPath: engineOutputURL.path) else {
                let msg = accumulator.joinedErrors()
                try? FileManager.default.removeItem(at: jobDir)
                throw UpscaleEngineError.processFailed(msg)
            }

            if needsSupersample2x {
                onProgress(0.88, "2× 정밀 리샘플링 마무리 중…")
                let targetW = max(originalSize.width * 2, 2)
                let targetH = max(originalSize.height * 2, 2)
                try self.downsampleImage(
                    at: engineOutputURL,
                    to: CGSize(width: targetW, height: targetH),
                    outputURL: finalOutputURL,
                    format: format
                )
                try? FileManager.default.removeItem(at: engineOutputURL)
            } else {
                if FileManager.default.fileExists(atPath: finalOutputURL.path) {
                    try? FileManager.default.removeItem(at: finalOutputURL)
                }
                try FileManager.default.moveItem(at: engineOutputURL, to: finalOutputURL)
            }

            onProgress(0.97, "결과 불러오는 중…")

            guard let loaded = Self.loadOrientedImage(from: finalOutputURL) else {
                throw UpscaleEngineError.postprocessFailed
            }

            let attrs = try? FileManager.default.attributesOfItem(atPath: finalOutputURL.path)
            let fileSize = (attrs?[.size] as? Int64) ?? 0

            onProgress(1.0, "완료")

            return UpscaleResult(
                outputURL: finalOutputURL,
                image: loaded.image,
                pixelSize: loaded.pixelSize,
                fileSize: fileSize
            )
        }.value
    }
}
