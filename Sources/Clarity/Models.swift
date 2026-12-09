import AppKit
import Foundation

enum AppWorkspaceMode: String, Equatable {
    case home
    case upscale
    case edit
}

enum UpscalePreset: String, CaseIterable, Identifiable, Sendable {
    case photo2x
    case photo4x
    case anime4x
    case anime2x

    var id: String { rawValue }

    var title: String {
        switch self {
        case .photo2x: return "실사 사진 2×"
        case .photo4x: return "실사 사진 4×"
        case .anime4x: return "일러스트 · 애니 4×"
        case .anime2x: return "일러스트 · 애니 2×"
        }
    }

    var subtitle: String {
        switch self {
        case .photo2x: return "추천 · 자연스럽고 적당한 용량"
        case .photo4x: return "작은 사진을 크게 초고화질 확대"
        case .anime4x: return "선과 색감을 선명하게 4배 확대"
        case .anime2x: return "빠르고 깔끔하게 2배 확대"
        }
    }

    var badge: String? {
        switch self {
        case .photo2x: return "추천"
        default: return nil
        }
    }

    var iconName: String {
        switch self {
        case .photo2x: return "camera.aperture"
        case .photo4x: return "sparkles"
        case .anime4x: return "paintbrush.pointed"
        case .anime2x: return "bolt.fill"
        }
    }

    var modelName: String {
        switch self {
        case .photo2x, .photo4x: return "realesrgan-x4plus"
        case .anime4x: return "realesrgan-x4plus-anime"
        case .anime2x: return "realesr-animevideov3"
        }
    }

    var engineScale: Int {
        switch self {
        case .photo2x, .photo4x, .anime4x: return 4
        case .anime2x: return 2
        }
    }

    var finalScale: Int {
        switch self {
        case .photo2x, .anime2x: return 2
        case .photo4x, .anime4x: return 4
        }
    }

    var fileTag: String {
        switch self {
        case .photo2x: return "2x"
        case .photo4x: return "4x"
        case .anime4x: return "anime_4x"
        case .anime2x: return "anime_2x"
        }
    }
}

enum OutputFormat: String, CaseIterable, Identifiable, Sendable {
    case png
    case jpg

    var id: String { rawValue }

    var title: String {
        switch self {
        case .png: return "PNG (무손실)"
        case .jpg: return "JPG (경량)"
        }
    }

    var fileExtension: String { rawValue }
}

enum PhotoStatus: Equatable {
    case idle
    case processing(progress: Double, stage: String)
    case done
    case failed(String)

    var isProcessing: Bool {
        if case .processing = self { return true }
        return false
    }
}

struct PhotoItem: Identifiable {
    let id = UUID()
    let sourceURL: URL
    let fileName: String
    let originalImage: NSImage
    let originalPixelSize: CGSize
    let originalFileSize: Int64

    var upscaledURL: URL?
    var upscaledImage: NSImage?
    var upscaledPixelSize: CGSize?
    var upscaledFileSize: Int64?
    var appliedPreset: UpscalePreset?
    var appliedFormat: OutputFormat?
    var savedURL: URL?
    var status: PhotoStatus = .idle

    var formattedOriginalResolution: String {
        "\(Int(originalPixelSize.width)) × \(Int(originalPixelSize.height))"
    }

    var formattedUpscaledResolution: String? {
        guard let sz = upscaledPixelSize else { return nil }
        return "\(Int(sz.width)) × \(Int(sz.height))"
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

enum SupportedImageFormats {
    static let extensions: Set<String> = [
        "jpg", "jpeg", "png", "webp", "heic", "heif", "bmp", "tif", "tiff"
    ]

    static func isSupported(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }
}
