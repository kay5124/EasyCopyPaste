import AppKit
import EasyCopyPasteCore
import SwiftUI

/// 開發驗收用：`EasyCopyPaste --render-previews <dir>` 不顯示任何視窗、不註冊快捷鍵，
/// 只把面板與設定頁以深淺色離屏渲染成 PNG 後結束。
private struct OpaquePanelBackgroundKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// 離屏渲染時毛玻璃後面沒有內容可透，改用不透明的視窗底色，預覽才接近實機觀感。
    var usesOpaquePanelBackground: Bool {
        get { self[OpaquePanelBackgroundKey.self] }
        set { self[OpaquePanelBackgroundKey.self] = newValue }
    }
}

@MainActor
enum DevPreviewRenderer {
    static let flag = "--render-previews"
    /// 只輸出 README 用的 `panel-light.png`／`panel-dark.png`，一律用假資料。
    static let readmeImagesFlag = "--render-readme-images"
    /// 改用暫存目錄裡的中性假截圖（2 張已歸檔＋2 張本次批次），不讀使用者真實截圖。
    static let sampleDataFlag = "--sample-data"

    struct Request {
        enum Kind { case allPreviews, readmeImages }
        let kind: Kind
        let directory: URL
        let usesSampleData: Bool
    }

    static var request: Request? {
        let arguments = ProcessInfo.processInfo.arguments
        func directory(after flag: String) -> URL? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        }
        if let directory = directory(after: readmeImagesFlag) {
            return Request(kind: .readmeImages, directory: directory, usesSampleData: true)
        }
        if let directory = directory(after: flag) {
            return Request(kind: .allPreviews, directory: directory, usesSampleData: arguments.contains(sampleDataFlag))
        }
        return nil
    }

    static func run(model: AppModel, request: Request, cleaningUp sampleRoot: URL?) {
        Task { @MainActor in
            try? FileManager.default.createDirectory(at: request.directory, withIntermediateDirectories: true)
            switch request.kind {
            case .allPreviews: await renderAll(model: model, into: request.directory)
            case .readmeImages: await renderReadmeImages(model: model, into: request.directory)
            }
            if let sampleRoot {
                try? FileManager.default.removeItem(at: sampleRoot)
            }
            exit(0)
        }
    }

    private static func renderReadmeImages(model: AppModel, into directory: URL) async {
        model.tab = .history
        model.selection = []
        await render(LibraryView(model: model), size: panelSize, appearance: NSAppearance(named: .aqua),
                     to: directory.appendingPathComponent("panel-light.png"))
        model.selection = Set(model.records.prefix(2).map(\.id))
        await render(LibraryView(model: model), size: panelSize, appearance: NSAppearance(named: .darkAqua),
                     to: directory.appendingPathComponent("panel-dark.png"))
        model.selection = []
    }

    private static func renderAll(model: AppModel, into directory: URL) async {
        let appearances: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]
        for (suffix, appearanceName) in appearances {
            let appearance = NSAppearance(named: appearanceName)
            for tab in LibraryTab.allCases {
                model.tab = tab
                model.selection = []
                await render(LibraryView(model: model), size: panelSize, appearance: appearance,
                             to: directory.appendingPathComponent("panel-\(tab.rawValue)-\(suffix).png"))
                await render(LibraryView(model: model), size: narrowPanelSize, appearance: appearance,
                             to: directory.appendingPathComponent("panel-\(tab.rawValue)-narrow-\(suffix).png"))
                await render(LibraryView(model: model, confirmingDeleteAll: tab), size: narrowPanelSize, appearance: appearance,
                             to: directory.appendingPathComponent("panel-\(tab.rawValue)-confirm-\(suffix).png"))
            }
            model.tab = .history
            model.selection = Set(model.records.prefix(2).map(\.id))
            await render(LibraryView(model: model), size: panelSize, appearance: appearance,
                         to: directory.appendingPathComponent("panel-selection-\(suffix).png"))
            await render(LibraryView(model: model), size: narrowPanelSize, appearance: appearance,
                         to: directory.appendingPathComponent("panel-selection-narrow-\(suffix).png"))
            model.selection = []
            model.updates.showPreviewState(.upToDate, lastCheckedAt: Date().addingTimeInterval(-180))
            await render(SettingsView(model: model), size: settingsSize, appearance: appearance,
                         to: directory.appendingPathComponent("settings-\(suffix).png"))
            model.updates.showPreviewState(.available(sampleRelease(after: model.updates.version.version), isSkipped: false),
                                           lastCheckedAt: Date().addingTimeInterval(-60))
            await render(SettingsView(model: model), size: settingsWithUpdateSize, appearance: appearance,
                         to: directory.appendingPathComponent("settings-update-\(suffix).png"))
        }
    }

    private static let panelSize = LibraryPanelController.defaultSize
    private static let narrowPanelSize = NSSize(width: 340, height: 560)

    static func makeSampleStore() throws -> URL {
        try PreviewSampleCaptures.makeStore()
    }

    /// 設定頁整頁攤開（含軟體更新區塊）才看得出有沒有裁切；有新版時多一張卡片，要更高。
    private static let settingsSize = NSSize(width: 520, height: 870)
    private static let settingsWithUpdateSize = NSSize(width: 520, height: 1020)

    private static func sampleRelease(after current: SemanticVersion) -> UpdateRelease {
        let next = SemanticVersion(major: current.major, minor: current.minor + 1)
        return UpdateRelease(version: next,
                             tagName: next.displayString,
                             body: "## 新功能\n- 自動檢查更新，有新版本時在選單列提示\n- 設定頁新增「軟體更新」區塊",
                             htmlURL: UpdateSource.releasesPage.absoluteString,
                             publishedAt: Date())
    }

    /// 面板用真正的 `FloatingPanel`（含標題列、安全區域）渲染整個視窗框，才抓得到按鈕跑出背景外之類的問題。
    private static func render<Content: View>(_ view: Content, size: NSSize, appearance: NSAppearance?, to url: URL) async {
        let isPanel = Content.self == LibraryView.self
        let window: NSWindow = isPanel
            ? FloatingPanel(contentRect: NSRect(origin: .zero, size: size))
            : NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        if !isPanel {
            window.backgroundColor = appearance?.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.95, alpha: 1)
        }
        let hosting = NSHostingView(rootView: view.environment(\.usesOpaquePanelBackground, true))
        window.contentView = hosting
        window.setContentSize(size)
        hosting.layoutSubtreeIfNeeded()
        try? await Task.sleep(nanoseconds: 900_000_000)
        hosting.layoutSubtreeIfNeeded()
        let target = (isPanel ? hosting.superview : nil) ?? hosting
        guard let rep = target.bitmapImageRepForCachingDisplay(in: target.bounds) else { return }
        target.cacheDisplay(in: target.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.close()
    }
}
