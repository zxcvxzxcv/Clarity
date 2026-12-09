import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

final class StateBox<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

/// Macro-free SwiftUI local state property wrapper compatible with Apple Command Line Tools.
@propertyWrapper
struct ViewState<Value>: DynamicProperty {
    @StateObject private var box: StateBox<Value>

    init(wrappedValue: Value) {
        _box = StateObject(wrappedValue: StateBox(wrappedValue))
    }

    var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }

    var projectedValue: Binding<Value> {
        Binding(
            get: { box.value },
            set: { box.value = $0 }
        )
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var mode: AppWorkspaceMode = .home
    @Published var items: [PhotoItem] = []
    @Published var selectedItemID: UUID?
    @Published var selectedPreset: UpscalePreset = .photo2x
    @Published var selectedFormat: OutputFormat = .png
    @Published var isBusy: Bool = false
    @Published var isEngineAvailable: Bool = true
    @Published var toastMessage: String?
    @Published var toastIsError: Bool = false

    let engine = UpscaleEngine()
    private var activeTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    init() {
        isEngineAvailable = (engine.locateEngine() != nil)
    }

    var selectedItem: PhotoItem? {
        guard let id = selectedItemID else { return items.first }
        return items.first(where: { $0.id == id }) ?? items.first
    }

    var selectedIndex: Int? {
        guard let item = selectedItem else { return nil }
        return items.firstIndex(where: { $0.id == item.id })
    }

    var pendingCount: Int {
        items.filter { item in
            if case .done = item.status { return false }
            return true
        }.count
    }

    var completedCount: Int {
        items.filter { $0.status == .done }.count
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastTask?.cancel()
        toastMessage = message
        toastIsError = isError
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self?.toastMessage = nil
            }
        }
    }

    func openFilePicker() {
        let panel = NSOpenPanel()
        panel.title = "업스케일할 사진 선택"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [
            .jpeg, .png, .webP, .heic, .heif, .bmp, .tiff, .image
        ]

        if panel.runModal() == .OK {
            addURLs(panel.urls)
        }
    }

    func addURLs(_ urls: [URL]) {
        var collected: [URL] = []
        let fm = FileManager.default

        for url in urls {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) {
                    for case let fileURL as URL in enumerator {
                        if SupportedImageFormats.isSupported(fileURL) {
                            collected.append(fileURL)
                        }
                    }
                }
            } else if SupportedImageFormats.isSupported(url) {
                collected.append(url)
            }
        }

        collected.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        guard !collected.isEmpty else {
            showToast("지원하는 이미지 파일(JPG, PNG, WebP, HEIC 등)을 선택해 주세요.", isError: true)
            return
        }

        var newlyAddedID: UUID?
        var addedCount = 0

        for url in collected {
            if let existing = items.first(where: { $0.sourceURL == url }) {
                newlyAddedID = existing.id
                continue
            }

            guard let loaded = UpscaleEngine.loadOrientedImage(from: url) else { continue }
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let fileSize = (attrs?[.size] as? Int64) ?? 0

            let item = PhotoItem(
                sourceURL: url,
                fileName: url.lastPathComponent,
                originalImage: loaded.image,
                originalPixelSize: loaded.pixelSize,
                originalFileSize: fileSize
            )
            items.append(item)
            if newlyAddedID == nil {
                newlyAddedID = item.id
            }
            addedCount += 1
        }

        if let newlyAddedID {
            selectedItemID = newlyAddedID
        }

        if addedCount > 1 {
            showToast("사진 \(addedCount)장을 불러왔습니다.")
        }
    }

    func removeItem(_ id: UUID) {
        guard !isBusy else { return }
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: idx)
        if selectedItemID == id {
            if items.indices.contains(idx) {
                selectedItemID = items[idx].id
            } else {
                selectedItemID = items.last?.id
            }
        }
    }

    func clearAll() {
        guard !isBusy else { return }
        items.removeAll()
        selectedItemID = nil
    }

    func upscaleSelected() {
        guard let item = selectedItem, !isBusy else { return }
        runUpscale(for: [item.id])
    }

    func upscaleAll() {
        guard !items.isEmpty, !isBusy else { return }
        let ids = items.map(\.id)
        runUpscale(for: ids)
    }

    func cancelUpscale() {
        engine.cancel()
        activeTask?.cancel()
    }

    private func runUpscale(for itemIDs: [UUID]) {
        guard !itemIDs.isEmpty else { return }
        let preset = selectedPreset
        let format = selectedFormat

        isBusy = true
        activeTask = Task { [weak self] in
            guard let self else { return }
            var successCount = 0

            for id in itemIDs {
                if Task.isCancelled { break }
                guard let idx = self.items.firstIndex(where: { $0.id == id }) else { continue }

                self.selectedItemID = id
                self.items[idx].status = .processing(progress: 0.02, stage: "준비 중…")
                self.items[idx].savedURL = nil

                let sourceURL = self.items[idx].sourceURL
                let origSize = self.items[idx].originalPixelSize

                do {
                    let result = try await self.engine.upscale(
                        sourceURL: sourceURL,
                        originalSize: origSize,
                        preset: preset,
                        format: format,
                        onProgress: { [weak self] progress, stage in
                            Task { @MainActor in
                                guard let self,
                                      let currentIdx = self.items.firstIndex(where: { $0.id == id }) else { return }
                                self.items[currentIdx].status = .processing(progress: progress, stage: stage)
                            }
                        }
                    )

                    if let currentIdx = self.items.firstIndex(where: { $0.id == id }) {
                        self.items[currentIdx].upscaledURL = result.outputURL
                        self.items[currentIdx].upscaledImage = result.image
                        self.items[currentIdx].upscaledPixelSize = result.pixelSize
                        self.items[currentIdx].upscaledFileSize = result.fileSize
                        self.items[currentIdx].appliedPreset = preset
                        self.items[currentIdx].appliedFormat = format
                        self.items[currentIdx].status = .done
                        successCount += 1
                    }
                } catch UpscaleEngineError.cancelled {
                    if let currentIdx = self.items.firstIndex(where: { $0.id == id }) {
                        self.items[currentIdx].status = self.items[currentIdx].upscaledImage != nil ? .done : .idle
                    }
                    self.showToast("업스케일 작업을 중단했습니다.")
                    break
                } catch {
                    if let currentIdx = self.items.firstIndex(where: { $0.id == id }) {
                        self.items[currentIdx].status = .failed(error.localizedDescription)
                    }
                    self.showToast(error.localizedDescription, isError: true)
                }
            }

            self.isBusy = false
            self.activeTask = nil

            if successCount > 0 && !Task.isCancelled {
                if itemIDs.count == 1 {
                    self.showToast("업스케일 완료! 슬라이더로 전·후 화질을 비교해 보세요.")
                } else {
                    self.showToast("\(successCount)장 업스케일이 완료되었습니다.")
                }
            }
        }
    }

    func saveNextToOriginal(itemID: UUID? = nil) {
        let targetID = itemID ?? selectedItem?.id
        guard let targetID,
              let idx = items.firstIndex(where: { $0.id == targetID }),
              let tempURL = items[idx].upscaledURL else { return }

        let item = items[idx]
        let tag = item.appliedPreset?.fileTag ?? selectedPreset.fileTag
        let ext = item.appliedFormat?.fileExtension ?? tempURL.pathExtension
        let folder = item.sourceURL.deletingLastPathComponent()
        let stem = item.sourceURL.deletingPathExtension().lastPathComponent

        let destURL = uniqueDestinationURL(in: folder, stem: "\(stem)_\(tag)", ext: ext)

        do {
            try FileManager.default.copyItem(at: tempURL, to: destURL)
            items[idx].savedURL = destURL
            showToast("저장 완료: \(destURL.lastPathComponent)")
        } catch {
            showToast("저장 실패: \(error.localizedDescription)", isError: true)
        }
    }

    func saveAs(itemID: UUID? = nil) {
        let targetID = itemID ?? selectedItem?.id
        guard let targetID,
              let idx = items.firstIndex(where: { $0.id == targetID }),
              let tempURL = items[idx].upscaledURL else { return }

        let item = items[idx]
        let tag = item.appliedPreset?.fileTag ?? selectedPreset.fileTag
        let ext = item.appliedFormat?.fileExtension ?? tempURL.pathExtension
        let stem = item.sourceURL.deletingPathExtension().lastPathComponent

        let panel = NSSavePanel()
        panel.title = "업스케일된 사진 저장"
        panel.directoryURL = item.sourceURL.deletingLastPathComponent()
        panel.nameFieldStringValue = "\(stem)_\(tag).\(ext)"
        panel.allowedContentTypes = (ext == "jpg") ? [.jpeg] : [.png]
        panel.canCreateDirectories = true

        if panel.runModal() == .OK, let destURL = panel.url {
            do {
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.copyItem(at: tempURL, to: destURL)
                items[idx].savedURL = destURL
                showToast("저장 완료: \(destURL.lastPathComponent)")
            } catch {
                showToast("저장 실패: \(error.localizedDescription)", isError: true)
            }
        }
    }

    func saveAllCompletedNextToOriginals() {
        var savedCount = 0
        for idx in items.indices {
            guard let tempURL = items[idx].upscaledURL, items[idx].status == .done else { continue }
            let item = items[idx]
            let tag = item.appliedPreset?.fileTag ?? selectedPreset.fileTag
            let ext = item.appliedFormat?.fileExtension ?? tempURL.pathExtension
            let folder = item.sourceURL.deletingLastPathComponent()
            let stem = item.sourceURL.deletingPathExtension().lastPathComponent
            let destURL = uniqueDestinationURL(in: folder, stem: "\(stem)_\(tag)", ext: ext)

            if (try? FileManager.default.copyItem(at: tempURL, to: destURL)) != nil {
                items[idx].savedURL = destURL
                savedCount += 1
            }
        }
        if savedCount > 0 {
            showToast("\(savedCount)장을 원본 폴더에 저장했습니다.")
        }
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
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
