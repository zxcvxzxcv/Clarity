import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum HomeCardKind: Equatable {
    case upscale
    case edit
    case pixelArt
}

struct HomeView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var editorState: EditorState

    @ViewState private var hoveredCard: HomeCardKind? = nil
    @ViewState private var dropTargetedCard: HomeCardKind? = nil

    var body: some View {
        ZStack {
            StudioPalette.canvas
                .ignoresSafeArea()

            VStack(spacing: 36) {
                // Brand Header
                VStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.19), Color(white: 0.08)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 58, height: 58)
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
                            )

                        Image(systemName: "sparkles")
                            .font(.system(size: 23, weight: .light))
                            .foregroundStyle(.white.opacity(0.92))
                    }

                    Text("Clarity")
                        .font(.system(size: 28, weight: .semibold))
                        .tracking(-0.5)
                        .foregroundStyle(StudioPalette.textPrimary)

                    Text("원하는 작업을 선택하거나 카드 위에 사진을 끌어다 놓으세요")
                        .font(.system(size: 13))
                        .foregroundStyle(StudioPalette.textSecondary)
                }

                // Three Monochrome Studio Cards
                HStack(spacing: 16) {
                    modeCard(
                        kind: .upscale,
                        icon: "sparkles",
                        title: "AI 업스케일링",
                        subtitle: "흐린 사진을 2× · 4× 초해상도로 선명하게 복원",
                        tags: ["실사 2× · 4×", "일러스트", "전·후 비교"]
                    ) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            appState.mode = .upscale
                        }
                    } onDropURLs: { urls in
                        appState.addURLs(urls)
                        withAnimation(.easeInOut(duration: 0.18)) {
                            appState.mode = .upscale
                        }
                    }

                    modeCard(
                        kind: .edit,
                        icon: "slider.horizontal.3",
                        title: "사진 편집",
                        subtitle: "자르기, 필터, 모자이크, 텍스트, 크기 조절까지 한 번에",
                        tags: ["자르기 · 회전", "모자이크", "텍스트 · 압축"]
                    ) {
                        editorState.autoEnablePixelArtOnNextLoad = false
                        if editorState.activeTab == .pixelArt {
                            editorState.activeTab = .transform
                        }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            appState.mode = .edit
                        }
                    } onDropURLs: { urls in
                        editorState.autoEnablePixelArtOnNextLoad = false
                        editorState.activeTab = .transform
                        if let first = urls.first(where: { SupportedImageFormats.isSupported($0) }) {
                            editorState.loadImage(from: first)
                        }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            appState.mode = .edit
                        }
                    }

                    modeCard(
                        kind: .pixelArt,
                        icon: "square.grid.3x3",
                        title: "픽셀 아트",
                        subtitle: "사진을 레트로 도트 스타일과 컬러 팔레트로 변환",
                        tags: ["도트 해상도", "레트로 팔레트", "디더링"]
                    ) {
                        editorState.activeTab = .pixelArt
                        editorState.autoEnablePixelArtOnNextLoad = true
                        if editorState.hasImage && !editorState.params.pixelArtEnabled {
                            editorState.params.pixelArtEnabled = true
                            editorState.params.exportFormat = .png
                            editorState.rerenderPreview(immediate: true)
                        }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            appState.mode = .edit
                        }
                    } onDropURLs: { urls in
                        editorState.activeTab = .pixelArt
                        editorState.autoEnablePixelArtOnNextLoad = true
                        if let first = urls.first(where: { SupportedImageFormats.isSupported($0) }) {
                            editorState.loadImage(from: first)
                        }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            appState.mode = .edit
                        }
                    }
                }

                // Subtle Footer Metadata
                HStack(spacing: 12) {
                    Text("Apple Silicon GPU")
                    Text("·")
                    Text("100% 오프라인 로컬 처리")
                    Text("·")
                    Text("무제한 무료")
                }
                .font(.system(size: 11))
                .foregroundStyle(StudioPalette.textMuted)
            }
            .padding(36)
        }
    }

    private func modeCard(
        kind: HomeCardKind,
        icon: String,
        title: String,
        subtitle: String,
        tags: [String],
        action: @escaping () -> Void,
        onDropURLs: @escaping ([URL]) -> Void
    ) -> some View {
        let isHovered = (hoveredCard == kind)
        let isDrop = (dropTargetedCard == kind)
        let active = isHovered || isDrop

        return Button(action: action) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(active ? Color.white : Color.white.opacity(0.07))
                            .frame(width: 40, height: 40)

                        Image(systemName: icon)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(active ? Color.black : Color.white.opacity(0.88))
                    }

                    Spacer()

                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(active ? Color.white : StudioPalette.textMuted)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(StudioPalette.textPrimary)

                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 6)

                HStack(spacing: 5) {
                    ForEach(tags, id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule().fill(Color.white.opacity(active ? 0.11 : 0.05))
                            )
                            .foregroundStyle(StudioPalette.textSecondary)
                    }
                }
            }
            .padding(20)
            .frame(width: 274, height: 220, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(active ? StudioPalette.surfaceElevated : StudioPalette.sidebar)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(
                        isDrop ? Color.white : (isHovered ? Color.white.opacity(0.45) : StudioPalette.hairline),
                        lineWidth: isDrop ? 1.5 : 0.9
                    )
            )
            .shadow(color: .black.opacity(active ? 0.45 : 0.25), radius: active ? 20 : 12, x: 0, y: 8)
            .animation(.easeOut(duration: 0.16), value: active)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredCard = hovering ? kind : (hoveredCard == kind ? nil : hoveredCard)
        }
        .onDrop(of: [.fileURL], isTargeted: Binding(
            get: { dropTargetedCard == kind },
            set: { targeted in
                dropTargetedCard = targeted ? kind : (dropTargetedCard == kind ? nil : dropTargetedCard)
            }
        )) { providers in
            extractDroppedURLs(from: providers, completion: onDropURLs)
        }
    }

    private func extractDroppedURLs(from providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) -> Bool {
        let valid = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !valid.isEmpty else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []

        for provider in valid {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    lock.withLock { urls.append(url) }
                } else if let url = item as? URL {
                    lock.withLock { urls.append(url) }
                }
            }
        }

        group.notify(queue: .main) {
            if !urls.isEmpty {
                completion(urls)
            }
        }
        return true
    }
}
