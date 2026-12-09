import AppKit
import SwiftUI

final class ClarityAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    weak var editorState: EditorState?
    var pendingOpenURLs: [URL] = []

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let state = self.appState {
                if state.mode == .edit, let first = urls.first {
                    self.editorState?.loadImage(from: first)
                } else {
                    state.addURLs(urls)
                    if state.mode == .home {
                        state.mode = .upscale
                    }
                }
            } else {
                self.pendingOpenURLs.append(contentsOf: urls)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.engine.cleanup()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct ClarityApp: App {
    @NSApplicationDelegateAdaptor(ClarityAppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()
    @StateObject private var editorState = EditorState()

    var body: some Scene {
        WindowGroup("Clarity") {
            ContentView(state: state, editorState: editorState)
                .onAppear {
                    appDelegate.appState = state
                    appDelegate.editorState = editorState
                    if !appDelegate.pendingOpenURLs.isEmpty {
                        let urls = appDelegate.pendingOpenURLs
                        appDelegate.pendingOpenURLs.removeAll()
                        state.addURLs(urls)
                        state.mode = .upscale
                    }
                    NSApp.appearance = NSAppearance(named: .darkAqua)
                    NSApp.activate(ignoringOtherApps: true)
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .defaultSize(width: 1120, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("사진 열기…") {
                    if state.mode == .edit {
                        editorState.openFilePicker()
                    } else {
                        state.mode = .upscale
                        state.openFilePicker()
                    }
                }
                .keyboardShortcut("o", modifiers: .command)
            }

            CommandGroup(after: .newItem) {
                Divider()

                Button("홈 화면") {
                    state.mode = .home
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("AI 업스케일링") {
                    state.mode = .upscale
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("사진 편집") {
                    state.mode = .edit
                }
                .keyboardShortcut("3", modifiers: .command)

                Button("픽셀 아트") {
                    editorState.activeTab = .pixelArt
                    editorState.autoEnablePixelArtOnNextLoad = true
                    if editorState.hasImage && !editorState.params.pixelArtEnabled {
                        editorState.params.pixelArtEnabled = true
                        editorState.rerenderPreview(immediate: true)
                    }
                    state.mode = .edit
                }
                .keyboardShortcut("4", modifiers: .command)

                Divider()

                Button("업스케일 시작") {
                    state.upscaleSelected()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(state.mode != .upscale || state.selectedItem == nil || state.isBusy)

                Button("원본 폴더에 바로 저장") {
                    if state.mode == .edit {
                        editorState.saveNextToOriginal { msg, isErr in
                            state.showToast(msg, isError: isErr)
                        }
                    } else {
                        state.saveNextToOriginal()
                    }
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(
                    (state.mode == .upscale && (state.selectedItem?.status != .done || state.isBusy)) ||
                    (state.mode == .edit && (!editorState.hasImage || editorState.isExporting)) ||
                    state.mode == .home
                )

                Button("다른 이름으로 저장…") {
                    if state.mode == .edit {
                        editorState.saveAs { msg, isErr in
                            state.showToast(msg, isError: isErr)
                        }
                    } else {
                        state.saveAs()
                    }
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(
                    (state.mode == .upscale && (state.selectedItem?.status != .done || state.isBusy)) ||
                    (state.mode == .edit && (!editorState.hasImage || editorState.isExporting)) ||
                    state.mode == .home
                )
            }

            CommandGroup(after: .undoRedo) {
                Button("모자이크 브러시 실행 취소") {
                    editorState.undoLastBrushStroke()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(state.mode != .edit || editorState.params.brushStrokes.isEmpty)
            }
        }
    }
}
