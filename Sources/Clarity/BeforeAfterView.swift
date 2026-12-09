import AppKit
import SwiftUI

struct BeforeAfterView: View {
    let beforeImage: NSImage
    let afterImage: NSImage
    let afterLabel: String

    @ViewState private var splitRatio: CGFloat = 0.5
    @ViewState private var zoomScale: CGFloat = 1.0
    @ViewState private var panOffset: CGSize = .zero
    @ViewState private var dragStartPan: CGSize = .zero
    @ViewState private var isPeekingOriginal: Bool = false
    @ViewState private var isDraggingDivider: Bool = false

    var body: some View {
        GeometryReader { geo in
            let fittedSize = aspectFitSize(
                imageSize: beforeImage.size,
                containerSize: CGSize(
                    width: max(geo.size.width - 56, 80),
                    height: max(geo.size.height - 96, 80)
                )
            )
            let displayW = fittedSize.width * zoomScale
            let displayH = fittedSize.height * zoomScale

            ZStack {
                Color(white: 0.045)

                // Image Comparison Stage
                ZStack {
                    Image(nsImage: afterImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: displayW, height: displayH)

                    Image(nsImage: beforeImage)
                        .resizable()
                        .interpolation(.none)
                        .frame(width: displayW, height: displayH)
                        .mask(alignment: .leading) {
                            Rectangle()
                                .frame(width: displayW * (isPeekingOriginal ? 1.0 : splitRatio))
                        }

                    if !isPeekingOriginal {
                        let lineX = displayW * splitRatio
                        ZStack {
                            Rectangle()
                                .fill(Color.white.opacity(0.85))
                                .frame(width: 1, height: displayH)
                                .shadow(color: .black.opacity(0.7), radius: 3, x: 0, y: 0)

                            Circle()
                                .fill(Color(white: 0.10).opacity(0.82))
                                .overlay(
                                    Circle()
                                        .stroke(Color.white.opacity(isDraggingDivider ? 0.95 : 0.55), lineWidth: 1)
                                )
                                .frame(width: isDraggingDivider ? 34 : 30, height: isDraggingDivider ? 34 : 30)
                                .shadow(color: .black.opacity(0.5), radius: 8, x: 0, y: 2)
                                .overlay(
                                    HStack(spacing: 3) {
                                        Image(systemName: "chevron.left")
                                            .font(.system(size: 8.5, weight: .semibold))
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 8.5, weight: .semibold))
                                    }
                                    .foregroundStyle(.white.opacity(0.92))
                                )
                                .animation(.spring(response: 0.2, dampingFraction: 0.8), value: isDraggingDivider)
                        }
                        .position(x: lineX, y: displayH / 2)
                        .contentShape(Rectangle().size(width: 44, height: displayH))
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    isDraggingDivider = true
                                    splitRatio = min(max(value.location.x / max(displayW, 1), 0.0), 1.0)
                                }
                                .onEnded { _ in
                                    isDraggingDivider = false
                                }
                        )
                        .onHover { hovering in
                            if hovering {
                                NSCursor.resizeLeftRight.push()
                            } else {
                                NSCursor.pop()
                            }
                        }
                    }
                }
                .frame(width: displayW, height: displayH)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.55), radius: 28, x: 0, y: 12)
                .offset(panOffset)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            if zoomScale > 1.01 {
                                panOffset = CGSize(
                                    width: dragStartPan.width + value.translation.width,
                                    height: dragStartPan.height + value.translation.height
                                )
                            } else {
                                splitRatio = min(max(value.location.x / max(displayW, 1), 0.0), 1.0)
                            }
                        }
                        .onEnded { _ in
                            if zoomScale > 1.01 {
                                dragStartPan = panOffset
                            }
                        }
                )
                .gesture(
                    MagnificationGesture()
                        .onChanged { mag in
                            let next = min(max(mag, 1.0), 4.0)
                            zoomScale = next
                            if next <= 1.01 {
                                panOffset = .zero
                                dragStartPan = .zero
                            }
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if zoomScale > 1.01 {
                            zoomScale = 1.0
                            panOffset = .zero
                            dragStartPan = .zero
                        } else {
                            zoomScale = 2.0
                        }
                    }
                }

                // Minimal Monochrome HUD
                VStack {
                    HStack {
                        hudPill("원본", emphasized: false)
                        Spacer()
                        hudPill(isPeekingOriginal ? "원본" : afterLabel, emphasized: !isPeekingOriginal)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 16)

                    Spacer()

                    HStack(spacing: 8) {
                        HStack(spacing: 3) {
                            ForEach([1.0, 2.0, 4.0] as [CGFloat], id: \.self) { level in
                                let active = abs(zoomScale - level) < 0.05
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        zoomScale = level
                                        if level == 1.0 {
                                            panOffset = .zero
                                            dragStartPan = .zero
                                        }
                                    }
                                } label: {
                                    Text(level == 1.0 ? "맞춤" : "\(Int(level * 100))%")
                                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(
                                            Capsule().fill(active ? Color.white : Color.clear)
                                        )
                                        .foregroundStyle(active ? Color.black : Color.white.opacity(0.68))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Rectangle()
                            .fill(Color.white.opacity(0.14))
                            .frame(width: 1, height: 14)

                        Button {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                isPeekingOriginal.toggle()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: isPeekingOriginal ? "eye.fill" : "eye")
                                    .font(.system(size: 10.5, weight: .medium))
                                Text(isPeekingOriginal ? "비교 보기" : "원본만")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(isPeekingOriginal ? Color.white : Color.white.opacity(0.08))
                            )
                            .foregroundStyle(isPeekingOriginal ? Color.black : Color.white.opacity(0.85))
                        }
                        .buttonStyle(.plain)

                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                splitRatio = 0.5
                                zoomScale = 1.0
                                panOffset = .zero
                                dragStartPan = .zero
                                isPeekingOriginal = false
                            }
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 10.5, weight: .medium))
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                                .foregroundStyle(.white.opacity(0.78))
                        }
                        .buttonStyle(.plain)
                        .help("보기 초기화")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(white: 0.09).opacity(0.88), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.11), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 4)
                    .padding(.bottom, 16)
                }
            }
            .clipped()
        }
    }

    private func hudPill(_ text: String, emphasized: Bool) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(
                Capsule().fill(
                    emphasized
                        ? Color.white.opacity(0.92)
                        : Color(white: 0.09).opacity(0.82)
                )
            )
            .overlay(
                Capsule().stroke(Color.white.opacity(emphasized ? 0 : 0.14), lineWidth: 0.8)
            )
            .foregroundStyle(emphasized ? Color.black : Color.white.opacity(0.85))
    }

    private func aspectFitSize(imageSize: CGSize, containerSize: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return containerSize }
        let widthRatio = containerSize.width / imageSize.width
        let heightRatio = containerSize.height / imageSize.height
        let ratio = min(widthRatio, heightRatio)
        return CGSize(width: imageSize.width * ratio, height: imageSize.height * ratio)
    }
}
