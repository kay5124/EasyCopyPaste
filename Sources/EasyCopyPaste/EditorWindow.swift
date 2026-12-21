import AppKit
import Combine
import EasyCopyPasteCore
import SwiftUI

struct EditorNavigation: Equatable {
    var ordinal = 0
    var count = 0
    var previous: CaptureRecord?
    var next: CaptureRecord?
    var isPending = false
    var isRecordMissing = false
}

/// 一個編輯視窗的狀態：目前截圖、標註文件、工具與樣式。畫面只讀這裡、只呼叫這裡的方法。
@MainActor
final class EditorSession: ObservableObject {
    @Published private(set) var record: CaptureRecord
    @Published private(set) var image: LoadedImage
    /// 已套用馬賽克的底圖；其他標註在畫布上即時疊畫。
    @Published private(set) var baseImage: CGImage
    @Published private(set) var document: AnnotationDocument
    @Published private(set) var tool: AnnotationTool = .arrow
    @Published private(set) var style = AnnotationStyle()
    @Published private(set) var cropDraft: CGRect?
    @Published var isEditingText = false
    @Published var zoom: CGFloat = 1
    @Published var navigation = EditorNavigation()

    weak var controller: EditorWindowController?
    weak var canvasHost: EditorScrollView?
    private var toolBeforeCrop: AnnotationTool = .arrow

    init(record: CaptureRecord, image: LoadedImage) {
        self.record = record
        self.image = image
        baseImage = image.image
        document = AnnotationDocument(imageSize: image.pixelSize, scale: image.scale)
    }

    func load(record: CaptureRecord, image: LoadedImage) {
        canvasHost?.canvas.cancelTextEditing()
        self.record = record
        self.image = image
        baseImage = image.image
        document = AnnotationDocument(imageSize: image.pixelSize, scale: image.scale)
        if tool == .crop {
            tool = toolBeforeCrop
        }
        cropDraft = nil
        canvasHost?.fitToWindow()
    }

    /// 畫布目前顯示的原圖範圍：裁切模式顯示整張，其餘顯示裁切後範圍。
    var displayRect: CGRect {
        cropDraft != nil ? document.imageBounds : document.outputRect
    }

    var isCropping: Bool { cropDraft != nil }

    func mutate(_ change: (inout AnnotationDocument) -> Void) {
        let mosaicsBefore = document.annotations.filter(\.isMosaic)
        change(&document)
        if document.annotations.filter(\.isMosaic) != mosaicsBefore {
            baseImage = AnnotationRenderer.applyingMosaics(of: document, to: image.image) ?? image.image
        }
    }

    func select(_ id: UUID?) {
        guard document.selectedID != id else { return }
        document.selectedID = id
    }

    func selectTool(_ next: AnnotationTool) {
        canvasHost?.canvas.commitTextEditing()
        guard next != tool else { return }
        if next == .crop {
            toolBeforeCrop = tool
            cropDraft = document.cropRect ?? document.imageBounds
            select(nil)
        } else if tool == .crop {
            cropDraft = nil
        }
        if next != .select {
            select(nil)
        }
        tool = next
    }

    func updateCropDraft(_ rect: CGRect) {
        guard isCropping else { return }
        cropDraft = rect
    }

    func applyCrop() {
        guard let draft = cropDraft else { return }
        mutate { $0.applyCrop(draft) }
        cropDraft = nil
        tool = toolBeforeCrop == .crop ? .select : toolBeforeCrop
    }

    func cancelCrop() {
        guard isCropping else { return }
        cropDraft = nil
        tool = toolBeforeCrop == .crop ? .select : toolBeforeCrop
    }

    func setColor(_ color: AnnotationColor) {
        style.color = color
        restyleSelection()
    }

    func setSize(_ size: AnnotationStrokeSize) {
        style.size = size
        restyleSelection()
    }

    private func restyleSelection() {
        canvasHost?.canvas.restyleTextEditor(style)
        if let id = document.selectedID {
            mutate { $0.restyle(id: id, style: style) }
        }
    }

    func undo() {
        canvasHost?.canvas.commitTextEditing()
        cancelCrop()
        mutate { $0.undo() }
    }

    func redo() {
        canvasHost?.canvas.commitTextEditing()
        cancelCrop()
        mutate { $0.redo() }
    }

    func clearAnnotations() {
        canvasHost?.canvas.commitTextEditing()
        mutate { $0.clearAnnotations() }
    }

    func deleteSelection() {
        mutate { $0.removeSelected() }
    }

    func exportPNG() -> Data? {
        canvasHost?.canvas.commitTextEditing()
        cancelCrop()
        return AnnotationRenderer.pngData(document, on: image.image)
    }

    func markSaved(reloadingWith data: Data) {
        guard let reloaded = AnnotationRenderer.loadImage(data: data) else {
            document.markSaved()
            return
        }
        load(record: record, image: reloaded)
    }
}

/// 預覽與編輯視窗：一般可調整大小的視窗（不是浮動面板），開在目前焦點螢幕中央。
@MainActor
final class EditorWindowController: NSObject, NSWindowDelegate {
    static let defaultSize = NSSize(width: 960, height: 680)
    static let minSize = NSSize(width: 720, height: 520)

    private unowned let model: AppModel
    private var window: NSWindow?
    private(set) var session: EditorSession?
    private var scope: LibraryTab = .history
    private var keyMonitor: Any?
    private var recordsObserver: AnyCancellable?
    private var closesWithoutPrompt = false

    init(model: AppModel) {
        self.model = model
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func open(record: CaptureRecord, scope: LibraryTab, preferredScreen: NSScreen?) {
        if let session, isVisible {
            if session.record.id == record.id {
                self.scope = scope
                refreshNavigation()
                bringToFront()
                return
            }
            confirmDiscardingChanges { [weak self] in
                self?.scope = scope
                self?.show(record)
            }
            bringToFront()
            return
        }
        self.scope = scope
        guard show(record) else { return }
        if let window {
            place(window, preferredScreen: preferredScreen)
        }
        bringToFront()
    }

    /// 開發自我檢查用：建立視窗與載入截圖但不顯示、不啟用 App，回傳視窗供送合成事件。
    func loadWithoutPresenting(_ record: CaptureRecord, scope: LibraryTab) -> NSWindow? {
        self.scope = scope
        guard show(record) else { return nil }
        return window
    }

    func handleKey(_ event: NSEvent) -> Bool {
        handle(event)
    }

    @discardableResult
    private func show(_ record: CaptureRecord) -> Bool {
        guard let image = AnnotationRenderer.loadImage(url: model.fileURL(for: record)) else {
            model.hud.show("無法開啟這張截圖", style: .warning, detail: "檔案可能已被移動或刪除")
            return false
        }
        if let session {
            session.load(record: record, image: image)
        } else {
            let session = EditorSession(record: record, image: image)
            session.controller = self
            self.session = session
            makeWindow(session: session)
        }
        refreshNavigation()
        return true
    }

    private func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        startKeyMonitor()
    }

    private func makeWindow(session: EditorSession) {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.defaultSize),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered,
                              defer: false)
        window.isReleasedWhenClosed = false
        window.minSize = Self.minSize
        window.title = "預覽與編輯"
        window.tabbingMode = .disallowed
        window.collectionBehavior = [.fullScreenPrimary, .moveToActiveSpace]
        window.contentView = NSHostingView(rootView: EditorView(session: session))
        window.delegate = self
        self.window = window
        recordsObserver = model.$records.combineLatest(model.$pendingIDs)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshNavigation() }
            }
    }

    private func place(_ window: NSWindow, preferredScreen: NSScreen?) {
        let frontWindow = preferredScreen == nil ? model.frontmostWindowFrame() : nil
        guard let target = Self.targetFrame(preferredScreen: preferredScreen, frontWindowFrame: frontWindow) else { return }
        window.setFrame(target.frame, display: false)
        session?.canvasHost?.fitToWindow()
    }

    /// 與縮圖面板同一套選螢幕規則（`PanelScreenSelector`），再置中於該螢幕可視範圍。
    static func targetFrame(preferredScreen: NSScreen?, frontWindowFrame: CGRect?,
                            screens: [NSScreen] = NSScreen.screens) -> (screen: NSScreen, frame: CGRect)? {
        let metrics = screens.map { PanelScreen(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        guard let index = PanelScreenSelector.targetIndex(
            screens: metrics,
            preferredIndex: preferredScreen.flatMap { screens.firstIndex(of: $0) },
            frontWindowFrame: frontWindowFrame,
            mainIndex: NSScreen.main.flatMap { screens.firstIndex(of: $0) },
            mouse: NSEvent.mouseLocation
        ) else { return nil }
        return (screens[index], PanelPlacement.centeredFrame(defaultSize: defaultSize, minSize: minSize, target: metrics[index]))
    }

    // MARK: - 前後切換

    private func scopedRecords() -> [CaptureRecord] {
        guard let session else { return [] }
        let inScope = model.editorRecords(in: scope)
        if inScope.contains(where: { $0.id == session.record.id }) { return inScope }
        return model.editorRecords(in: .history)
    }

    private func refreshNavigation() {
        guard let session else { return }
        let list = scopedRecords()
        var navigation = EditorNavigation()
        navigation.isPending = model.pendingIDs.contains(session.record.id)
        if let index = list.firstIndex(where: { $0.id == session.record.id }) {
            navigation.ordinal = index + 1
            navigation.count = list.count
            navigation.previous = index > 0 ? list[index - 1] : nil
            navigation.next = index + 1 < list.count ? list[index + 1] : nil
        } else {
            navigation.isRecordMissing = true
            navigation.count = list.count
            navigation.next = list.last
        }
        if session.navigation != navigation {
            session.navigation = navigation
        }
        window?.title = navigation.ordinal > 0 ? "預覽與編輯 · #\(navigation.ordinal)" : "預覽與編輯"
    }

    func showPrevious() { navigate(to: session?.navigation.previous) }
    func showNext() { navigate(to: session?.navigation.next) }

    private func navigate(to record: CaptureRecord?) {
        guard let record else { return }
        confirmDiscardingChanges { [weak self] in self?.show(record) }
    }

    // MARK: - 儲存與複製

    @discardableResult
    func saveAndCopy() -> Bool {
        guard let session else { return false }
        guard !session.navigation.isRecordMissing else {
            model.hud.show("原截圖已被刪除", style: .warning, detail: "請改用「另存為新張」")
            return false
        }
        guard let data = session.exportPNG() else {
            model.hud.show("輸出圖片失敗", style: .warning)
            return false
        }
        guard model.saveEditedCapture(session.record, pngData: data) else { return false }
        session.markSaved(reloadingWith: data)
        return true
    }

    func saveAsNew() {
        guard let session, let data = session.exportPNG() else {
            model.hud.show("輸出圖片失敗", style: .warning)
            return
        }
        guard let record = model.addEditedCapture(pngData: data, source: session.record.source) else { return }
        if scope == .batch, !model.pendingIDs.contains(record.id) {
            scope = .history
        }
        show(record)
    }

    func copyResult() {
        guard let session, let data = session.exportPNG() else {
            model.hud.show("輸出圖片失敗", style: .warning)
            return
        }
        model.copyEditedImage(pngData: data)
    }

    // MARK: - 關閉與未存檔保護

    func requestClose() {
        window?.performClose(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if closesWithoutPrompt { return true }
        session?.canvasHost?.canvas.commitTextEditing()
        guard session?.document.isDirty == true else { return true }
        confirmDiscardingChanges { [weak self] in
            self?.closesWithoutPrompt = true
            self?.window?.close()
            self?.closesWithoutPrompt = false
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        stopKeyMonitor()
        session?.canvasHost?.canvas.cancelTextEditing()
    }

    /// 有未存檔變更時先問：儲存並複製／捨棄／取消；沒有變更直接繼續。
    private func confirmDiscardingChanges(_ proceed: @escaping () -> Void) {
        guard let session, let window else {
            proceed()
            return
        }
        session.canvasHost?.canvas.commitTextEditing()
        session.cancelCrop()
        guard session.document.isDirty else {
            proceed()
            return
        }
        guard window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = "這張截圖有尚未儲存的編輯"
        alert.informativeText = session.navigation.isRecordMissing
            ? "原截圖已被刪除，只能另存為新張或捨棄。"
            : "要先儲存並複製嗎？捨棄後無法復原。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: session.navigation.isRecordMissing ? "另存為新張" : "儲存並複製")
        alert.addButton(withTitle: "捨棄變更")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch response {
                case .alertFirstButtonReturn:
                    if session.navigation.isRecordMissing {
                        guard let data = session.exportPNG(),
                              self.model.addEditedCapture(pngData: data, source: session.record.source) != nil else { return }
                        proceed()
                    } else if self.saveAndCopy() {
                        proceed()
                    }
                case .alertSecondButtonReturn:
                    proceed()
                default:
                    break
                }
            }
        }
    }

    // MARK: - 鍵盤

    private func startKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            let box = MainThreadEvent(event: event)
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, let window = self.window, box.event.window === window, window.attachedSheet == nil else { return false }
                return self.handle(box.event)
            }
            return handled ? nil : event
        }
    }

    private func stopKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
        session?.canvasHost?.canvas.isSpaceHeld = false
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard let session else { return false }
        let canvas = session.canvasHost?.canvas
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let keyCode = event.keyCode

        if event.type == .keyUp {
            if keyCode == KeyCode.space, canvas?.isSpaceHeld == true {
                canvas?.isSpaceHeld = false
                return true
            }
            return false
        }

        if session.isEditingText {
            if canvas?.textEditorHasMarkedText == true { return false }
            if keyCode == KeyCode.escape || (flags == .command && KeyCode.isReturn(keyCode)) {
                canvas?.commitTextEditing()
                return true
            }
            if flags == .command, key == "s" {
                canvas?.commitTextEditing()
                saveAndCopy()
                return true
            }
            return false
        }

        if flags.isEmpty || flags == .shift {
            switch keyCode {
            case KeyCode.escape:
                if session.isCropping {
                    session.cancelCrop()
                } else if session.document.selectedID != nil {
                    session.select(nil)
                } else {
                    requestClose()
                }
                return true
            case KeyCode.delete, KeyCode.forwardDelete:
                guard session.document.selectedID != nil else { return false }
                session.deleteSelection()
                return true
            case KeyCode.leftArrow:
                showPrevious()
                return true
            case KeyCode.rightArrow:
                showNext()
                return true
            case KeyCode.space:
                canvas?.isSpaceHeld = true
                return true
            case _ where KeyCode.isReturn(keyCode):
                guard session.isCropping else { return false }
                session.applyCrop()
                return true
            default:
                break
            }
        }

        if flags == .command {
            switch key {
            case "z": session.undo(); return true
            case "s": saveAndCopy(); return true
            case "c": copyResult(); return true
            case "w": requestClose(); return true
            case "=", "+": session.canvasHost?.zoomIn(); return true
            case "-": session.canvasHost?.zoomOut(); return true
            case "0": session.canvasHost?.fitToWindow(); return true
            default: return false
            }
        }
        if flags == [.command, .shift], key == "z" {
            session.redo()
            return true
        }
        if flags == [.command, .shift], key == "=" || key == "+" {
            session.canvasHost?.zoomIn()
            return true
        }
        if flags.isEmpty, !event.isARepeat, let tool = AnnotationTool.tool(forShortcut: key) {
            session.selectTool(tool)
            return true
        }
        return false
    }
}

/// 本地事件監聽一定在主執行緒回呼，`NSEvent` 不會真的跨執行緒。
private struct MainThreadEvent: @unchecked Sendable {
    let event: NSEvent
}

enum KeyCode {
    static let space: UInt16 = 0x31
    static let escape: UInt16 = 0x35
    static let delete: UInt16 = 0x33
    static let forwardDelete: UInt16 = 0x75
    static let leftArrow: UInt16 = 0x7B
    static let rightArrow: UInt16 = 0x7C

    static func isReturn(_ code: UInt16) -> Bool {
        code == 0x24 || code == 0x4C
    }
}
