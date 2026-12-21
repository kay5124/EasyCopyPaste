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
        statusItem.button?.imagePosition = .imageLeading
        menu.delegate = self
        statusItem.menu = menu
        model.onStateChange = { [weak self] in self?.refreshButton() }
        model.updates.onChange = { [weak self] in self?.refreshButton() }
        refreshButton()
    }

    private func refreshButton() {
        let count = model.pendingIDs.count
        let update = model.updates.menuRelease
        statusItem.button?.title = count > 0 ? " \(count)" : ""
        statusItem.button?.image = StatusIcon.image(showingUpdateBadge: update != nil)
        var tooltip = count > 0 ? ["EasyCopyPaste · 本次批次 \(count) 張"] : ["EasyCopyPaste"]
        if let update { tooltip.append("有新版本 \(update.version.displayString)") }
        statusItem.button?.toolTip = tooltip.joined(separator: "\n")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let pending = model.pendingIDs.count

        if let update = model.updates.menuRelease {
            let updateItem = ClosureMenuItem(title: "有新版本 \(update.version.displayString) — 前往下載…", symbol: "arrow.down.circle.fill") { [weak self] in
                self?.model.updates.openDownloadPage(update)
            }
            updateItem.attributedTitle = NSAttributedString(string: updateItem.title, attributes: [
                .font: NSFont.menuFont(ofSize: 0).bold,
                .foregroundColor: NSColor.controlAccentColor,
            ])
            menu.addItem(updateItem)
            menu.addItem(.separator())
        }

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

        let clickedMenuBarScreen = menuBarScreenUnderMouse()
        let editLatest = ClosureMenuItem(title: "編輯最新截圖…", symbol: "arrow.up.left.and.arrow.down.right") { [weak self] in
            self?.model.openEditorForLatest(preferredScreen: clickedMenuBarScreen)
        }
        editLatest.isEnabled = !model.records.isEmpty
        menu.addItem(editLatest)

        let batch = item(.copyPendingBatch, symbol: "square.stack.3d.up", title: "複製本次批次並歸檔（\(pending) 張）") { [weak self] in
            self?.model.perform(.copyPendingBatch)
        }
        batch.isEnabled = pending > 0
        menu.addItem(batch)

        menu.addItem(item(.togglePanel, symbol: "rectangle.grid.2x2", title: model.isPanelVisible ? "隱藏縮圖面板" : "顯示縮圖面板") { [weak self] in
            self?.model.togglePanel(preferredScreen: clickedMenuBarScreen)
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
        let checkItem = ClosureMenuItem(title: model.updates.isChecking ? "正在檢查更新…" : "檢查更新…", symbol: "arrow.triangle.2.circlepath") { [weak self] in
            self?.model.updates.checkFromMenu()
        }
        checkItem.isEnabled = !model.updates.isChecking
        menu.addItem(checkItem)
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "結束 EasyCopyPaste", keyEquivalent: "q") { NSApp.terminate(nil) })
    }

    /// 多螢幕時每顆都有選單列；選單打開當下滑鼠就在使用者點的那條上，比 `statusItem.button?.window?.screen` 可靠。
    private func menuBarScreenUnderMouse() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? statusItem.button?.window?.screen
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

/// 選單列圖示；有新版本時右上角加一個實心小圓點（template 圖，跟著系統深淺色，不閃爍）。
@MainActor
enum StatusIcon {
    private static let symbolName = "camera.viewfinder"
    private static var cache: [Bool: NSImage] = [:]

    static func image(showingUpdateBadge badge: Bool) -> NSImage? {
        if let cached = cache[badge] { return cached }
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: "EasyCopyPaste") else { return nil }
        guard badge else {
            symbol.isTemplate = true
            cache[badge] = symbol
            return symbol
        }
        let size = symbol.size
        let dotDiameter = max(5, size.height * 0.36)
        let dot = NSRect(x: size.width - dotDiameter, y: size.height - dotDiameter, width: dotDiameter, height: dotDiameter)
        let image = NSImage(size: size, flipped: false) { _ in
            symbol.draw(in: NSRect(origin: .zero, size: size))
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "EasyCopyPaste（有新版本）"
        cache[badge] = image
        return image
    }
}

private extension NSFont {
    var bold: NSFont { NSFontManager.shared.convert(self, toHaveTrait: .boldFontMask) }
}
