import AppKit
import SwiftUI

enum StudioPalette {
    static let canvas = Color(white: 0.045)
    static let sidebar = Color(white: 0.075)
    static let surface = Color(white: 0.11)
    static let surfaceElevated = Color(white: 0.145)
    static let hairline = Color.white.opacity(0.08)
    static let borderStrong = Color.white.opacity(0.75)
    static let textPrimary = Color(white: 0.95)
    static let textSecondary = Color(white: 0.56)
    static let textMuted = Color(white: 0.38)
}

struct StudioIconButton: View {
    let systemName: String
    let helpText: String
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 28, height: 28)
                .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(StudioPalette.hairline, lineWidth: 0.8))
                .foregroundStyle(StudioPalette.textSecondary)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.38 : 1.0)
        .help(helpText)
    }
}

struct StudioPrimaryButton: View {
    let title: String
    var systemName: String? = nil
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemName {
                    Image(systemName: systemName)
                        .font(.system(size: 11.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .foregroundStyle(.black)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.42 : 1.0)
    }
}

struct StudioSecondaryButton: View {
    let title: String
    var systemName: String? = nil
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemName {
                    Image(systemName: systemName)
                        .font(.system(size: 11, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(StudioPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(StudioPalette.hairline, lineWidth: 0.8))
            .foregroundStyle(StudioPalette.textPrimary)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.42 : 1.0)
    }
}

struct StudioSliderRow: View {
    let title: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(StudioPalette.textSecondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(StudioPalette.textPrimary)
            }

            GeometryReader { geo in
                let fraction = CGFloat((value - range.lowerBound) / max(range.upperBound - range.lowerBound, 0.0001))
                let clamped = min(max(fraction, 0), 1)
                let thumbX = clamped * geo.size.width

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                        .frame(height: 3)

                    Capsule()
                        .fill(Color.white.opacity(0.85))
                        .frame(width: max(thumbX, 3), height: 3)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 12, height: 12)
                        .shadow(color: .black.opacity(0.45), radius: 3, x: 0, y: 1)
                        .offset(x: max(min(thumbX - 6, geo.size.width - 12), 0))
                }
                .frame(height: 18)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let ratio = min(max(drag.location.x / max(geo.size.width, 1), 0), 1)
                            value = range.lowerBound + Double(ratio) * (range.upperBound - range.lowerBound)
                        }
                )
            }
            .frame(height: 18)
        }
    }
}
