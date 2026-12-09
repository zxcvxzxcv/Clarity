import AppKit
import Foundation
import SwiftUI

enum EditorToolTab: String, CaseIterable, Identifiable {
    case transform
    case filter
    case pixelArt
    case mosaic
    case text
    case export

    var id: String { rawValue }

    var title: String {
        switch self {
        case .transform: return "자르기"
        case .filter: return "필터"
        case .pixelArt: return "픽셀"
        case .mosaic: return "모자이크"
        case .text: return "텍스트"
        case .export: return "저장"
        }
    }

    var iconName: String {
        switch self {
        case .transform: return "crop"
        case .filter: return "camera.filters"
        case .pixelArt: return "square.grid.3x3"
        case .mosaic: return "checkerboard.rectangle"
        case .text: return "textformat"
        case .export: return "square.and.arrow.down"
        }
    }
}

enum PixelPalettePreset: String, CaseIterable, Identifiable, Sendable {
    case auto
    case rpg
    case gameboy
    case mono
    case retro8Bit
    case pastel
    case cyber

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "자동"
        case .rpg: return "도트 RPG"
        case .gameboy: return "게임보이"
        case .mono: return "모노"
        case .retro8Bit: return "8-bit"
        case .pastel: return "파스텔"
        case .cyber: return "사이버"
        }
    }

    var previewHexColors: [UInt32] {
        switch self {
        case .auto: return [0xD9D9DF, 0x8E8E96, 0x4E4E56, 0x1E1E22]
        case .rpg: return [0xE43B44, 0xFEAE34, 0x63C74D, 0x0095E9]
        case .gameboy: return [0x9BBC0F, 0x8BAC0F, 0x306230, 0x0F380F]
        case .mono: return [0xF2F2F5, 0xA4A4AC, 0x4E4E54, 0x0E0E10]
        case .retro8Bit: return [0xFF004D, 0xFFA300, 0x00E436, 0x29ADFF]
        case .pastel: return [0xFFC8DD, 0xCDB4DB, 0xBDE0FE, 0xFDE4CF]
        case .cyber: return [0xFF3E8A, 0x1EE3CF, 0x6A2678, 0x1B1330]
        }
    }
}

enum CropAspectRatio: String, CaseIterable, Identifiable {
    case free
    case square
    case fourThree
    case threeFour
    case sixteenNine
    case nineSixteen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .free: return "자유"
        case .square: return "1:1"
        case .fourThree: return "4:3"
        case .threeFour: return "3:4"
        case .sixteenNine: return "16:9"
        case .nineSixteen: return "9:16"
        }
    }

    var ratio: CGFloat? {
        switch self {
        case .free: return nil
        case .square: return 1.0
        case .fourThree: return 4.0 / 3.0
        case .threeFour: return 3.0 / 4.0
        case .sixteenNine: return 16.0 / 9.0
        case .nineSixteen: return 9.0 / 16.0
        }
    }
}

enum PhotoFilterPreset: String, CaseIterable, Identifiable, Sendable {
    case none
    case mono
    case silver
    case film
    case mood
    case vivid
    case vintage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "원본"
        case .mono: return "모노"
        case .silver: return "실버"
        case .film: return "필름"
        case .mood: return "무드"
        case .vivid: return "선명"
        case .vintage: return "빈티지"
        }
    }

    var ciFilterName: String? {
        switch self {
        case .none: return nil
        case .mono: return "CIPhotoEffectNoir"
        case .silver: return "CIPhotoEffectMono"
        case .film: return "CIPhotoEffectTransfer"
        case .mood: return "CIPhotoEffectFade"
        case .vivid: return "CIPhotoEffectChrome"
        case .vintage: return "CIPhotoEffectInstant"
        }
    }
}

enum BrushEffectKind: String, CaseIterable, Identifiable, Sendable {
    case mosaic
    case blur

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mosaic: return "모자이크"
        case .blur: return "블러"
        }
    }
}

struct BrushStroke: Identifiable, Equatable, Sendable {
    let id: UUID
    let kind: BrushEffectKind
    /// Points in top-left normalized coordinates (0...1, 0...1) of the cropped image
    var points: [CGPoint]
    /// Brush diameter relative to min(imageWidth, imageHeight)
    var normalizedDiameter: CGFloat
    /// Effect intensity 0.2...1.0
    var intensity: Double

    init(id: UUID = UUID(), kind: BrushEffectKind, points: [CGPoint], normalizedDiameter: CGFloat, intensity: Double) {
        self.id = id
        self.kind = kind
        self.points = points
        self.normalizedDiameter = normalizedDiameter
        self.intensity = intensity
    }
}

enum TextFontStyle: String, CaseIterable, Identifiable, Sendable {
    case sans
    case serif
    case mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sans: return "고딕"
        case .serif: return "명조"
        case .mono: return "모노"
        }
    }

    func nsFont(size: CGFloat) -> NSFont {
        switch self {
        case .sans:
            return NSFont.systemFont(ofSize: size, weight: .semibold)
        case .serif:
            return NSFont(name: "AppleMyungjo", size: size)
                ?? NSFont(name: "Georgia-Bold", size: size)
                ?? NSFont.systemFont(ofSize: size, weight: .semibold)
        case .mono:
            return NSFont.monospacedSystemFont(ofSize: size, weight: .semibold)
        }
    }
}

enum TextColorPreset: String, CaseIterable, Identifiable, Sendable {
    case white
    case black
    case silver
    case warm

    var id: String { rawValue }

    var title: String {
        switch self {
        case .white: return "화이트"
        case .black: return "블랙"
        case .silver: return "실버"
        case .warm: return "아이보리"
        }
    }

    var nsColor: NSColor {
        switch self {
        case .white: return NSColor(white: 0.98, alpha: 1.0)
        case .black: return NSColor(white: 0.06, alpha: 1.0)
        case .silver: return NSColor(white: 0.76, alpha: 1.0)
        case .warm: return NSColor(red: 0.95, green: 0.92, blue: 0.84, alpha: 1.0)
        }
    }

    var swiftUIColor: Color {
        Color(nsColor: nsColor)
    }
}

struct TextOverlayItem: Identifiable, Equatable, Sendable {
    let id: UUID
    var text: String
    /// Center position in top-left normalized coordinates (0...1, 0...1) of cropped image
    var position: CGPoint
    /// Font size as fraction of cropped image height (e.g. 0.055 = 5.5%)
    var fontSizeRatio: CGFloat
    var fontStyle: TextFontStyle
    var colorPreset: TextColorPreset
    var opacity: Double
    var hasShadow: Bool
    var hasBackdrop: Bool

    init(
        id: UUID = UUID(),
        text: String = "Clarity",
        position: CGPoint = CGPoint(x: 0.5, y: 0.85),
        fontSizeRatio: CGFloat = 0.055,
        fontStyle: TextFontStyle = .sans,
        colorPreset: TextColorPreset = .white,
        opacity: Double = 0.92,
        hasShadow: Bool = true,
        hasBackdrop: Bool = false
    ) {
        self.id = id
        self.text = text
        self.position = position
        self.fontSizeRatio = fontSizeRatio
        self.fontStyle = fontStyle
        self.colorPreset = colorPreset
        self.opacity = opacity
        self.hasShadow = hasShadow
        self.hasBackdrop = hasBackdrop
    }
}

struct EditorParameters: Equatable, Sendable {
    /// 0, 1, 2, 3 representing 0°, 90°, 180°, 270° clockwise
    var rotationQuarterTurns: Int = 0
    var flipHorizontal: Bool = false
    var flipVertical: Bool = false

    /// Top-left normalized crop rectangle within the rotated/flipped image (0...1)
    var cropRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)

    var filter: PhotoFilterPreset = .none
    var filterIntensity: Double = 1.0

    var pixelArtEnabled: Bool = false
    var pixelResolution: Int = 64
    var pixelPalette: PixelPalettePreset = .auto
    var pixelColorCount: Int = 12
    var pixelOutlineStrength: Double = 0.45
    var pixelStylize: Double = 0.70
    var pixelDitherStrength: Double = 0.10
    var pixelGridVisible: Bool = false

    var brushStrokes: [BrushStroke] = []
    var textOverlays: [TextOverlayItem] = []

    var resizeEnabled: Bool = false
    var targetWidth: Int = 0
    var targetHeight: Int = 0

    var exportFormat: OutputFormat = .jpg
    var jpgQuality: Double = 0.90

    var hasCrop: Bool {
        abs(cropRect.minX) > 0.001 ||
        abs(cropRect.minY) > 0.001 ||
        abs(cropRect.width - 1.0) > 0.001 ||
        abs(cropRect.height - 1.0) > 0.001
    }

    var hasAnyEdits: Bool {
        rotationQuarterTurns != 0 ||
        flipHorizontal ||
        flipVertical ||
        hasCrop ||
        filter != .none ||
        pixelArtEnabled ||
        !brushStrokes.isEmpty ||
        !textOverlays.isEmpty ||
        resizeEnabled
    }
}
