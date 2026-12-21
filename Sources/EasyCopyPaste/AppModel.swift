import AppKit
import EasyCopyPasteCore
import SwiftUI

enum LibraryTab: String, CaseIterable, Identifiable {
    case batch
    case history

    var id: String { rawValue }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var records: [CaptureRecord] = []
    @Published private(set) var pendingIDs: Set<UUID> = []
    @Published var selection: Set<UUID> = []
    @Published var tab: LibraryTab = .batch
    @Published private(set) var permissionGranted = false
    @Published private(set) var hotKeys: HotKeyConfiguration
    @Published private(set) var hotKeyFailures: [HotKeyAction: String] = [:]
    @Published var hotKeyMessage: String?
    @Published private(set) var recordingAction: HotKeyAction?
    @Published private(set) var retentionLimit: Int
    @Published private(set) var isCapturing = false
    @Published private(set) var storeError: String?
    /// 編輯後覆寫同一個檔案時遞增，縮圖格以 `(id, revision)` 重新載入，不必換紀錄 id。
    @Published private(set) var thumbnailRevisions: [UUID: Int] = [:]

    let store: CaptureStore
    let thumbnails = ThumbnailCache()
    let hud = HUDController()
    let updates: UpdateCenter
    var onStateChange: (() -> Void)?

    private let clipboard: ClipboardActions
    private let pasteboard: NSPasteboard
    private let hotKeySettings: HotKeySettingsStore
    private let appSettings: AppSettingsStore
    private let hotKeyCenter = HotKeyCenter()
    private let locator: WindowLocator
    private var recordingMonitor: Any?
    private lazy var panelController = LibraryPanelController(model: self) { [weak self] in self?.frontmostWindowFrame() }
    private lazy var settingsController = SettingsWindowController(model: self)
    private lazy var editorController = EditorWindowController(model: self)

    init(defaults: UserDefaults = .standard, storeRoot: URL = CaptureStore.defaultRootDirectory, pasteboard: NSPasteboard = .general) {
        hotKeySettings = HotKeySettingsStore(storage: defaults)
        appSettings = AppSettingsStore(storage: defaults)
        hotKeys = hotKeySettings.load()
        retentionLimit = appSettings.retentionLimit
        store = CaptureStore(rootDirectory: storeRoot, retentionLimit: appSettings.retentionLimit)
        self.pasteboard = pasteboard
        clipboard = ClipboardActions(store: store, pasteboard: PasteboardService(writer: SystemPasteboardWriter(pasteboard: pasteboard)))
        locator = WindowLocator(provider: CGWindowListProvider(), ownPID: ProcessInfo.processInfo.processIdentifier)
        updates = UpdateCenter(defaults: defaults, hud: hud)
    }

    func start(registerHotKeys: Bool = true) {
        store.onChange = { [weak self] in self?.syncFromStore() }
        do {
            let report = try store.load()
            if report.indexWasCorrupt {
                storeError = "index.json 格式損壞，已從空白清單開始（原檔未覆寫，新增截圖時才會重寫）"
            }
        } catch {
            storeError = "無法讀取截圖資料夾：\(error.localizedDescription)"
        }
        syncFromStore()
        refreshPermission()
        guard registerHotKeys else { return }
        hotKeyCenter.onAction = { [weak self] action in self?.perform(action) }
        applyHotKeys()
    }

    // MARK: - 狀態

    var pendingRecords: [CaptureRecord] {
        records.filter { pendingIDs.contains($0.id) }
    }

    var visibleRecords: [CaptureRecord] {
        tab == .batch ? pendingRecords : records
    }

    func visibleCount(for tab: LibraryTab) -> Int {
        tab == .batch ? pendingIDs.count : records.count
    }

    func deleteAll(in tab: LibraryTab) {
        switch tab {
        case .batch: delete(ids: pendingIDs)
        case .history: clearHistory()
        }
    }

    func fileURL(for record: CaptureRecord) -> URL {
        store.fileURL(for: record)
    }

    func refreshPermission() {
        permissionGranted = ScreenRecordingPermission.isGranted
    }

    private func syncFromStore() {
        records = store.newestFirst
        pendingIDs = Set(store.pendingBatch.map(\.id))
        let known = Set(records.map(\.id))
        selection = selection.intersection(known)
        onStateChange?()
    }

    // MARK: - 動作分派

    func perform(_ action: HotKeyAction) {
        switch action {
        case .captureFullScreen: capture(.fullScreen)
        case .captureWindow: capture(.window)
        case .captureRegion: capture(.region)
        case .copyLatest: report(clipboard.copyLatest())
        case .copyPendingBatch: report(clipboard.copyPendingBatchAndArchive())
        case .togglePanel: panelController.toggle()
        }
    }

    func togglePanel(preferredScreen: NSScreen? = nil) { panelController.toggle(preferredScreen: preferredScreen) }
    func showPanel() { panelController.show() }
    func hidePanel() { panelController.hide() }
    var isPanelVisible: Bool { panelController.isVisible }

    func frontmostWindowFrame() -> CGRect? {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              case .found(let window) = locator.locate(frontmostAppPID: front.processIdentifier),
              let primaryScreen = NSScreen.screens.first
        else { return nil }
        return PanelScreenSelector.cocoaRect(fromCoreGraphics: window.bounds, primaryScreenHeight: primaryScreen.frame.height)
    }

    func showSettings() {
        refreshPermission()
        settingsController.show()
    }

    func copy(_ record: CaptureRecord) {
        report(clipboard.copySelection([record.id]))
    }

    func copySelection() {
        report(clipboard.copySelection(selection))
    }

    func copyPendingBatch() {
        report(clipboard.copyPendingBatchAndArchive())
    }

    func delete(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        do {
            let removed = try store.delete(ids: ids)
            thumbnails.evict(keys: removed.map(\.id.uuidString))
            selection.subtract(ids)
            hud.show("已刪除 \(removed.count) 張", style: .info)
        } catch {
            hud.show("刪除失敗", style: .warning, detail: error.localizedDescription)
        }
    }

    func clearHistory() {
        do {
            let removed = try store.clearAll()
            thumbnails.evict(keys: removed.map(\.id.uuidString))
            selection.removeAll()
            hud.show("已清空歷史（\(removed.count) 張）", style: .info)
        } catch {
            hud.show("清空失敗", style: .warning, detail: error.localizedDescription)
        }
    }

    func toggleSelection(_ id: UUID) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    func selectAllVisible() {
        selection = Set(visibleRecords.map(\.id))
    }

    /// 拖曳時要帶的紀錄：拖的是已勾選的其中一張就帶全部勾選（舊→新），否則只帶這一張。
    func dragRecords(startingFrom record: CaptureRecord) -> [CaptureRecord] {
        guard selection.contains(record.id), selection.count > 1 else { return [record] }
        return store.records(withIDs: selection)
    }

    func revealInFinder(_ record: CaptureRecord) {
        NSWorkspace.shared.activateFileViewerSelecting([fileURL(for: record)])
    }

    // MARK: - 預覽與編輯

    func thumbnailRevision(for id: UUID) -> Int {
        thumbnailRevisions[id] ?? 0
    }

    /// 編輯視窗的前後切換清單（舊→新，與縮圖 `#N` 一致）。
    func editorRecords(in tab: LibraryTab) -> [CaptureRecord] {
        tab == .batch ? store.pendingBatch : store.records
    }

    /// 開啟編輯視窗前先收起浮動面板，避免 `.floating` 面板蓋住畫布；面板所在螢幕就是編輯視窗要開的螢幕。
    func openEditor(for record: CaptureRecord, preferredScreen: NSScreen? = nil) {
        let scope: LibraryTab = tab == .batch && pendingIDs.contains(record.id) ? .batch : .history
        let screen = preferredScreen ?? panelController.visibleScreen
        panelController.hide()
        editorController.open(record: record, scope: scope, preferredScreen: screen)
    }

    /// 空白鍵：單選開那張，多選開選取中最新的一張。
    func openEditorForSelection() {
        guard let newest = store.records(withIDs: selection).last else { return }
        openEditor(for: newest)
    }

    func openEditorForLatest(preferredScreen: NSScreen? = nil) {
        _ = try? store.pruneMissingFiles()
        guard let latest = store.latest else {
            hud.show(ClipboardActionOutcome.emptyHistory.message, style: .info)
            return
        }
        panelController.hide()
        editorController.open(record: latest, scope: .history, preferredScreen: preferredScreen)
    }

    /// 覆寫原截圖：同一筆紀錄、`#N` 不變；清掉舊縮圖並遞增 revision，再把結果寫進剪貼簿。
    func saveEditedCapture(_ record: CaptureRecord, pngData: Data) -> Bool {
        do {
            try store.replaceImageData(pngData, for: record.id)
        } catch CaptureStoreError.recordNotFound {
            hud.show("原截圖已被刪除", style: .warning, detail: "請改用「另存為新張」")
            return false
        } catch {
            hud.show("儲存失敗", style: .warning, detail: error.localizedDescription)
            return false
        }
        thumbnails.evict(keys: [record.id.uuidString])
        thumbnailRevisions[record.id, default: 0] += 1
        let outcome = clipboard.copySelection([record.id])
        let thumbnail = thumbnails.thumbnail(for: fileURL(for: record), key: record.id.uuidString)
        if outcome.isSuccess {
            hud.show("已儲存並複製，按 ⌘V 貼上", style: .success, thumbnail: thumbnail)
        } else {
            hud.show("已儲存，但複製失敗", style: .warning, detail: outcome.message, thumbnail: thumbnail)
        }
        return true
    }

    /// 另存為新張：原圖不動，新圖進入本次批次並複製。
    func addEditedCapture(pngData: Data, source: CaptureSource) -> CaptureRecord? {
        do {
            let result = try store.add(imageData: pngData, source: source)
            thumbnails.evict(keys: result.evicted.map(\.id.uuidString))
            let outcome = clipboard.copyLatest()
            let thumbnail = thumbnails.thumbnail(for: fileURL(for: result.record), key: result.record.id.uuidString)
            hud.show(outcome.isSuccess ? "已另存為新張並複製，按 ⌘V 貼上" : "已另存為新張，但複製失敗",
                     style: outcome.isSuccess ? .success : .warning,
                     detail: "本次批次 \(store.pendingCount) 張",
                     thumbnail: thumbnail)
            return result.record
        } catch {
            hud.show("另存失敗", style: .warning, detail: error.localizedDescription)
            return nil
        }
    }

    /// 只寫剪貼簿，不改動任何截圖檔。
    func copyEditedImage(pngData: Data) {
        if ImagePasteboard.write(pngData: pngData, pasteboard: pasteboard) {
            hud.show("已複製編輯結果，按 ⌘V 貼上", style: .success)
        } else {
            hud.show(ClipboardActionOutcome.pasteboardFailed.message, style: .warning)
        }
    }

    func openCapturesFolder() {
        try? FileManager.default.createDirectory(at: store.capturesDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(store.capturesDirectory)
    }

    private func report(_ outcome: ClipboardActionOutcome) {
        let style: HUDStyle = outcome.isSuccess ? .success : .info
        var thumbnail: NSImage?
        if outcome == .copiedLatest, let latest = store.latest {
            thumbnail = thumbnails.thumbnail(for: fileURL(for: latest), key: latest.id.uuidString)
        }
        hud.show(outcome.message, style: style, thumbnail: thumbnail)
    }

    // MARK: - 截圖

    enum CaptureKind {
        case fullScreen, window, region
    }

    func capture(_ kind: CaptureKind, delay: TimeInterval = 0) {
        guard !isCapturing else {
            AppLog.capture.notice("略過 \(String(describing: kind), privacy: .public)：上一張截圖還在進行")
            hud.show("上一張截圖還沒完成", style: .info, detail: "框選中可按 Esc 取消")
            return
        }
        AppLog.capture.notice("開始截圖 \(String(describing: kind), privacy: .public)")
        isCapturing = true
        Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            await self?.performCapture(kind)
            self?.isCapturing = false
        }
    }

    private func performCapture(_ kind: CaptureKind) async {
        refreshPermission()
        guard permissionGranted else {
            AppLog.capture.notice("未取得螢幕錄製權限，取消截圖")
            ScreenRecordingPermission.request()
            hud.show("需要「螢幕錄製」權限才能截圖", style: .warning, detail: "已開啟縮圖面板，按「開啟系統設定」授權")
            showPanel()
            return
        }

        let mode: CaptureMode
        switch kind {
        case .fullScreen:
            mode = .fullScreen(displayBounds: DisplayLocator.bounds(containing: CursorLocation.current, displays: ActiveDisplays.bounds()))
        case .region:
            mode = .region
        case .window:
            let front = NSWorkspace.shared.frontmostApplication
            switch locator.locate(frontmostAppPID: front?.processIdentifier, frontmostAppName: front?.localizedName) {
            case .found(let window):
                mode = .window(id: window.windowID)
            case .noEligibleWindow(let appName):
                let message = appName.map { "「\($0)」沒有可擷取的視窗" } ?? "找不到可擷取的前景視窗"
                hud.show(message, style: .warning, detail: "先點一下要截的視窗，再按快捷鍵")
                return
            }
        }

        hud.hideImmediately()
        let panelWasVisible = panelController.isVisible
        let shouldHidePanel = panelWasVisible && mode.source != .window
        if shouldHidePanel {
            panelController.hideKeepingSelection()
            try? await Task.sleep(nanoseconds: 120_000_000)
        }

        do {
            try FileManager.default.createDirectory(at: store.capturesDirectory, withIntermediateDirectories: true)
        } catch {
            hud.show("無法建立截圖資料夾", style: .warning, detail: error.localizedDescription)
            return
        }
        let pending = store.makePendingCapture(source: mode.source)
        let arguments = ScreenCaptureCommand.arguments(for: mode, output: pending.fileURL)
        let status = await ScreenCaptureRunner.run(arguments: arguments)
        AppLog.capture.notice("screencapture \(arguments.dropLast().joined(separator: " "), privacy: .public) → \(status)")

        if shouldHidePanel {
            panelController.show(repositions: false)
        }

        do {
            let result = try store.commit(pending)
            _ = clipboard.copyLatest()
            let thumbnail = thumbnails.thumbnail(for: pending.fileURL, key: result.record.id.uuidString)
            hud.show("已截圖並複製，按 ⌘V 貼上",
                     style: .success,
                     detail: "\(result.record.source.displayName) · 本次批次 \(store.pendingCount) 張",
                     thumbnail: thumbnail)
        } catch CaptureStoreError.emptyCapture {
            if mode != .region {
                hud.show("截圖失敗", style: .warning, detail: "screencapture 結束碼 \(status)")
            }
        } catch {
            hud.show("截圖已拍但無法存檔", style: .warning, detail: error.localizedDescription)
        }
    }

    // MARK: - 設定

    func setRetentionLimit(_ limit: Int) {
        let clamped = RetentionPolicy.clamp(limit)
        appSettings.retentionLimit = clamped
        retentionLimit = clamped
        do {
            let evicted = try store.setRetentionLimit(clamped)
            thumbnails.evict(keys: evicted.map(\.id.uuidString))
        } catch {
            hud.show("保留上限已更新，但寫入索引失敗", style: .warning, detail: error.localizedDescription)
        }
    }

    func beginRecording(_ action: HotKeyAction) {
        endRecording()
        recordingAction = action
        hotKeyMessage = nil
        hotKeyCenter.unregisterAll()
        recordingMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let keyCode = UInt32(event.keyCode)
            let modifiers = KeyModifiers(eventFlags: event.modifierFlags)
            let handled = MainActor.assumeIsolated { self.handleRecording(keyCode: keyCode, modifiers: modifiers) }
            return handled ? nil : event
        }
    }

    func cancelRecording() {
        endRecording()
        applyHotKeys()
    }

    func clearBinding(_ action: HotKeyAction) {
        updateHotKeys { try $0.setCombo(nil, for: action) }
    }

    func resetBinding(_ action: HotKeyAction) {
        updateHotKeys { try $0.resetToDefault(action) }
    }

    func resetAllHotKeys() {
        hotKeys = hotKeySettings.resetToDefaults()
        hotKeyMessage = "已恢復全部預設快捷鍵"
        applyHotKeys()
    }

    private func handleRecording(keyCode: UInt32, modifiers: KeyModifiers) -> Bool {
        guard let action = recordingAction else { return false }
        if keyCode == 0x35 && modifiers.isEmpty {
            cancelRecording()
            return true
        }
        if (keyCode == 0x33 || keyCode == 0x75) && modifiers.isEmpty {
            endRecording()
            clearBinding(action)
            return true
        }
        let combo = KeyCombo(keyCode: keyCode, modifiers: modifiers)
        endRecording()
        updateHotKeys { try $0.setCombo(combo, for: action) }
        return true
    }

    private func endRecording() {
        if let monitor = recordingMonitor {
            NSEvent.removeMonitor(monitor)
        }
        recordingMonitor = nil
        recordingAction = nil
    }

    private func updateHotKeys(_ change: (inout HotKeyConfiguration) throws -> Void) {
        var next = hotKeys
        do {
            try change(&next)
            try hotKeySettings.save(next)
            hotKeys = next
            hotKeyMessage = nil
        } catch HotKeyBindingError.conflict(let other) {
            hotKeyMessage = "和「\(other.title)」的快捷鍵重複，未變更"
        } catch HotKeyBindingError.missingModifier {
            hotKeyMessage = "快捷鍵至少要包含 ⌘、⌥ 或 ⌃"
        } catch {
            hotKeyMessage = "儲存快捷鍵失敗：\(error.localizedDescription)"
        }
        applyHotKeys()
    }

    private func applyHotKeys() {
        hotKeyFailures = hotKeyCenter.apply(hotKeys)
        onStateChange?()
    }
}
