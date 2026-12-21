import AppKit
import EasyCopyPasteCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var statusMenu: StatusMenuController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let directory = DevEditorSelfTest.directory {
            guard let sampleRoot = try? DevPreviewRenderer.makeSampleStore() else {
                FileHandle.standardError.write(Data("無法建立假資料，已中止自我檢查\n".utf8))
                exit(1)
            }
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("app.easycopypaste.verify.\(UUID().uuidString)"))
            let model = AppModel(storeRoot: sampleRoot, pasteboard: pasteboard)
            model.hud.isMuted = true
            self.model = model
            model.start(registerHotKeys: false)
            DevEditorSelfTest.run(model: model, pasteboard: pasteboard, into: directory, cleaningUp: sampleRoot)
            return
        }
        if let request = DevPreviewRenderer.request {
            var sampleRoot: URL?
            if request.usesSampleData {
                do {
                    sampleRoot = try DevPreviewRenderer.makeSampleStore()
                } catch {
                    FileHandle.standardError.write(Data("無法建立假資料，為避免輸出真實截圖已中止：\(error)\n".utf8))
                    exit(1)
                }
            }
            let model = sampleRoot.map { AppModel(storeRoot: $0) } ?? AppModel()
            self.model = model
            model.start(registerHotKeys: false)
            DevPreviewRenderer.run(model: model, request: request, cleaningUp: sampleRoot)
            return
        }
        let model = AppModel()
        self.model = model
        statusMenu = StatusMenuController(model: model)
        model.start()
        model.updates.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        model?.showSettings()
        return false
    }
}
