import AppKit
import EasyCopyPasteCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var statusMenu: StatusMenuController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel()
        self.model = model
        if let previewDirectory = DevPreviewRenderer.requestedDirectory {
            model.start(registerHotKeys: false)
            DevPreviewRenderer.run(model: model, into: previewDirectory)
            return
        }
        statusMenu = StatusMenuController(model: model)
        model.start()
        model.updates.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        model?.showSettings()
        return false
    }
}
