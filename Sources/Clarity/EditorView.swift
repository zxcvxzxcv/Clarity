import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct EditorView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var editor: EditorState

    @ViewState private var isDropTargeted: Bool = false
    @ViewState private var brushCursorLocation: CGPoint? = nil
    @ViewState private var isDrawingBrush: Bool = false

    var body: some View {
        ZStack {
            if !editor.hasImage {
                emptyEditorDropView
            } else {
                editorWorkspace
            }

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [8, 6]))
                    .background(Color.white.opacity(0.04).clipShape(RoundedRectangle(cornerRadius: 12)))
                    .padding(12)
                    .overlay(
                        VStack(spacing: 8) {
                            Image(systemName: "photo")
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(.white)
                            Text("놓아서 사진 열기")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                        }
                        .padding(.horizontal, 26)
                        .padding(.vertical, 18)
                        .background(Color(white: 0.09).opacity(0.92), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 0.8))
                    )
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .onChange(of: editor.activeTab) { newTab in
            editor.isPeekingOriginal = false
            editor.rerenderPreview(immediate: true)
            if newTab == .export {
                editor.syncResizeFieldsToCroppedSize()
                editor.scheduleExportEstimate()
            }
        }
    }

    // MARK: - Empty Drop State

    private var emptyEditorDropView: some View {
        ZStack {
            StudioPalette.canvas
                .ignoresSafeArea()

            // Top back-to-home bar
            VStack {
                HStack {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            appState.mode = .home
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .semibold))
                            Text("홈")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(StudioPalette.surface, in: Capsule())
                        .overlay(Capsule().stroke(StudioPalette.hairline, lineWidth: 0.8))
                        .foregroundStyle(StudioPalette.textSecondary)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    modeSwitchPill
                }
                .padding(18)
                Spacer()
            }

            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text(editor.activeTab == .pixelArt ? "픽셀 아트" : "사진 편집")
                        .font(.system(size: 24, weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(StudioPalette.textPrimary)

                    Text(editor.activeTab == .pixelArt
                         ? "도트 해상도 · 컬러 팔레트 · 디더링 · 격자선"
                         : "자르기 · 회전 · 필터 · 픽셀 아트 · 모자이크 · 텍스트")
                        .font(.system(size: 12.5))
                        .foregroundStyle(StudioPalette.textSecondary)
                }

                Button {
                    editor.openFilePicker()
                } label: {
                    VStack(spacing: 14) {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(.white.opacity(0.72))

                        VStack(spacing: 5) {
                            Text(editor.activeTab == .pixelArt
                                 ? "픽셀 아트로 변환할 사진을 끌어다 놓으세요"
                                 : "편집할 사진을 여기에 끌어다 놓으세요")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(StudioPalette.textPrimary)

                            Text("또는 클릭해서 파일 선택")
                                .font(.system(size: 12))
                                .foregroundStyle(StudioPalette.textSecondary)
                        }
                    }
                    .frame(width: 420, height: 190)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(0.025))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Main Editor Workspace

    private var editorWorkspace: some View {
        HStack(spacing: 0) {
            editorCanvas

            Rectangle()
                .fill(StudioPalette.hairline)
                .frame(width: 1)

            editorSidebar
                .frame(width: 304)
        }
        .background(StudioPalette.canvas)
    }

    // MARK: - Interactive Canvas

    private var editorCanvas: some View {
        GeometryReader { geo in
            let displayImg = (editor.isPeekingOriginal ? editor.originalPreviewImage : editor.previewImage) ?? editor.originalPreviewImage
            let imgSize = displayImg?.size ?? CGSize(width: 1, height: 1)
            let fitted = aspectFitSize(
                imageSize: imgSize,
                containerSize: CGSize(
                    width: max(geo.size.width - 64, 80),
                    height: max(geo.size.height - 104, 80)
                )
            )

            ZStack {
                StudioPalette.canvas

                if let img = displayImg {
                    ZStack {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(editor.params.pixelArtEnabled && !editor.isPeekingOriginal ? .none : .high)
                            .frame(width: fitted.width, height: fitted.height)

                        // Interactive Crop Box Overlay (when in Transform tab & not peeking original)
                        if editor.activeTab == .transform && !editor.isPeekingOriginal {
                            CropOverlayView(
                                cropRect: Binding(
                                    get: { editor.params.cropRect },
                                    set: { newRect in
                                        editor.params.cropRect = newRect
                                        editor.syncResizeFieldsToCroppedSize()
                                    }
                                ),
                                imageSize: fitted,
                                aspectRatio: editor.selectedAspectRatio.ratio
                            )
                        }

                        // Interactive Mosaic / Blur Painting Layer
                        if editor.activeTab == .mosaic && !editor.isPeekingOriginal {
                            Color.clear
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { value in
                                            let pt = CGPoint(
                                                x: min(max(value.location.x / max(fitted.width, 1), 0), 1),
                                                y: min(max(value.location.y / max(fitted.height, 1), 0), 1)
                                            )
                                            brushCursorLocation = value.location
                                            if !isDrawingBrush {
                                                isDrawingBrush = true
                                                editor.startBrushStroke(at: pt)
                                            } else {
                                                editor.appendBrushPoint(pt)
                                            }
                                        }
                                        .onEnded { _ in
                                            isDrawingBrush = false
                                            editor.finishBrushStroke()
                                        }
                                )
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let loc):
                                        brushCursorLocation = loc
                                    case .ended:
                                        brushCursorLocation = nil
                                    }
                                }

                            if let cursor = brushCursorLocation {
                                let diameter = CGFloat(editor.brushDiameter) * min(fitted.width, fitted.height)
                                Circle()
                                    .stroke(Color.white.opacity(0.9), lineWidth: 1.2)
                                    .background(Circle().fill(Color.white.opacity(0.10)))
                                    .frame(width: max(diameter, 8), height: max(diameter, 8))
                                    .position(cursor)
                                    .allowsHitTesting(false)
                            }
                        }

                        // Interactive Text Position Handles
                        if editor.activeTab == .text && !editor.isPeekingOriginal {
                            ForEach(editor.params.textOverlays) { overlay in
                                let isSelected = (overlay.id == editor.selectedTextID)
                                let posX = overlay.position.x * fitted.width
                                let posY = overlay.position.y * fitted.height
                                let boxH = max(overlay.fontSizeRatio * fitted.height * 1.6, 28)
                                let boxW = max(CGFloat(max(overlay.text.count, 3)) * overlay.fontSizeRatio * fitted.height * 0.72, 72)

                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? Color.white.opacity(0.85) : Color.white.opacity(0.25),
                                        style: StrokeStyle(lineWidth: isSelected ? 1.2 : 0.8, dash: [4, 3])
                                    )
                                    .background(Color.white.opacity(isSelected ? 0.05 : 0.001))
                                    .frame(width: min(boxW, fitted.width * 0.92), height: min(boxH, fitted.height * 0.6))
                                    .position(x: posX, y: posY)
                                    .gesture(
                                        DragGesture(minimumDistance: 0)
                                            .onChanged { value in
                                                editor.selectedTextID = overlay.id
                                                let norm = CGPoint(
                                                    x: value.location.x / max(fitted.width, 1),
                                                    y: value.location.y / max(fitted.height, 1)
                                                )
                                                editor.moveTextOverlay(id: overlay.id, to: norm)
                                            }
                                            .onEnded { _ in
                                                editor.rerenderPreview(immediate: true)
                                            }
                                    )
                            }
                        }
                    }
                    .frame(width: fitted.width, height: fitted.height)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                    )
                    .shadow(color: .black.opacity(0.55), radius: 26, x: 0, y: 12)
                }

                // Top & Bottom Floating HUD
                VStack {
                    HStack {
                        HStack(spacing: 6) {
                            Text(editor.fileName)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("·")
                                .foregroundStyle(.white.opacity(0.35))
                            let outSz = editor.finalOutputSize
                            Text("\(Int(outSz.width)) × \(Int(outSz.height))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.68))
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color(white: 0.09).opacity(0.86), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.7))
                        .foregroundStyle(.white.opacity(0.9))

                        Spacer()

                        if editor.isPeekingOriginal {
                            Text("원본 보는 중")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .background(Color.white, in: Capsule())
                                .foregroundStyle(.black)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 16)

                    Spacer()

                    // Bottom Helper Bar
                    HStack(spacing: 8) {
                        if editor.activeTab == .mosaic {
                            Text("사진 위를 드래그해 가릴 영역을 칠하세요")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.65))
                                .padding(.horizontal, 6)
                        } else if editor.activeTab == .text {
                            Text("텍스트 박스를 드래그해 위치를 조절하세요")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.65))
                                .padding(.horizontal, 6)
                        } else if editor.activeTab == .transform {
                            Text("모서리나 안쪽을 드래그해 자르기 영역을 조절하세요")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.65))
                                .padding(.horizontal, 6)
                        }

                        if editor.params.hasAnyEdits {
                            if editor.activeTab == .mosaic || editor.activeTab == .text || editor.activeTab == .transform {
                                Rectangle()
                                    .fill(Color.white.opacity(0.14))
                                    .frame(width: 1, height: 14)
                            }

                            Button {
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    editor.isPeekingOriginal.toggle()
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: editor.isPeekingOriginal ? "eye.fill" : "eye")
                                        .font(.system(size: 10.5, weight: .medium))
                                    Text(editor.isPeekingOriginal ? "편집본 보기" : "원본 비교")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(editor.isPeekingOriginal ? Color.white : Color.white.opacity(0.08)))
                                .foregroundStyle(editor.isPeekingOriginal ? .black : .white.opacity(0.86))
                            }
                            .buttonStyle(.plain)

                            Button {
                                editor.resetAllEdits()
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .frame(width: 24, height: 24)
                                    .background(Circle().fill(Color.white.opacity(0.08)))
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                            .help("모든 편집 초기화")
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(white: 0.09).opacity(0.88), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.11), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 4)
                    .padding(.bottom, 16)
                    .opacity((editor.activeTab == .filter || editor.activeTab == .pixelArt || editor.activeTab == .export) && !editor.params.hasAnyEdits ? 0 : 1)
                }
            }
            .clipped()
        }
    }

    // MARK: - Right Inspector Sidebar

    private var editorSidebar: some View {
        VStack(spacing: 0) {
            // Top Navigation Header
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    StudioIconButton(systemName: "house", helpText: "홈으로") {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            appState.mode = .home
                        }
                    }

                    modeSwitchPill

                    Spacer()

                    StudioIconButton(systemName: "photo.badge.plus", helpText: "다른 사진 열기 (⌘O)") {
                        editor.openFilePicker()
                    }
                }

                // 5-Tool Monochrome Tab Bar
                HStack(spacing: 3) {
                    ForEach(EditorToolTab.allCases) { tab in
                        let active = (editor.activeTab == tab)
                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                editor.activeTab = tab
                            }
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: tab.iconName)
                                    .font(.system(size: 13, weight: active ? .semibold : .light))
                                Text(tab.title)
                                    .font(.system(size: 10, weight: active ? .semibold : .regular))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(active ? Color.white.opacity(0.13) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(active ? Color.white.opacity(0.20) : Color.clear, lineWidth: 0.7)
                            )
                            .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(StudioPalette.hairline, lineWidth: 0.8))
            }
            .padding(14)

            Rectangle()
                .fill(StudioPalette.hairline)
                .frame(height: 1)

            // Active Tool Controls
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    switch editor.activeTab {
                    case .transform:
                        transformControls
                    case .filter:
                        filterControls
                    case .pixelArt:
                        pixelArtControls
                    case .mosaic:
                        mosaicControls
                    case .text:
                        textControls
                    case .export:
                        exportControls
                    }
                }
                .padding(16)
            }

            Rectangle()
                .fill(StudioPalette.hairline)
                .frame(height: 1)

            // Bottom Save & Handoff Footer
            VStack(spacing: 8) {
                StudioPrimaryButton(
                    title: editor.isExporting ? "저장 처리 중…" : "원본 폴더에 저장",
                    systemName: "arrow.down.to.line",
                    disabled: editor.isExporting
                ) {
                    editor.saveNextToOriginal { msg, isErr in
                        appState.showToast(msg, isError: isErr)
                    }
                }

                HStack(spacing: 6) {
                    StudioSecondaryButton(title: "다른 이름으로…", disabled: editor.isExporting) {
                        editor.saveAs { msg, isErr in
                            appState.showToast(msg, isError: isErr)
                        }
                    }

                    if let savedURL = editor.lastSavedURL {
                        Button {
                            appState.revealInFinder(savedURL)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "folder")
                                    .font(.system(size: 10.5))
                                Text("Finder")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(StudioPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(StudioPalette.hairline, lineWidth: 0.8))
                            .foregroundStyle(StudioPalette.textPrimary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    Task {
                        if let tmpURL = await editor.renderTempFileForUpscale() {
                            appState.addURLs([tmpURL])
                            withAnimation(.easeInOut(duration: 0.16)) {
                                appState.mode = .upscale
                            }
                            appState.showToast("편집본을 AI 업스케일러로 불러왔습니다.")
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10.5))
                        Text("이 사진 AI 업스케일하기")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(StudioPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .disabled(editor.isExporting)
            }
            .padding(14)
        }
        .background(StudioPalette.sidebar)
    }

    // MARK: - Tool Panels

    private var transformControls: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("회전 · 반전")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(StudioPalette.textSecondary)

                HStack(spacing: 6) {
                    transformButton(icon: "rotate.left", label: "왼쪽 90°") {
                        editor.rotateCounterClockwise()
                    }
                    transformButton(icon: "rotate.right", label: "오른쪽 90°") {
                        editor.rotateClockwise()
                    }
                }

                HStack(spacing: 6) {
                    transformButton(icon: "arrow.left.and.right.righttriangle.left.righttriangle.right", label: "좌우 반전", active: editor.params.flipHorizontal) {
                        editor.toggleFlipHorizontal()
                    }
                    transformButton(icon: "arrow.up.and.down.righttriangle.up.righttriangle.down", label: "상하 반전", active: editor.params.flipVertical) {
                        editor.toggleFlipVertical()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("자르기 비율")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(StudioPalette.textSecondary)
                    Spacer()
                    if editor.params.hasCrop {
                        Button("자르기 초기화") {
                            editor.resetCrop()
                        }
                        .font(.system(size: 10.5))
                        .buttonStyle(.plain)
                        .foregroundStyle(StudioPalette.textSecondary)
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(CropAspectRatio.allCases) { ratio in
                        let active = (editor.selectedAspectRatio == ratio)
                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                editor.applyAspectRatio(ratio)
                            }
                        } label: {
                            Text(ratio.title)
                                .font(.system(size: 11.5, weight: active ? .semibold : .regular, design: .monospaced))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(active ? Color.white : StudioPalette.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(active ? Color.clear : StudioPalette.hairline, lineWidth: 0.8)
                                )
                                .foregroundStyle(active ? .black : StudioPalette.textPrimary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            let sz = editor.currentCroppedSize
            HStack {
                Text("자르기 결과 크기")
                    .font(.system(size: 11))
                    .foregroundStyle(StudioPalette.textSecondary)
                Spacer()
                Text("\(Int(sz.width)) × \(Int(sz.height)) px")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textPrimary)
            }
            .padding(10)
            .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(StudioPalette.hairline, lineWidth: 0.8))
        }
    }

    private func transformButton(icon: String, label: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? Color.white : StudioPalette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(active ? Color.clear : StudioPalette.hairline, lineWidth: 0.8)
            )
            .foregroundStyle(active ? .black : StudioPalette.textPrimary)
        }
        .buttonStyle(.plain)
    }

    private var filterControls: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("원클릭 필터")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(StudioPalette.textSecondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(PhotoFilterPreset.allCases) { preset in
                    let active = (editor.params.filter == preset)
                    Button {
                        editor.params.filter = preset
                        editor.rerenderPreview(immediate: true)
                    } label: {
                        VStack(spacing: 6) {
                            Group {
                                if let thumb = editor.filterThumbnails[preset] {
                                    Image(nsImage: thumb)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                } else {
                                    Color(white: 0.14)
                                }
                            }
                            .frame(height: 58)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(active ? Color.white : StudioPalette.hairline, lineWidth: active ? 1.6 : 0.8)
                            )

                            Text(preset.title)
                                .font(.system(size: 11, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            if editor.params.filter != .none {
                StudioSliderRow(
                    title: "필터 강도",
                    valueText: "\(Int(editor.params.filterIntensity * 100))%",
                    value: Binding(
                        get: { editor.params.filterIntensity },
                        set: { val in
                            editor.params.filterIntensity = val
                            editor.rerenderPreview(immediate: false)
                        }
                    ),
                    range: 0.0...1.0
                )
                .padding(12)
                .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.hairline, lineWidth: 0.8))
            }
        }
    }

    private var pixelArtControls: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Enable / Disable Switch Card
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("픽셀 아트 변환")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("도트 해상도 · 컬러 팔레트 · 디더링")
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.textMuted)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { editor.params.pixelArtEnabled },
                    set: { on in
                        editor.params.pixelArtEnabled = on
                        if on {
                            editor.params.exportFormat = .png
                        }
                        editor.rerenderPreview(immediate: true)
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            }
            .padding(12)
            .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.hairline, lineWidth: 0.8))

            VStack(alignment: .leading, spacing: 14) {
                // One-Click Authentic Pixel Art Style Presets
                VStack(alignment: .leading, spacing: 7) {
                    Text("빠른 스타일")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(StudioPalette.textSecondary)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        pixelStyleButton("클린 도트") {
                            editor.params.pixelArtEnabled = true
                            editor.params.pixelResolution = 64
                            editor.params.pixelPalette = .auto
                            editor.params.pixelColorCount = 12
                            editor.params.pixelOutlineStrength = 0.45
                            editor.params.pixelStylize = 0.75
                            editor.params.pixelDitherStrength = 0.08
                            editor.rerenderPreview(immediate: true)
                        }
                        pixelStyleButton("도트 RPG") {
                            editor.params.pixelArtEnabled = true
                            editor.params.pixelResolution = 64
                            editor.params.pixelPalette = .rpg
                            editor.params.pixelOutlineStrength = 0.55
                            editor.params.pixelStylize = 0.80
                            editor.params.pixelDitherStrength = 0.12
                            editor.rerenderPreview(immediate: true)
                        }
                        pixelStyleButton("레트로 8-bit") {
                            editor.params.pixelArtEnabled = true
                            editor.params.pixelResolution = 48
                            editor.params.pixelPalette = .retro8Bit
                            editor.params.pixelOutlineStrength = 0.50
                            editor.params.pixelStylize = 0.85
                            editor.params.pixelDitherStrength = 0.25
                            editor.rerenderPreview(immediate: true)
                        }
                        pixelStyleButton("게임보이") {
                            editor.params.pixelArtEnabled = true
                            editor.params.pixelResolution = 56
                            editor.params.pixelPalette = .gameboy
                            editor.params.pixelOutlineStrength = 0.35
                            editor.params.pixelStylize = 0.70
                            editor.params.pixelDitherStrength = 0.40
                            editor.rerenderPreview(immediate: true)
                        }
                    }
                }

                // Dot Resolution
                VStack(alignment: .leading, spacing: 8) {
                    StudioSliderRow(
                        title: "도트 해상도 (긴 변)",
                        valueText: "\(editor.params.pixelResolution) px",
                        value: Binding(
                            get: { Double(editor.params.pixelResolution) },
                            set: { val in
                                editor.params.pixelResolution = Int(val.rounded())
                                if !editor.params.pixelArtEnabled {
                                    editor.params.pixelArtEnabled = true
                                }
                                editor.rerenderPreview(immediate: false)
                            }
                        ),
                        range: 24...180
                    )

                    HStack(spacing: 5) {
                        ForEach([32, 48, 64, 96, 128], id: \.self) { res in
                            let active = (editor.params.pixelResolution == res && editor.params.pixelArtEnabled)
                            Button {
                                editor.params.pixelArtEnabled = true
                                editor.params.pixelResolution = res
                                editor.rerenderPreview(immediate: true)
                            } label: {
                                Text("\(res)")
                                    .font(.system(size: 10.5, weight: active ? .semibold : .regular, design: .monospaced))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5.5)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.white : StudioPalette.canvas))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? Color.clear : StudioPalette.hairline, lineWidth: 0.7))
                                    .foregroundStyle(active ? .black : StudioPalette.textPrimary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(12)
                .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.hairline, lineWidth: 0.8))

                // Pixel Art Feel Controls: Outline + Edge/Color Stylization
                VStack(spacing: 12) {
                    StudioSliderRow(
                        title: "윤곽선 (1px 도트 선)",
                        valueText: "\(Int(editor.params.pixelOutlineStrength * 100))%",
                        value: Binding(
                            get: { editor.params.pixelOutlineStrength },
                            set: { val in
                                editor.params.pixelArtEnabled = true
                                editor.params.pixelOutlineStrength = val
                                editor.rerenderPreview(immediate: false)
                            }
                        ),
                        range: 0.0...1.0
                    )

                    StudioSliderRow(
                        title: "도트화 강조 (색감 · 정리)",
                        valueText: "\(Int(editor.params.pixelStylize * 100))%",
                        value: Binding(
                            get: { editor.params.pixelStylize },
                            set: { val in
                                editor.params.pixelArtEnabled = true
                                editor.params.pixelStylize = val
                                editor.rerenderPreview(immediate: false)
                            }
                        ),
                        range: 0.0...1.0
                    )
                }
                .padding(12)
                .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.hairline, lineWidth: 0.8))

                // Palette Presets
                VStack(alignment: .leading, spacing: 8) {
                    Text("컬러 팔레트")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(StudioPalette.textSecondary)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(PixelPalettePreset.allCases) { preset in
                            let active = (editor.params.pixelPalette == preset && editor.params.pixelArtEnabled)
                            Button {
                                editor.params.pixelArtEnabled = true
                                editor.params.pixelPalette = preset
                                editor.rerenderPreview(immediate: true)
                            } label: {
                                HStack(spacing: 7) {
                                    HStack(spacing: 2) {
                                        ForEach(Array(preset.previewHexColors.enumerated()), id: \.offset) { _, hex in
                                            RoundedRectangle(cornerRadius: 1.5)
                                                .fill(colorFromHex(hex))
                                                .frame(width: 7, height: 14)
                                        }
                                    }

                                    Text(preset.title)
                                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                                        .foregroundStyle(active ? .white : StudioPalette.textPrimary)

                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(active ? StudioPalette.surfaceElevated : StudioPalette.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(active ? StudioPalette.borderStrong : StudioPalette.hairline, lineWidth: active ? 1.0 : 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Color count (only for Auto adaptive palette)
                if editor.params.pixelPalette == .auto {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("색상 수")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(StudioPalette.textSecondary)

                        HStack(spacing: 5) {
                            ForEach([6, 12, 16, 24, 32], id: \.self) { count in
                                let active = (editor.params.pixelColorCount == count)
                                Button {
                                    editor.params.pixelArtEnabled = true
                                    editor.params.pixelColorCount = count
                                    editor.rerenderPreview(immediate: true)
                                } label: {
                                    Text("\(count)색")
                                        .font(.system(size: 10.5, weight: active ? .semibold : .regular, design: .monospaced))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.white : StudioPalette.surface))
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? Color.clear : StudioPalette.hairline, lineWidth: 0.7))
                                        .foregroundStyle(active ? .black : StudioPalette.textPrimary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Dithering & Grid
                VStack(spacing: 12) {
                    StudioSliderRow(
                        title: "디더링 (레트로 패턴)",
                        valueText: "\(Int(editor.params.pixelDitherStrength * 100))%",
                        value: Binding(
                            get: { editor.params.pixelDitherStrength },
                            set: { val in
                                editor.params.pixelArtEnabled = true
                                editor.params.pixelDitherStrength = val
                                editor.rerenderPreview(immediate: false)
                            }
                        ),
                        range: 0.0...1.0
                    )

                    toggleChip("도트 격자선 표시", active: editor.params.pixelGridVisible) {
                        editor.params.pixelArtEnabled = true
                        editor.params.pixelGridVisible.toggle()
                        editor.rerenderPreview(immediate: true)
                    }
                }
                .padding(12)
                .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.hairline, lineWidth: 0.8))
            }
            .opacity(editor.params.pixelArtEnabled ? 1.0 : 0.55)
        }
    }

    private func pixelStyleButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7.5)
                .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(StudioPalette.hairline, lineWidth: 0.8))
                .foregroundStyle(StudioPalette.textPrimary)
        }
        .buttonStyle(.plain)
    }

    private func colorFromHex(_ hex: UInt32) -> Color {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    private var mosaicControls: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("브러시 종류")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(StudioPalette.textSecondary)

                HStack(spacing: 4) {
                    ForEach(BrushEffectKind.allCases) { kind in
                        let active = (editor.brushKind == kind)
                        Button {
                            editor.brushKind = kind
                        } label: {
                            Text(kind.title)
                                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(active ? Color.white.opacity(0.14) : Color.clear)
                                )
                                .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(StudioPalette.hairline, lineWidth: 0.8))
            }

            VStack(spacing: 14) {
                StudioSliderRow(
                    title: "브러시 크기",
                    valueText: "\(Int(editor.brushDiameter * 100))",
                    value: $editor.brushDiameter,
                    range: 0.02...0.22
                )

                StudioSliderRow(
                    title: editor.brushKind == .mosaic ? "모자이크 강도" : "블러 강도",
                    valueText: "\(Int(editor.brushIntensity * 100))%",
                    value: $editor.brushIntensity,
                    range: 0.2...1.0
                )
            }
            .padding(12)
            .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.hairline, lineWidth: 0.8))

            HStack(spacing: 6) {
                StudioSecondaryButton(
                    title: "실행 취소",
                    systemName: "arrow.uturn.backward",
                    disabled: editor.params.brushStrokes.isEmpty
                ) {
                    editor.undoLastBrushStroke()
                }

                StudioSecondaryButton(
                    title: "모두 지우기",
                    systemName: "trash",
                    disabled: editor.params.brushStrokes.isEmpty
                ) {
                    editor.clearBrushStrokes()
                }
            }

            Text("얼굴, 번호판, 개인정보 위를 마우스로 문질러 가릴 수 있습니다. 저장 시 원본 해상도에 맞춰 깔끔하게 적용됩니다.")
                .font(.system(size: 10.5))
                .foregroundStyle(StudioPalette.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var textControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("텍스트 / 워터마크")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(StudioPalette.textSecondary)
                Spacer()
                Button {
                    editor.addTextOverlay()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                        Text("추가")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(Color.white, in: Capsule())
                    .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
            }

            if editor.params.textOverlays.isEmpty {
                VStack(spacing: 8) {
                    Text("추가된 텍스트가 없습니다")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                    Text("우측 상단 '추가' 버튼을 눌러 자막이나 워터마크를 넣어보세요.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.textMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.hairline, lineWidth: 0.8))
            } else {
                // Layer selector chips if multiple texts exist
                if editor.params.textOverlays.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(editor.params.textOverlays) { item in
                                let active = (item.id == editor.selectedTextID)
                                Button {
                                    editor.selectedTextID = item.id
                                } label: {
                                    Text(item.text.isEmpty ? "(빈 텍스트)" : item.text)
                                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                                        .lineLimit(1)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(active ? Color.white : StudioPalette.surface))
                                        .foregroundStyle(active ? .black : StudioPalette.textSecondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if let idx = editor.selectedTextIndex {
                    VStack(alignment: .leading, spacing: 14) {
                        // Text input
                        TextField(
                            "문구 입력",
                            text: Binding(
                                get: { editor.params.textOverlays[idx].text },
                                set: { val in
                                    editor.params.textOverlays[idx].text = val
                                    editor.rerenderPreview(immediate: false)
                                }
                            )
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(9)
                        .background(StudioPalette.canvas, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.14), lineWidth: 0.8))

                        // Font style
                        HStack(spacing: 4) {
                            ForEach(TextFontStyle.allCases) { style in
                                let active = (editor.params.textOverlays[idx].fontStyle == style)
                                Button {
                                    editor.params.textOverlays[idx].fontStyle = style
                                    editor.rerenderPreview(immediate: true)
                                } label: {
                                    Text(style.title)
                                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.white.opacity(0.15) : Color.clear))
                                        .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(StudioPalette.canvas, in: RoundedRectangle(cornerRadius: 7))

                        // Color swatches
                        HStack(spacing: 8) {
                            Text("색상")
                                .font(.system(size: 11))
                                .foregroundStyle(StudioPalette.textSecondary)
                            Spacer()
                            ForEach(TextColorPreset.allCases) { preset in
                                let active = (editor.params.textOverlays[idx].colorPreset == preset)
                                Button {
                                    editor.params.textOverlays[idx].colorPreset = preset
                                    editor.rerenderPreview(immediate: true)
                                } label: {
                                    Circle()
                                        .fill(preset.swiftUIColor)
                                        .frame(width: 20, height: 20)
                                        .overlay(
                                            Circle()
                                                .stroke(active ? Color.white : Color.white.opacity(0.25), lineWidth: active ? 2 : 0.8)
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(preset.title)
                            }
                        }

                        StudioSliderRow(
                            title: "글자 크기",
                            valueText: "\(Int(editor.params.textOverlays[idx].fontSizeRatio * 1000))",
                            value: Binding(
                                get: { Double(editor.params.textOverlays[idx].fontSizeRatio) },
                                set: { val in
                                    editor.params.textOverlays[idx].fontSizeRatio = CGFloat(val)
                                    editor.rerenderPreview(immediate: false)
                                }
                            ),
                            range: 0.02...0.16
                        )

                        StudioSliderRow(
                            title: "투명도 (워터마크)",
                            valueText: "\(Int(editor.params.textOverlays[idx].opacity * 100))%",
                            value: Binding(
                                get: { editor.params.textOverlays[idx].opacity },
                                set: { val in
                                    editor.params.textOverlays[idx].opacity = val
                                    editor.rerenderPreview(immediate: false)
                                }
                            ),
                            range: 0.15...1.0
                        )

                        HStack(spacing: 6) {
                            toggleChip("그림자", active: editor.params.textOverlays[idx].hasShadow) {
                                editor.params.textOverlays[idx].hasShadow.toggle()
                                editor.rerenderPreview(immediate: true)
                            }
                            toggleChip("배경 박스", active: editor.params.textOverlays[idx].hasBackdrop) {
                                editor.params.textOverlays[idx].hasBackdrop.toggle()
                                editor.rerenderPreview(immediate: true)
                            }
                        }

                        Button {
                            editor.deleteSelectedText()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "trash")
                                    .font(.system(size: 10.5))
                                Text("선택한 텍스트 삭제")
                                    .font(.system(size: 11))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .foregroundStyle(StudioPalette.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.hairline, lineWidth: 0.8))
                }
            }
        }
    }

    private func toggleChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6.5)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.white : StudioPalette.canvas))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? Color.clear : StudioPalette.hairline, lineWidth: 0.8))
                .foregroundStyle(active ? .black : StudioPalette.textSecondary)
        }
        .buttonStyle(.plain)
    }

    private var exportControls: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Resize toggle + inputs
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("해상도 크기 조절")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(StudioPalette.textSecondary)
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { editor.params.resizeEnabled },
                        set: { on in
                            editor.params.resizeEnabled = on
                            if on {
                                let sz = editor.currentCroppedSize
                                if editor.params.targetWidth <= 0 {
                                    editor.params.targetWidth = Int(sz.width)
                                    editor.params.targetHeight = Int(sz.height)
                                    editor.widthText = "\(editor.params.targetWidth)"
                                    editor.heightText = "\(editor.params.targetHeight)"
                                }
                            }
                            editor.scheduleExportEstimate()
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                }

                // Quick scale presets
                HStack(spacing: 5) {
                    quickSizeChip("원본") { editor.applyQuickResizePercent(1.0) }
                    quickSizeChip("75%") { editor.applyQuickResizePercent(0.75) }
                    quickSizeChip("50%") { editor.applyQuickResizePercent(0.5) }
                    quickSizeChip("1920") { editor.applyQuickLongEdge(1920) }
                    quickSizeChip("1080") { editor.applyQuickLongEdge(1080) }
                }

                if editor.params.resizeEnabled {
                    HStack(spacing: 6) {
                        dimensionField(
                            label: "가로",
                            text: Binding(
                                get: { editor.widthText },
                                set: { editor.updateWidthFromInput($0) }
                            )
                        )

                        Button {
                            editor.lockAspectRatio.toggle()
                        } label: {
                            Image(systemName: editor.lockAspectRatio ? "link" : "link.badge.plus")
                                .font(.system(size: 11.5))
                                .frame(width: 26, height: 26)
                                .background(StudioPalette.canvas, in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(editor.lockAspectRatio ? .white : StudioPalette.textMuted)
                        }
                        .buttonStyle(.plain)
                        .help(editor.lockAspectRatio ? "비율 고정 켜짐" : "비율 고정 꺼짐")

                        dimensionField(
                            label: "세로",
                            text: Binding(
                                get: { editor.heightText },
                                set: { editor.updateHeightFromInput($0) }
                            )
                        )
                    }
                }
            }
            .padding(12)
            .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.hairline, lineWidth: 0.8))

            // Format & JPG quality compression
            VStack(alignment: .leading, spacing: 12) {
                Text("저장 형식 · 용량 압축")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(StudioPalette.textSecondary)

                HStack(spacing: 4) {
                    ForEach(OutputFormat.allCases) { fmt in
                        let active = (editor.params.exportFormat == fmt)
                        Button {
                            editor.params.exportFormat = fmt
                            editor.scheduleExportEstimate()
                        } label: {
                            Text(fmt.title)
                                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.white.opacity(0.14) : Color.clear))
                                .foregroundStyle(active ? .white : StudioPalette.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(StudioPalette.canvas, in: RoundedRectangle(cornerRadius: 7))

                if editor.params.exportFormat == .jpg {
                    StudioSliderRow(
                        title: "JPG 화질",
                        valueText: "\(Int(editor.params.jpgQuality * 100))%",
                        value: Binding(
                            get: { editor.params.jpgQuality },
                            set: { val in
                                editor.params.jpgQuality = val
                                editor.scheduleExportEstimate()
                            }
                        ),
                        range: 0.45...1.0
                    )
                }

                // Live Size Comparison
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("최종 해상도")
                            .font(.system(size: 10))
                            .foregroundStyle(StudioPalette.textMuted)
                        let outSz = editor.finalOutputSize
                        Text("\(Int(outSz.width)) × \(Int(outSz.height))")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(StudioPalette.textPrimary)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("예상 용량")
                            .font(.system(size: 10))
                            .foregroundStyle(StudioPalette.textMuted)
                        if let est = editor.estimatedExportBytes {
                            Text(PhotoItem.formatBytes(est))
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white)
                        } else {
                            Text("계산 중…")
                                .font(.system(size: 11))
                                .foregroundStyle(StudioPalette.textMuted)
                        }
                    }
                }
                .padding(.top, 4)
            }
            .padding(12)
            .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(StudioPalette.hairline, lineWidth: 0.8))
        }
    }

    private func quickSizeChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5.5)
                .background(StudioPalette.canvas, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(StudioPalette.hairline, lineWidth: 0.7))
                .foregroundStyle(StudioPalette.textPrimary)
        }
        .buttonStyle(.plain)
    }

    private func dimensionField(label: String, text: Binding<String>) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(StudioPalette.textMuted)
            TextField("", text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(StudioPalette.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(StudioPalette.canvas, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(StudioPalette.hairline, lineWidth: 0.8))
    }

    // MARK: - Shared Mode Switch Pill

    private var modeSwitchPill: some View {
        HStack(spacing: 2) {
            modePillButton("업스케일", mode: .upscale)
            modePillButton("편집", mode: .edit)
        }
        .padding(2.5)
        .background(StudioPalette.surface, in: Capsule())
        .overlay(Capsule().stroke(StudioPalette.hairline, lineWidth: 0.8))
    }

    private func modePillButton(_ title: String, mode: AppWorkspaceMode) -> some View {
        let active = (appState.mode == mode)
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                appState.mode = mode
            }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(Capsule().fill(active ? Color.white : Color.clear))
                .foregroundStyle(active ? .black : StudioPalette.textSecondary)
        }
        .buttonStyle(.plain)
    }

    private func aspectFitSize(imageSize: CGSize, containerSize: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return containerSize }
        let ratio = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        return CGSize(width: imageSize.width * ratio, height: imageSize.height * ratio)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let valid = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !valid.isEmpty else { return false }

        valid[0].loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else {
                url = item as? URL
            }
            if let url {
                DispatchQueue.main.async {
                    editor.loadImage(from: url)
                }
            }
        }
        return true
    }
}

// MARK: - Interactive Crop Box Overlay

private struct CropOverlayView: View {
    @Binding var cropRect: CGRect
    let imageSize: CGSize
    let aspectRatio: CGFloat?

    @ViewState private var dragStartRect: CGRect = .zero

    private let minNormalizedSize: CGFloat = 0.08

    var body: some View {
        let pxRect = CGRect(
            x: cropRect.minX * imageSize.width,
            y: cropRect.minY * imageSize.height,
            width: cropRect.width * imageSize.width,
            height: cropRect.height * imageSize.height
        )

        ZStack(alignment: .topLeading) {
            // Dimmed mask outside crop box
            Path { path in
                path.addRect(CGRect(origin: .zero, size: imageSize))
                path.addRect(pxRect)
            }
            .fill(Color.black.opacity(0.58), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            // Draggable Crop Frame + Rule-of-thirds grid
            ZStack {
                Rectangle()
                    .fill(Color.white.opacity(0.001))

                // Rule of thirds lines
                Path { p in
                    let w = pxRect.width
                    let h = pxRect.height
                    p.move(to: CGPoint(x: w / 3, y: 0))
                    p.addLine(to: CGPoint(x: w / 3, y: h))
                    p.move(to: CGPoint(x: 2 * w / 3, y: 0))
                    p.addLine(to: CGPoint(x: 2 * w / 3, y: h))
                    p.move(to: CGPoint(x: 0, y: h / 3))
                    p.addLine(to: CGPoint(x: w, y: h / 3))
                    p.move(to: CGPoint(x: 0, y: 2 * h / 3))
                    p.addLine(to: CGPoint(x: w, y: 2 * h / 3))
                }
                .stroke(Color.white.opacity(0.28), lineWidth: 0.7)

                Rectangle()
                    .stroke(Color.white.opacity(0.92), lineWidth: 1.2)
            }
            .frame(width: max(pxRect.width, 1), height: max(pxRect.height, 1))
            .offset(x: pxRect.minX, y: pxRect.minY)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        if dragStartRect == .zero { dragStartRect = cropRect }
                        let dx = value.translation.width / max(imageSize.width, 1)
                        let dy = value.translation.height / max(imageSize.height, 1)
                        let nx = min(max(dragStartRect.minX + dx, 0), 1 - dragStartRect.width)
                        let ny = min(max(dragStartRect.minY + dy, 0), 1 - dragStartRect.height)
                        cropRect = CGRect(x: nx, y: ny, width: dragStartRect.width, height: dragStartRect.height)
                    }
                    .onEnded { _ in
                        dragStartRect = .zero
                    }
            )

            // 4 Corner Handles
            cornerHandle(at: CGPoint(x: pxRect.minX, y: pxRect.minY), corner: .topLeft)
            cornerHandle(at: CGPoint(x: pxRect.maxX, y: pxRect.minY), corner: .topRight)
            cornerHandle(at: CGPoint(x: pxRect.minX, y: pxRect.maxY), corner: .bottomLeft)
            cornerHandle(at: CGPoint(x: pxRect.maxX, y: pxRect.maxY), corner: .bottomRight)
        }
        .frame(width: imageSize.width, height: imageSize.height)
    }

    private enum Corner { case topLeft, topRight, bottomLeft, bottomRight }

    private func cornerHandle(at point: CGPoint, corner: Corner) -> some View {
        Circle()
            .fill(Color.white)
            .overlay(Circle().stroke(Color.black.opacity(0.45), lineWidth: 1))
            .frame(width: 12, height: 12)
            .shadow(color: .black.opacity(0.5), radius: 3)
            .position(point)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        if dragStartRect == .zero { dragStartRect = cropRect }
                        let dx = value.translation.width / max(imageSize.width, 1)
                        let dy = value.translation.height / max(imageSize.height, 1)
                        updateCrop(corner: corner, dx: dx, dy: dy)
                    }
                    .onEnded { _ in
                        dragStartRect = .zero
                    }
            )
    }

    private func updateCrop(corner: Corner, dx: CGFloat, dy: CGFloat) {
        var minX = dragStartRect.minX
        var maxX = dragStartRect.maxX
        var minY = dragStartRect.minY
        var maxY = dragStartRect.maxY

        switch corner {
        case .topLeft:
            minX = min(max(minX + dx, 0), maxX - minNormalizedSize)
            minY = min(max(minY + dy, 0), maxY - minNormalizedSize)
        case .topRight:
            maxX = max(min(maxX + dx, 1), minX + minNormalizedSize)
            minY = min(max(minY + dy, 0), maxY - minNormalizedSize)
        case .bottomLeft:
            minX = min(max(minX + dx, 0), maxX - minNormalizedSize)
            maxY = max(min(maxY + dy, 1), minY + minNormalizedSize)
        case .bottomRight:
            maxX = max(min(maxX + dx, 1), minX + minNormalizedSize)
            maxY = max(min(maxY + dy, 1), minY + minNormalizedSize)
        }

        if let targetRatio = aspectRatio, imageSize.height > 0 {
            let imgAspect = imageSize.width / imageSize.height
            let normRatio = targetRatio / imgAspect // normW / normH
            var w = maxX - minX
            var h = w / max(normRatio, 0.001)

            switch corner {
            case .topLeft:
                minY = maxY - h
                if minY < 0 {
                    minY = 0
                    h = maxY
                    w = h * normRatio
                    minX = maxX - w
                }
            case .topRight:
                minY = maxY - h
                if minY < 0 {
                    minY = 0
                    h = maxY
                    w = h * normRatio
                    maxX = minX + w
                }
            case .bottomLeft:
                maxY = minY + h
                if maxY > 1 {
                    maxY = 1
                    h = 1 - minY
                    w = h * normRatio
                    minX = maxX - w
                }
            case .bottomRight:
                maxY = minY + h
                if maxY > 1 {
                    maxY = 1
                    h = 1 - minY
                    w = h * normRatio
                    maxX = minX + w
                }
            }
        }

        let finalW = max(min(maxX, 1) - max(minX, 0), minNormalizedSize)
        let finalH = max(min(maxY, 1) - max(minY, 0), minNormalizedSize)
        let clampedX = min(max(minX, 0), 1 - finalW)
        let clampedY = min(max(minY, 0), 1 - finalH)
        cropRect = CGRect(x: clampedX, y: clampedY, width: finalW, height: finalH)
    }
}
