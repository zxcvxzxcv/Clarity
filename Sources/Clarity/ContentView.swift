import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var state: AppState
    @ObservedObject var editorState: EditorState

    var body: some View {
        ZStack {
            switch state.mode {
            case .home:
                HomeView(appState: state, editorState: editorState)
            case .upscale:
                UpscaleWorkspaceView(state: state, editorState: editorState)
            case .edit:
                EditorView(appState: state, editor: editorState)
            }

            // Shared Floating Monochrome Toast Banner
            if let toast = state.toastMessage {
                VStack {
                    HStack(spacing: 7) {
                        Image(systemName: state.toastIsError ? "exclamationmark.circle" : "checkmark")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(state.toastIsError ? Color.white.opacity(0.7) : .white)
                        Text(toast)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.94))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(white: 0.11).opacity(0.95), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 6)
                    .padding(.top, 14)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.28, dampingFraction: 0.85), value: state.toastMessage)
                .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 960, minHeight: 620)
    }
}

// MARK: - AI Upscale Workspace

struct UpscaleWorkspaceView: View {
    @ObservedObject var state: AppState
    @ObservedObject var editorState: EditorState
    @ViewState private var isDropTargeted: Bool = false

    var body: some View {
        ZStack {
            if state.items.isEmpty {
                emptyDropView
            } else {
                workspaceView
            }

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [8, 6]))
                    .background(Color.white.opacity(0.04).clipShape(RoundedRectangle(cornerRadius: 12)))
                    .padding(12)
                    .overlay(
                        VStack(spacing: 8) {
                            Image(systemName: "plus")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(.white)
                            Text("놓아서 사진 추가")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                        }
                        .padding(.horizontal, 26)
                        .padding(.vertical, 18)
                        .background(Color(white: 0.09).opacity(0.92), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.16), lineWidth: 0.8)
                        )
                    )
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    // MARK: - Empty Drop Screen

    private var emptyDropView: some View {
        ZStack {
            StudioPalette.canvas
                .ignoresSafeArea()

            VStack {
                HStack {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            state.mode = .home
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
                    Text("AI 업스케일링")
                        .font(.system(size: 24, weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(StudioPalette.textPrimary)

                    Text("Real-ESRGAN · Apple Silicon GPU 오프라인 초해상도")
                        .font(.system(size: 12.5))
                        .foregroundStyle(StudioPalette.textSecondary)
                }

                Button {
                    state.openFilePicker()
                } label: {
                    VStack(spacing: 14) {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(.white.opacity(0.72))

                        VStack(spacing: 5) {
                            Text("업스케일할 사진을 여기에 끌어다 놓으세요")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(StudioPalette.textPrimary)

                            Text("또는 클릭해서 파일 선택 (1장 또는 여러 장)")
                                .font(.system(size: 12))
                                .foregroundStyle(StudioPalette.textSecondary)
                        }

                        HStack(spacing: 6) {
                            ForEach(["JPG", "PNG", "WebP", "HEIC"], id: \.self) { fmt in
                                Text(fmt)
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.05)))
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.08), lineWidth: 0.6))
                                    .foregroundStyle(StudioPalette.textSecondary)
                            }
                        }
                        .padding(.top, 4)
                    }
                    .frame(width: 420, height: 196)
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
            .padding(32)
        }
    }

    // MARK: - Main Workspace

    private var workspaceView: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                stageView

                if state.items.count > 1 {
                    filmstripView
                }
            }

            Rectangle()
                .fill(StudioPalette.hairline)
                .frame(width: 1)

            inspectorSidebar
                .frame(width: 294)
        }
        .background(StudioPalette.canvas)
    }

    @ViewBuilder
    private var stageView: some View {
        if let item = state.selectedItem {
            ZStack {
                if let upscaled = item.upscaledImage, item.status == .done {
                    BeforeAfterView(
                        beforeImage: item.originalImage,
                        afterImage: upscaled,
                        afterLabel: item.appliedPreset?.title ?? "완료"
                    )
                    .id(item.id)
                } else {
                    ZStack {
                        StudioPalette.canvas

                        Image(nsImage: item.originalImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                            )
                            .shadow(color: .black.opacity(0.55), radius: 24, x: 0, y: 12)
                            .padding(32)

                        if case .processing(let progress, let stage) = item.status {
                            Color.black.opacity(0.62)
                            VStack(spacing: 12) {
                                GeometryReader { barGeo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(Color.white.opacity(0.14))
                                        Capsule()
                                            .fill(Color.white)
                                            .frame(width: max(barGeo.size.width * progress, 6))
                                            .animation(.easeOut(duration: 0.2), value: progress)
                                    }
                                }
                                .frame(width: 220, height: 3)

                                HStack(spacing: 8) {
                                    Text(stage)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.92))
                                    Text("\(Int(progress * 100))%")
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                            }
                            .padding(.horizontal, 26)
                            .padding(.vertical, 20)
                            .background(Color(white: 0.09).opacity(0.94), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
                            )
                        }

                        if case .failed(let message) = item.status {
                            VStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle")
                                    .font(.system(size: 22, weight: .light))
                                    .foregroundStyle(.white.opacity(0.8))
                                Text(message)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 300)
                            }
                            .padding(20)
                            .background(Color(white: 0.1).opacity(0.95), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.15), lineWidth: 0.8))
                        }

                        VStack {
                            HStack {
                                HStack(spacing: 6) {
                                    Text(item.fileName)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text("·")
                                        .foregroundStyle(.white.opacity(0.35))
                                    Text(item.formattedOriginalResolution)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                                .font(.system(size: 11.5, weight: .medium))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(Color(white: 0.09).opacity(0.85), in: Capsule())
                                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.7))
                                .foregroundStyle(.white.opacity(0.9))
                                Spacer()
                            }
                            .padding(16)
                            Spacer()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Multi-photo Filmstrip

    private var filmstripView: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(state.items) { item in
                    let isSelected = (item.id == state.selectedItem?.id)
                    Button {
                        state.selectedItemID = item.id
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(nsImage: item.originalImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 58, height: 46)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .opacity(isSelected ? 1.0 : 0.65)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .stroke(isSelected ? Color.white : Color.white.opacity(0.12), lineWidth: isSelected ? 1.5 : 0.8)
                                )

                            Group {
                                switch item.status {
                                case .done:
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(.black)
                                        .frame(width: 14, height: 14)
                                        .background(Circle().fill(.white))
                                case .processing:
                                    ProgressView()
                                        .controlSize(.mini)
                                        .padding(2)
                                        .background(Circle().fill(.black.opacity(0.75)))
                                case .failed:
                                    Image(systemName: "exclamationmark")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 14, height: 14)
                                        .background(Circle().fill(Color(white: 0.3)))
                                case .idle:
                                    EmptyView()
                                }
                            }
                            .padding(3)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("목록에서 제거", role: .destructive) {
                            state.removeItem(item.id)
                        }
                    }
                }

                Button {
                    state.openFilePicker()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .light))
                        .frame(width: 46, height: 46)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 0.8, dash: [4, 3])))
                        .foregroundStyle(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(StudioPalette.sidebar)
        .overlay(alignment: .top) {
            Rectangle().fill(StudioPalette.hairline).frame(height: 1)
        }
    }

    // MARK: - Right Inspector Sidebar

    private var inspectorSidebar: some View {
        VStack(spacing: 0) {
            // Top Navigation Bar
            HStack(spacing: 8) {
                StudioIconButton(systemName: "house", helpText: "홈으로", disabled: state.isBusy) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.mode = .home
                    }
                }

                modeSwitchPill

                Spacer()

                StudioIconButton(systemName: "plus", helpText: "사진 추가 (⌘O)", disabled: state.isBusy) {
                    state.openFilePicker()
                }
                StudioIconButton(systemName: "trash", helpText: "모두 비우기", disabled: state.isBusy) {
                    state.clearAll()
                }
            }
            .padding(14)

            Rectangle()
                .fill(StudioPalette.hairline)
                .frame(height: 1)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    if let item = state.selectedItem {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                Text(item.fileName)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(StudioPalette.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                if state.items.count > 1 {
                                    Button {
                                        state.removeItem(item.id)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(StudioPalette.textSecondary)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(state.isBusy)
                                }
                            }

                            HStack(spacing: 8) {
                                resolutionBox(
                                    label: "원본",
                                    resolution: item.formattedOriginalResolution,
                                    meta: PhotoItem.formatBytes(item.originalFileSize)
                                )

                                Image(systemName: "arrow.right")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(StudioPalette.textMuted)

                                if let outRes = item.formattedUpscaledResolution,
                                   let outBytes = item.upscaledFileSize,
                                   item.status == .done {
                                    resolutionBox(
                                        label: "결과",
                                        resolution: outRes,
                                        meta: PhotoItem.formatBytes(outBytes),
                                        highlighted: true
                                    )
                                } else {
                                    let scale = CGFloat(state.selectedPreset.finalScale)
                                    let estW = Int(item.originalPixelSize.width * scale)
                                    let estH = Int(item.originalPixelSize.height * scale)
                                    resolutionBox(
                                        label: "예상 \(state.selectedPreset.finalScale)×",
                                        resolution: "\(estW) × \(estH)",
                                        meta: state.selectedFormat.fileExtension.uppercased()
                                    )
                                }
                            }

                            if state.selectedPreset.finalScale == 4 &&
                                max(item.originalPixelSize.width, item.originalPixelSize.height) > 2500 {
                                Text("원본이 고해상도입니다. 2×로도 충분히 선명하고 빠릅니다.")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(StudioPalette.textSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 7)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        .padding(12)
                        .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(StudioPalette.hairline, lineWidth: 0.8))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("업스케일 모드")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(StudioPalette.textSecondary)

                        VStack(spacing: 6) {
                            ForEach(UpscalePreset.allCases) { preset in
                                presetRow(preset)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("저장 형식")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(StudioPalette.textSecondary)

                        HStack(spacing: 4) {
                            ForEach(OutputFormat.allCases) { fmt in
                                let active = (state.selectedFormat == fmt)
                                Button {
                                    withAnimation(.easeInOut(duration: 0.14)) {
                                        state.selectedFormat = fmt
                                    }
                                } label: {
                                    Text(fmt.title)
                                        .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.white.opacity(0.14) : Color.clear))
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? Color.white.opacity(0.20) : Color.clear, lineWidth: 0.7))
                                        .foregroundStyle(active ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                                }
                                .buttonStyle(.plain)
                                .disabled(state.isBusy)
                            }
                        }
                        .padding(3)
                        .background(StudioPalette.surface, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(StudioPalette.hairline, lineWidth: 0.8))
                    }
                }
                .padding(16)
            }

            Rectangle()
                .fill(StudioPalette.hairline)
                .frame(height: 1)

            // Bottom Actions
            VStack(spacing: 8) {
                if state.isBusy {
                    Button {
                        state.cancelUpscale()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 10))
                            Text("작업 중단")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.24), lineWidth: 0.8))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                } else if let item = state.selectedItem, item.status == .done {
                    StudioPrimaryButton(title: "원본 폴더에 저장", systemName: "arrow.down.to.line") {
                        state.saveNextToOriginal()
                    }

                    HStack(spacing: 6) {
                        StudioSecondaryButton(title: "다른 이름으로…") {
                            state.saveAs()
                        }

                        if let savedURL = item.savedURL {
                            Button {
                                state.revealInFinder(savedURL)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "folder")
                                        .font(.system(size: 10.5))
                                    Text("Finder")
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .background(StudioPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(StudioPalette.hairline, lineWidth: 0.8))
                                .foregroundStyle(StudioPalette.textPrimary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 8) {
                        Button {
                            state.upscaleSelected()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 10))
                                Text("다시 업스케일")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .foregroundStyle(StudioPalette.textSecondary)
                        }
                        .buttonStyle(.plain)

                        if let upscaledURL = item.upscaledURL {
                            Rectangle()
                                .fill(StudioPalette.hairline)
                                .frame(width: 1, height: 12)

                            Button {
                                editorState.loadImage(from: upscaledURL)
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    state.mode = .edit
                                }
                                state.showToast("업스케일 결과물을 편집기로 불러왔습니다.")
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "slider.horizontal.3")
                                        .font(.system(size: 10))
                                    Text("이 사진 편집하기")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .foregroundStyle(StudioPalette.textPrimary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if state.completedCount > 1 {
                        Button {
                            state.saveAllCompletedNextToOriginals()
                        } label: {
                            Text("완료된 \(state.completedCount)장 모두 저장")
                                .font(.system(size: 11))
                                .foregroundStyle(StudioPalette.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    StudioPrimaryButton(
                        title: "업스케일 시작",
                        systemName: "sparkles",
                        disabled: state.selectedItem == nil || !state.isEngineAvailable
                    ) {
                        state.upscaleSelected()
                    }

                    if state.items.count > 1 {
                        StudioSecondaryButton(
                            title: "전체 \(state.items.count)장 한꺼번에 처리",
                            disabled: !state.isEngineAvailable
                        ) {
                            state.upscaleAll()
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(StudioPalette.sidebar)
    }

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
        let active = (state.mode == mode)
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                state.mode = mode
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
        .disabled(state.isBusy)
    }

    private func resolutionBox(label: String, resolution: String, meta: String, highlighted: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(highlighted ? StudioPalette.textPrimary : StudioPalette.textMuted)
            Text(resolution)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(highlighted ? .white : StudioPalette.textPrimary)
            Text(meta)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(StudioPalette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 7).fill(highlighted ? Color.white.opacity(0.08) : Color.white.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(highlighted ? Color.white.opacity(0.22) : Color.clear, lineWidth: 0.8))
    }

    private func presetRow(_ preset: UpscalePreset) -> some View {
        let selected = (state.selectedPreset == preset)
        return Button {
            withAnimation(.easeInOut(duration: 0.14)) {
                state.selectedPreset = preset
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: preset.iconName)
                    .font(.system(size: 13, weight: selected ? .medium : .light))
                    .foregroundStyle(selected ? .white : StudioPalette.textSecondary)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(preset.title)
                            .font(.system(size: 12, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? .white : StudioPalette.textPrimary.opacity(0.85))

                        if let badge = preset.badge {
                            Text(badge)
                                .font(.system(size: 9, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(selected ? Color.white : Color.white.opacity(0.10)))
                                .foregroundStyle(selected ? .black : StudioPalette.textSecondary)
                        }
                    }

                    Text(preset.subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                ZStack {
                    Circle()
                        .stroke(selected ? Color.white : Color.white.opacity(0.2), lineWidth: 1)
                        .frame(width: 14, height: 14)

                    if selected {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 7, height: 7)
                    }
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9.5)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? StudioPalette.surfaceElevated : StudioPalette.surface.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? StudioPalette.borderStrong : StudioPalette.hairline, lineWidth: selected ? 1.0 : 0.8))
        }
        .buttonStyle(.plain)
        .disabled(state.isBusy)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let validProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !validProviders.isEmpty else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []

        for provider in validProviders {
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
                state.addURLs(urls)
            }
        }
        return true
    }
}
