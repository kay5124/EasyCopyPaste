import AppKit
import EasyCopyPasteCore

@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private unowned let model: AppModel
    private let menu = NSMenu()
    private static let menuCloseDelay: TimeInterval = 0.25

    init(model: AppModel) {
        self.model = model
        super.init()
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "EasyCopyPaste")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
        }
        menu.delegate = self
        statusItem.menu = menu
        model.onStateChange = { [weak self] in self?.refreshButton() }
        refreshButton()
    }

    private func refreshButton() {
        let count = model.pendingIDs.count
        statusItem.button?.title = count > 0 ? " \(count)" : ""
        statusItem.button?.toolTip = count > 0 ? "EasyCopyPaste · 本次批次 \(count) 張" : "EasyCopyPaste"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let pending = model.pendingIDs.count

        menu.addItem(item(.captureFullScreen, symbol: "macwindow.on.rectangle") { [weak self] in
            self?.model.capture(.fullScreen, delay: Self.menuCloseDelay)
        })
        menu.addItem(item(.captureWindow, symbol: "macwindow") { [weak self] in
            self?.model.capture(.window, delay: Self.menuCloseDelay)
        })
        menu.addItem(item(.captureRegion, symbol: "rectangle.dashed") { [weak self] in
            self?.model.capture(.region, delay: Self.menuCloseDelay)
        })
        menu.addItem(.separator())

        let latest = item(.copyLatest, symbol: "doc.on.clipboard") { [weak self] in self?.model.perform(.copyLatest) }
        latest.isEnabled = !model.records.isEmpty
        menu.addItem(latest)

        let batch = item(.copyPendingBatch, symbol: "square.stack.3d.up", title: "複製本次批次並歸檔（\(pending) 張）") { [weak self] in
            self?.model.perform(.copyPendingBatch)
        }
        batch.isEnabled = pending > 0
        menu.addItem(batch)

        menu.addItem(item(.togglePanel, symbol: "rectangle.grid.2x2", title: model.isPanelVisible ? "隱藏縮圖面板" : "顯示縮圖面板") { [weak self] in
            self?.model.togglePanel()
        })
        menu.addItem(.separator())

        if !ScreenRecordingPermission.isGranted {
            menu.addItem(ClosureMenuItem(title: "授權螢幕錄製…", symbol: "lock.shield") {
                ScreenRecordingPermission.request()
                ScreenRecordingPermission.openSystemSettings()
            })
        }
        menu.addItem(ClosureMenuItem(title: "開啟截圖資料夾", symbol: "folder") { [weak self] in self?.model.openCapturesFolder() })
        menu.addItem(ClosureMenuItem(title: "設定…", symbol: "gearshape", keyEquivalent: ",") { [weak self] in self?.model.showSettings() })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "結束 EasyCopyPaste", keyEquivalent: "q") { NSApp.terminate(nil) })
    }

    private func item(_ action: HotKeyAction, symbol: String, title: String? = nil, handler: @escaping () -> Void) -> NSMenuItem {
        let menuItem = ClosureMenuItem(title: title ?? action.title, symbol: symbol, handler: handler)
        if let combo = model.hotKeys.combo(for: action) {
            let name = KeyCodeNames.name(for: combo.keyCode)
            if name.count == 1 {
                menuItem.keyEquivalent = name.lowercased()
                menuItem.keyEquivalentModifierMask = combo.modifiers.eventFlags
            }
        }
        return menuItem
    }
}
