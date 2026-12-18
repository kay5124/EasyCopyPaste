import CoreGraphics
import Foundation
import XCTest
@testable import EasyCopyPasteCore

final class HotKeyConfigurationTests: XCTestCase {
    func testDefaultsMatchSpec() {
        let defaults = HotKeyConfiguration.defaults
        XCTAssertEqual(defaults.combo(for: .captureFullScreen)?.displayString, "⌥⇧1")
        XCTAssertEqual(defaults.combo(for: .captureWindow)?.displayString, "⌥⇧2")
        XCTAssertEqual(defaults.combo(for: .captureRegion)?.displayString, "⌥⇧3")
        XCTAssertEqual(defaults.combo(for: .copyLatest)?.displayString, "⌥⇧V")
        XCTAssertEqual(defaults.combo(for: .copyPendingBatch)?.displayString, "⌥⇧A")
        XCTAssertEqual(defaults.combo(for: .togglePanel)?.displayString, "⌥⇧E")
        XCTAssertEqual(Set(defaults.bindings.values).count, HotKeyAction.allCases.count, "預設值彼此不衝突")
    }

    func testCarbonFlags() {
        XCTAssertEqual(KeyModifiers([.option, .shift]).carbonFlags, 0x0A00)
        XCTAssertEqual(KeyModifiers([.command, .control]).carbonFlags, 0x1100)
    }

    func testConflictIsRejectedAndOriginalKept() {
        var configuration = HotKeyConfiguration.defaults
        let taken = HotKeyConfiguration.defaults.combo(for: .copyLatest)!

        XCTAssertThrowsError(try configuration.setCombo(taken, for: .togglePanel)) { error in
            XCTAssertEqual(error as? HotKeyBindingError, .conflict(with: .copyLatest))
        }
        XCTAssertEqual(configuration, .defaults)
    }

    func testComboWithoutPrimaryModifierIsRejected() {
        var configuration = HotKeyConfiguration.defaults
        XCTAssertThrowsError(try configuration.setCombo(KeyCombo(keyCode: KeyCodeNames.ansiE, modifiers: [.shift]), for: .togglePanel)) { error in
            XCTAssertEqual(error as? HotKeyBindingError, .missingModifier)
        }
    }

    func testPersistenceRoundTripAndReset() throws {
        let storage = InMemoryKeyValueStore()
        let settings = HotKeySettingsStore(storage: storage)
        XCTAssertEqual(settings.load(), .defaults, "沒存過時回預設值")

        var configuration = settings.load()
        try configuration.setCombo(KeyCombo(keyCode: 0x23, modifiers: [.command, .control]), for: .togglePanel)
        try configuration.setCombo(nil, for: .captureWindow)
        try settings.save(configuration)

        let reloaded = HotKeySettingsStore(storage: storage).load()
        XCTAssertEqual(reloaded, configuration)
        XCTAssertEqual(reloaded.combo(for: .togglePanel)?.displayString, "⌃⌘P")
        XCTAssertNil(reloaded.combo(for: .captureWindow), "停用的動作重載後仍是停用")

        XCTAssertEqual(settings.resetToDefaults(), .defaults)
        XCTAssertEqual(HotKeySettingsStore(storage: storage).load(), .defaults)
    }

    func testCorruptStoredDataFallsBackToDefaults() {
        let storage = InMemoryKeyValueStore()
        storage.setData(Data("garbage".utf8), forKey: HotKeySettingsStore.storageKey)
        XCTAssertEqual(HotKeySettingsStore(storage: storage).load(), .defaults)
    }

    func testResetSingleAction() throws {
        var configuration = HotKeyConfiguration.defaults
        try configuration.setCombo(KeyCombo(keyCode: 0x23, modifiers: [.command, .option]), for: .captureRegion)
        try configuration.resetToDefault(.captureRegion)
        XCTAssertEqual(configuration, .defaults)
    }

    func testRetentionSettingPersistsAndClamps() {
        let storage = InMemoryKeyValueStore()
        let settings = AppSettingsStore(storage: storage)
        XCTAssertEqual(settings.retentionLimit, 20)
        settings.retentionLimit = 50
        XCTAssertEqual(AppSettingsStore(storage: storage).retentionLimit, 50)
        settings.retentionLimit = 1000
        XCTAssertEqual(AppSettingsStore(storage: storage).retentionLimit, 200)
    }
}

final class WindowLocatorTests: XCTestCase {
    private let ownPID: Int32 = 100
    private let chatPID: Int32 = 200
    private let editorPID: Int32 = 300

    private func window(_ id: UInt32, pid: Int32, layer: Int = 0, size: CGFloat = 400, alpha: Double = 1, onScreen: Bool = true) -> WindowInfo {
        WindowInfo(windowID: id, ownerPID: pid, ownerName: "App\(pid)", layer: layer,
                   bounds: CGRect(x: 0, y: 0, width: size, height: size), alpha: alpha, isOnScreen: onScreen)
    }

    func testSkipsOwnPanelAndHUDAndPicksFrontmostAppWindow() {
        let list = StubWindowList([
            window(1, pid: ownPID, layer: 25),
            window(2, pid: ownPID),
            window(3, pid: editorPID),
            window(4, pid: chatPID),
        ])
        let locator = WindowLocator(provider: list, ownPID: ownPID)

        XCTAssertEqual(locator.locate(frontmostAppPID: chatPID), .found(list.windows[3]))
    }

    func testFiltersNonNormalLayerTransparentTinyAndOffscreen() {
        let list = StubWindowList([
            window(1, pid: chatPID, layer: 24),
            window(2, pid: chatPID, alpha: 0),
            window(3, pid: chatPID, size: 10),
            window(4, pid: chatPID, onScreen: false),
            window(5, pid: chatPID),
        ])
        let locator = WindowLocator(provider: list, ownPID: ownPID)

        XCTAssertEqual(locator.locate(frontmostAppPID: chatPID), .found(list.windows[4]))
    }

    func testNoEligibleWindowForFrontmostAppReportsAppName() {
        let list = StubWindowList([window(1, pid: editorPID), window(2, pid: chatPID, layer: 3)])
        let locator = WindowLocator(provider: list, ownPID: ownPID)

        XCTAssertEqual(locator.locate(frontmostAppPID: chatPID, frontmostAppName: "Chat"), .noEligibleWindow(appName: "Chat"))
    }

    func testWhenSelfIsFrontmostFallsBackToTopmostOtherWindow() {
        let list = StubWindowList([window(1, pid: ownPID), window(2, pid: editorPID)])
        let locator = WindowLocator(provider: list, ownPID: ownPID)

        XCTAssertEqual(locator.locate(frontmostAppPID: ownPID), .found(list.windows[1]))
        XCTAssertEqual(WindowLocator(provider: StubWindowList([window(1, pid: ownPID)]), ownPID: ownPID).locate(frontmostAppPID: nil),
                       .noEligibleWindow(appName: nil))
    }

    func testScreenCaptureArguments() {
        let output = URL(fileURLWithPath: "/tmp/out.png")
        XCTAssertEqual(ScreenCaptureCommand.arguments(for: .fullScreen(displayBounds: nil), output: output), ["-x", "-t", "png", "-m", "/tmp/out.png"])
        XCTAssertEqual(ScreenCaptureCommand.arguments(for: .fullScreen(displayBounds: CGRect(x: -1920, y: 0, width: 1920, height: 1080)), output: output),
                       ["-x", "-t", "png", "-R-1920,0,1920,1080", "/tmp/out.png"])
        XCTAssertEqual(ScreenCaptureCommand.arguments(for: .window(id: 42), output: output), ["-x", "-t", "png", "-o", "-l", "42", "/tmp/out.png"])
        XCTAssertEqual(ScreenCaptureCommand.arguments(for: .region, output: output), ["-i", "-x", "-t", "png", "/tmp/out.png"])
    }
}
