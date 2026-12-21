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

    let store: CaptureStore
    let thumbnails = ThumbnailCache()
    let hud = HUDController()
    let updates: UpdateCenter
    var onStateChange: (() -> Void)?

    private let clipboard: ClipboardActions
    private let hotKeySettings: HotKeySettingsStore
    private let appSettings: AppSettingsStore
    private let hotKeyCenter = HotKeyCenter()
    private let locator: WindowLocator
    private var recordingMonitor: Any?
    private lazy var panelController = LibraryPanelController(model: self) { [weak self] in self?.frontmostWindowFrame() }
    private lazy var settingsController = SettingsWindowController(model: self)

    init(defaults: UserDefaults = .standard, storeRoot: URL = CaptureStore.defaultRootDirectory) {
        hotKeySettings = HotKeySettingsStore(storage: defaults)
        appSettings = AppSettingsStore(storage: defaults)
        hotKeys = hotKeySettings.load()
        retentionLimit = appSettings.retentionLimit
        store = CaptureStore(rootDirectory: storeRoot, retentionLimit: appSettings.retentionLimit)
        clipboard = ClipboardActions(store: store, pasteboard: PasteboardService(writer: SystemPasteboardWriter()))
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

    private func frontmostWindowFrame() -> CGRect? {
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
