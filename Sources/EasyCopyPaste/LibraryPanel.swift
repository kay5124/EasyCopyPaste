import AppKit
import EasyCopyPasteCore
import SwiftUI

/// 不啟用 App 的浮動面板：顯示時不搶前景 App 的焦點，點進來才成為 key（讓 Esc 等按鍵可用）。
final class FloatingPanel: NSPanel {
    var onCancel: (() -> Void)?
    var onKeyCommand: ((NSEvent) -> Bool)?

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.nonactivatingPanel, .titled, .closable, .resizable, .fullSizeContentView],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        isReleasedWhenClosed = false
        level = .floating
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        animationBehavior = .utilityWindow
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        minSize = NSSize(width: 340, height: 360)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        if onKeyCommand?(event) == true { return }
        super.keyDown(with: event)
    }
}

@MainActor
final class LibraryPanelController: NSObject, NSWindowDelegate {
    private unowned let model: AppModel
    private let frontWindowFrame: () -> CGRect?
    private var panel: FloatingPanel?
    private var hasKnownFrame = false
    private var outsideClickMonitor: Any?
    private static let frameAutosaveName = "EasyCopyPasteLibraryPanel"
    static let defaultSize = NSSize(width: 400, height: 560)

    /// `frontWindowFrame` 回傳前景 App（非本 App）最上層視窗的 Cocoa 座標 frame，找不到時回 `nil`。
    init(model: AppModel, frontWindowFrame: @escaping () -> CGRect?) {
        self.model = model
        self.frontWindowFrame = frontWindowFrame
    }

    var isVisible: Bool { panel?.isVisible ?? false }
    var visibleScreen: NSScreen? { isVisible ? panel?.screen : nil }

    func toggle(preferredScreen: NSScreen? = nil) {
        isVisible ? hide() : show(preferredScreen: preferredScreen)
    }

    /// `repositions: false` 用在截圖時暫時收起後放回原位，不跟著前景視窗跳螢幕。
    func show(preferredScreen: NSScreen? = nil, repositions: Bool = true) {
        let panel = panel ?? makePanel()
        model.refreshPermission()
        if repositions {
            place(panel, preferredScreen: preferredScreen)
        }
        panel.orderFrontRegardless()
        startWatchingOutsideClicks()
    }

    private func place(_ panel: NSPanel, preferredScreen: NSScreen?) {
        let screens = NSScreen.screens
        let metrics = screens.map { PanelScreen(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        guard let index = PanelScreenSelector.targetIndex(
            screens: metrics,
            preferredIndex: preferredScreen.flatMap { screens.firstIndex(of: $0) },
            frontWindowFrame: preferredScreen == nil ? frontWindowFrame() : nil,
            mainIndex: NSScreen.main.flatMap { screens.firstIndex(of: $0) },
            mouse: NSEvent.mouseLocation
        ) else { return }
        let frame = PanelPlacement.frame(
            current: hasKnownFrame ? panel.frame : nil,
            defaultSize: Self.defaultSize,
            minSize: panel.minSize,
            target: metrics[index]
        )
        panel.setFrame(frame, display: false)
        hasKnownFrame = true
    }

    func hide() {
        hideKeepingSelection()
        model.selection.removeAll()
    }

    func hideKeepingSelection() {
        stopWatchingOutsideClicks()
        panel?.orderOut(nil)
    }

    /// 全域滑鼠監聽只收「送往其他 App」的點擊，不需要輔助使用權限；點自己的設定視窗或選單列不會收起面板。
    private func startWatchingOutsideClicks() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            let click = NSEvent.mouseLocation
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel else { return }
                if PanelDismissPolicy.shouldDismiss(click: click, panelFrame: panel.frame, isPanelVisible: panel.isVisible) {
                    self.hide()
                }
            }
        }
    }

    private func stopWatchingOutsideClicks() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
        }
        outsideClickMonitor = nil
    }

    private func makePanel() -> FloatingPanel {
        let panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: Self.defaultSize))
        panel.contentView = NSHostingView(rootView: LibraryView(model: model))
        panel.delegate = self
        panel.onCancel = { [weak self] in
            MainActor.assumeIsolated { self?.handleEscape() }
        }
        panel.onKeyCommand = { [weak self] event in
            MainActor.assumeIsolated { self?.handleKey(event) ?? false }
        }
        hasKnownFrame = panel.setFrameUsingName(Self.frameAutosaveName)
        panel.setFrameAutosaveName(Self.frameAutosaveName)
        self.panel = panel
        return panel
    }

    private func handleEscape() {
        if model.selection.isEmpty {
            hide()
        } else {
            model.selection.removeAll()
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if flags == .command, key == "a" {
            model.selectAllVisible()
            return true
        }
        if flags == .command, key == "c", !model.selection.isEmpty {
            model.copySelection()
            return true
        }
        if flags.isEmpty || flags == .command, event.keyCode == 0x33 || event.keyCode == 0x75, !model.selection.isEmpty {
            model.delete(ids: model.selection)
            return true
        }
        if flags.isEmpty, event.keyCode == 0x31, !event.isARepeat, !model.selection.isEmpty {
            model.openEditorForSelection()
            return true
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        stopWatchingOutsideClicks()
        model.selection.removeAll()
    }
}

// MARK: - SwiftUI 內容

struct LibraryView: View {
    @ObservedObject var model: AppModel
    @State private var confirmingDeleteAll: LibraryTab?
    @Environment(\.usesOpaquePanelBackground) private var usesOpaquePanelBackground

    init(model: AppModel, confirmingDeleteAll: LibraryTab? = nil) {
        self.model = model
        _confirmingDeleteAll = State(initialValue: confirmingDeleteAll)
    }

    @ViewBuilder
    private var panelBackground: some View {
        if usesOpaquePanelBackground {
            Color(nsColor: .windowBackgroundColor)
        } else {
            VisualEffectBackground(material: .popover)
        }
    }

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 12)]

    var body: some View {
        VStack(spacing: 0) {
            header
            if !model.permissionGranted {
                PermissionBanner(model: model)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }
            if let error = model.storeError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
            }
            actionBar
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            Divider().opacity(0.5)
            content
            Divider().opacity(0.5)
            footer
        }
        .background(panelBackground.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .top)
        .tint(Brand.accent)
        .onChange(of: model.tab) {
            confirmingDeleteAll = nil
        }
        .onChange(of: model.visibleCount(for: model.tab)) { _, count in
            if count == 0 { confirmingDeleteAll = nil }
        }
        .onChange(of: model.selection.isEmpty) { _, isEmpty in
            if !isEmpty { confirmingDeleteAll = nil }
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 22, height: 22)
                    .accessibilityHidden(true)
                Text("EasyCopyPaste")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    model.showSettings()
                } label: {
                    Image(systemName: "gearshape")
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help("設定")
                Button {
                    model.hidePanel()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("關閉（Esc）")
                .accessibilityLabel("關閉縮圖面板")
            }
            TabSwitcher(selection: $model.tab, items: [
                (.batch, "本次批次", model.pendingIDs.count),
                (.history, "全部歷史", model.records.count),
            ])
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    /// 說明文字與按鈕分兩排：340pt 最小寬度下「刪除全部」和「複製全部並歸檔」並排才不會壓爆提示文字，各狀態高度也一致。
    private var actionBar: some View {
        let tab = model.tab
        let count = model.visibleCount(for: tab)
        let isConfirming = model.selection.isEmpty && confirmingDeleteAll == tab && count > 0
        return VStack(alignment: .leading, spacing: 6) {
            actionStatus(isConfirming: isConfirming, count: count)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if !model.selection.isEmpty {
                    Spacer()
                    Button("複製所選") { model.copySelection() }
                        .help("依拍攝順序（舊→新）複製，不影響本次批次")
                    Button(role: .destructive) {
                        model.delete(ids: model.selection)
                    } label: {
                        Text("刪除所選").foregroundStyle(.red)
                    }
                    Button("取消選取") { model.selection.removeAll() }
                        .buttonStyle(.borderless)
                } else if isConfirming {
                    Spacer()
                    Button("取消") { confirmingDeleteAll = nil }
                    Button(role: .destructive) {
                        confirmingDeleteAll = nil
                        model.deleteAll(in: tab)
                    } label: {
                        Label("確認刪除", systemImage: "trash.fill").foregroundStyle(.red)
                    }
                } else {
                    Button(role: .destructive) {
                        confirmingDeleteAll = tab
                    } label: {
                        Label("刪除全部", systemImage: "trash").foregroundStyle(.red)
                    }
                    .disabled(count == 0)
                    .help(tab == .batch ? "刪除本次批次的截圖（不影響已歸檔的歷史）" : "刪除全部歷史截圖")
                    Spacer()
                    if tab == .batch {
                        Button {
                            model.copyPendingBatch()
                        } label: {
                            Label("複製全部並歸檔", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(count == 0)
                        .help(shortcutHelp(.copyPendingBatch, fallback: "複製本次批次並歸檔"))
                    }
                }
            }
            .frame(minHeight: 24)
        }
        .controlSize(.small)
    }

    @ViewBuilder
    private func actionStatus(isConfirming: Bool, count: Int) -> some View {
        if !model.selection.isEmpty {
            Text("已選 \(model.selection.count) 張")
                .font(.caption.weight(.semibold))
        } else if isConfirming {
            Text(model.tab == .batch ? "確定刪除本次批次 \(count) 張？" : "確定刪除全部 \(count) 張？")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.red)
        } else if model.tab == .batch {
            Text("拖曳縮圖到聊天視窗，或一鍵複製後按 ⌘V")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Text("保留最新 \(model.retentionLimit) 張，超過自動淘汰")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var content: some View {
        let items = model.visibleRecords
        if items.isEmpty {
            EmptyStateView(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let ordinals = CaptureOrdinal.numbers(newestFirst: items)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(items) { record in
                        ThumbnailCell(model: model, record: record, ordinal: ordinals[record.id] ?? 0)
                    }
                }
                .padding(14)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            CaptureButton(model: model, symbol: "macwindow.on.rectangle", title: "全螢幕", action: .captureFullScreen, kind: .fullScreen)
            CaptureButton(model: model, symbol: "macwindow", title: "視窗", action: .captureWindow, kind: .window)
            CaptureButton(model: model, symbol: "rectangle.dashed", title: "區域", action: .captureRegion, kind: .region)
            Spacer()
            Text("Esc 關閉")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func shortcutHelp(_ action: HotKeyAction, fallback: String) -> String {
        guard let combo = model.hotKeys.combo(for: action) else { return fallback }
        return "\(fallback)（\(combo.displayString)）"
    }
}

/// 浮動面板多半不是 key window，系統分段控制項會以「非作用中」樣式繪製、看不出選了哪頁；改用自繪膠囊切換。
private struct TabSwitcher: View {
    @Binding var selection: LibraryTab
    let items: [(tab: LibraryTab, title: String, count: Int)]
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.tab) { item in
                let isSelected = selection == item.tab
                Button {
                    withAnimation(.snappy(duration: 0.2)) { selection = item.tab }
                } label: {
                    HStack(spacing: 6) {
                        Text(item.title)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        Text("\(item.count)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(isSelected ? Brand.accent : Color.primary.opacity(0.1)))
                            .foregroundStyle(isSelected ? Color.white : Color.secondary)
                    }
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.9))
                                .shadow(color: .black.opacity(0.12), radius: 1.5, y: 0.5)
                                .matchedGeometryEffect(id: "tab", in: highlight)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.07)))
    }
}

private struct CaptureButton: View {
    @ObservedObject var model: AppModel
    let symbol: String
    let title: String
    let action: HotKeyAction
    let kind: AppModel.CaptureKind

    var body: some View {
        Button {
            model.capture(kind)
        } label: {
            Label(title, systemImage: symbol)
                .font(.caption)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(model.isCapturing)
        .help(model.hotKeys.combo(for: action).map { "\(action.title)（\($0.displayString)）" } ?? action.title)
    }
}

private struct PermissionBanner: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield")
                .font(.title3)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text("需要「螢幕錄製」權限")
                    .font(.callout.weight(.semibold))
                Text("到「系統設定 › 隱私權與安全性 › 螢幕錄製」打開 EasyCopyPaste，再結束並重新開啟 App。若清單裡已經是開的，先用「−」移除 EasyCopyPaste 再重新加入（App 更新後舊授權會失效）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("開啟系統設定") {
                        ScreenRecordingPermission.request()
                        ScreenRecordingPermission.openSystemSettings()
                    }
                    .buttonStyle(.borderedProminent)
                    Button("重新檢查") { model.refreshPermission() }
                }
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.12)))
    }
}

private struct EmptyStateView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: model.tab == .batch ? "tray" : "photo.on.rectangle.angled")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.secondary)
            Text(model.tab == .batch ? "本次批次沒有新截圖" : "還沒有任何截圖")
                .font(.headline)
            VStack(alignment: .leading, spacing: 6) {
                shortcutRow(.captureFullScreen)
                shortcutRow(.captureWindow)
                shortcutRow(.captureRegion)
                shortcutRow(.copyPendingBatch)
            }
            .font(.caption)
            if model.tab == .batch && !model.records.isEmpty {
                Button("查看全部歷史（\(model.records.count)）") { model.tab = .history }
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
        .padding(24)
    }

    private func shortcutRow(_ action: HotKeyAction) -> some View {
        HStack(spacing: 10) {
            Text(model.hotKeys.combo(for: action)?.displayString ?? "未設定")
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(0.08)))
                .frame(minWidth: 56, alignment: .trailing)
            Text(action.title)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ThumbnailCell: View {
    @ObservedObject var model: AppModel
    let record: CaptureRecord
    let ordinal: Int
    @State private var image: NSImage?
    @State private var hovering = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hant_TW")
        formatter.dateFormat = "M/d HH:mm:ss"
        return formatter
    }()

    private var isSelected: Bool { model.selection.contains(record.id) }
    private var isPending: Bool { model.pendingIDs.contains(record.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(4)
                } else {
                    ProgressView().controlSize(.small)
                }
                DragSourceRepresentable(
                    onClick: { model.toggleSelection(record.id) },
                    onDoubleClick: { model.openEditor(for: record) },
                    onHover: { hovering = $0 },
                    dragEntries: { dragEntries() },
                    menu: { contextMenu() }
                )
                overlayControls
            }
            .frame(height: 104)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Brand.accent : Color.primary.opacity(hovering ? 0.25 : 0.1), lineWidth: isSelected ? 2.5 : 1)
            )

            HStack(spacing: 5) {
                Text(Self.timeFormatter.string(from: record.createdAt))
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Tag(text: record.source.displayName, color: .secondary)
                if isPending {
                    Tag(text: "批次", color: Brand.accent)
                }
            }
        }
        .task(id: ThumbnailLoadID(id: record.id, revision: model.thumbnailRevision(for: record.id))) {
            image = await model.thumbnails.load(url: model.fileURL(for: record), key: record.id.uuidString)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("第 \(ordinal) 張，\(record.source.displayName)截圖，\(Self.timeFormatter.string(from: record.createdAt))")
    }

    private var overlayControls: some View {
        VStack {
            HStack {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? Brand.accent : Color.white)
                    .shadow(color: .black.opacity(0.45), radius: 2)
                    .opacity(isSelected || hovering ? 1 : 0)
                    .allowsHitTesting(false)
                Spacer()
                if hovering {
                    HStack(spacing: 4) {
                        IconButton(symbol: "arrow.up.left.and.arrow.down.right", help: "預覽與編輯（雙擊或空白鍵）") { model.openEditor(for: record) }
                        IconButton(symbol: "doc.on.doc", help: "複製這張") { model.copy(record) }
                        IconButton(symbol: "trash", help: "刪除這張", destructive: true) { model.delete(ids: [record.id]) }
                    }
                }
            }
            Spacer()
            HStack {
                OrdinalBadge(number: ordinal)
                Spacer()
            }
        }
        .padding(6)
    }

    private func dragEntries() -> [DragEntry] {
        model.dragRecords(startingFrom: record).map { item in
            let url = model.fileURL(for: item)
            let preview = model.thumbnails.cached(for: item.id.uuidString) ?? NSWorkspace.shared.icon(forFile: url.path)
            return DragEntry(url: url, image: preview)
        }
    }

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        let count = model.selection.contains(record.id) ? model.selection.count : 1
        menu.addItem(ClosureMenuItem(title: "放大預覽與編輯", symbol: "arrow.up.left.and.arrow.down.right") { model.openEditor(for: record) })
        menu.addItem(.separator())
        if count > 1 {
            menu.addItem(ClosureMenuItem(title: "複製所選 \(count) 張", symbol: "doc.on.doc") { model.copySelection() })
        } else {
            menu.addItem(ClosureMenuItem(title: "複製", symbol: "doc.on.doc") { model.copy(record) })
        }
        menu.addItem(ClosureMenuItem(title: "在 Finder 中顯示", symbol: "folder") { model.revealInFinder(record) })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: model.selection.contains(record.id) ? "取消勾選" : "勾選", symbol: "checkmark.circle") {
            model.toggleSelection(record.id)
        })
        menu.addItem(.separator())
        if count > 1 {
            menu.addItem(ClosureMenuItem(title: "刪除所選 \(count) 張", symbol: "trash") { model.delete(ids: model.selection) })
        } else {
            menu.addItem(ClosureMenuItem(title: "刪除", symbol: "trash") { model.delete(ids: [record.id]) })
        }
        return menu
    }
}

private struct ThumbnailLoadID: Hashable {
    let id: UUID
    let revision: Int
}

/// 固定深色底白字，蓋在任何截圖內容上（深淺色模式皆同）都讀得清楚。
private struct OrdinalBadge: View {
    let number: Int

    var body: some View {
        Text("#\(number)")
            .font(.system(size: 10.5, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.black.opacity(0.62)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.5))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct Tag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}

private struct IconButton: View {
    let symbol: String
    let help: String
    var destructive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
                .foregroundStyle(destructive ? Color.red : Color.primary)
                .background(Circle().fill(.regularMaterial))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - AppKit 拖曳來源

struct DragEntry {
    let url: URL
    let image: NSImage
}

private struct DragSourceRepresentable: NSViewRepresentable {
    let onClick: () -> Void
    let onDoubleClick: () -> Void
    let onHover: (Bool) -> Void
    let dragEntries: () -> [DragEntry]
    let menu: () -> NSMenu

    func makeNSView(context: Context) -> DragSourceView {
        let view = DragSourceView()
        update(view)
        return view
    }

    func updateNSView(_ view: DragSourceView, context: Context) {
        update(view)
    }

    private func update(_ view: DragSourceView) {
        view.onClick = onClick
        view.onDoubleClick = onDoubleClick
        view.onHover = onHover
        view.dragEntries = dragEntries
        view.menuProvider = menu
    }
}

/// 用 AppKit `NSDraggingSource` 一次拖出多個 `NSDraggingItem`（各帶一個檔案 URL），聊天 App 才能一次收到多張。
final class DragSourceView: NSView, NSDraggingSource {
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    var dragEntries: (() -> [DragEntry])?
    var menuProvider: (() -> NSMenu)?

    private var mouseDownEvent: NSEvent?
    private var didStartDrag = false
    private var trackingArea: NSTrackingArea?
    private static let dragThreshold: CGFloat = 4
    private static let stackOffset: CGFloat = 6

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        didStartDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent, !didStartDrag else { return }
        let distance = hypot(event.locationInWindow.x - down.locationInWindow.x, event.locationInWindow.y - down.locationInWindow.y)
        guard distance >= Self.dragThreshold, let entries = dragEntries?(), !entries.isEmpty else { return }
        didStartDrag = true

        let origin = convert(down.locationInWindow, from: nil)
        let side = min(bounds.width, bounds.height, 96)
        let items = entries.enumerated().map { index, entry -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: entry.url as NSURL)
            let offset = CGFloat(min(index, 4)) * Self.stackOffset
            let frame = NSRect(x: origin.x - side / 2 + offset, y: origin.y - side / 2 - offset, width: side, height: side * 0.75)
            item.setDraggingFrame(frame, contents: entry.image)
            return item
        }
        let session = beginDraggingSession(with: items, event: down, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .pile
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownEvent = nil }
        guard !didStartDrag, mouseDownEvent != nil else { return }
        for action in ThumbnailClick.actions(forClickCount: event.clickCount) {
            switch action {
            case .toggleSelection: onClick?()
            case .openEditor: onDoubleClick?()
            }
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?()
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
