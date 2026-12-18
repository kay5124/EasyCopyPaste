import CoreGraphics
import Foundation
import XCTest
@testable import EasyCopyPasteCore

final class DisplayLocatorTests: XCTestCase {
    private let laptop = CGRect(x: 0, y: 0, width: 1352, height: 878)
    private let externalLeft = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
    private let externalFarLeft = CGRect(x: -3840, y: 0, width: 1920, height: 1080)

    func testPicksDisplayUnderMouseInsteadOfMainDisplay() {
        let displays = [laptop, externalLeft, externalFarLeft]
        XCTAssertEqual(DisplayLocator.bounds(containing: CGPoint(x: -1239, y: 876), displays: displays), externalLeft)
        XCTAssertEqual(DisplayLocator.bounds(containing: CGPoint(x: -3000, y: 10), displays: displays), externalFarLeft)
        XCTAssertEqual(DisplayLocator.bounds(containing: CGPoint(x: 100, y: 100), displays: displays), laptop)
    }

    func testFallsBackToMainDisplayWhenPointIsOutside() {
        XCTAssertEqual(DisplayLocator.bounds(containing: CGPoint(x: 99_999, y: 0), displays: [laptop, externalLeft]), laptop)
        XCTAssertNil(DisplayLocator.bounds(containing: .zero, displays: []))
    }
}

final class PanelDismissPolicyTests: XCTestCase {
    private let frame = CGRect(x: 100, y: 100, width: 400, height: 560)

    func testClickOutsideVisiblePanelDismisses() {
        XCTAssertTrue(PanelDismissPolicy.shouldDismiss(click: CGPoint(x: 50, y: 300), panelFrame: frame, isPanelVisible: true))
        XCTAssertTrue(PanelDismissPolicy.shouldDismiss(click: CGPoint(x: 300, y: 700), panelFrame: frame, isPanelVisible: true))
    }

    func testClickInsideOrHiddenPanelKeepsState() {
        XCTAssertFalse(PanelDismissPolicy.shouldDismiss(click: CGPoint(x: 300, y: 300), panelFrame: frame, isPanelVisible: true))
        XCTAssertFalse(PanelDismissPolicy.shouldDismiss(click: CGPoint(x: 50, y: 300), panelFrame: frame, isPanelVisible: false))
    }
}

final class HotKeyPressGateTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testAutoRepeatWhileHeldFiresOnce() {
        var gate = HotKeyPressGate(repeatWindow: 0.6)
        XCTAssertTrue(gate.shouldFire(id: 1, at: start))
        XCTAssertFalse(gate.shouldFire(id: 1, at: start.addingTimeInterval(0.24)), "按住時的重複事件不能再截一張")
        XCTAssertFalse(gate.shouldFire(id: 1, at: start.addingTimeInterval(0.30)))
    }

    func testReleaseThenPressFiresAgain() {
        var gate = HotKeyPressGate(repeatWindow: 0.6)
        XCTAssertTrue(gate.shouldFire(id: 1, at: start))
        gate.release(id: 1)
        XCTAssertTrue(gate.shouldFire(id: 1, at: start.addingTimeInterval(0.2)))
    }

    func testMissingReleaseRecoversAfterWindow() {
        var gate = HotKeyPressGate(repeatWindow: 0.6)
        XCTAssertTrue(gate.shouldFire(id: 1, at: start))
        XCTAssertTrue(gate.shouldFire(id: 1, at: start.addingTimeInterval(0.7)), "沒收到放開事件也不能永久卡住")
    }

    func testDifferentKeysAreIndependent() {
        var gate = HotKeyPressGate()
        XCTAssertTrue(gate.shouldFire(id: 1, at: start))
        XCTAssertTrue(gate.shouldFire(id: 2, at: start))
    }

    func testOptionOnlyCombosAreFlagged() {
        XCTAssertTrue(KeyCombo(keyCode: KeyCodeNames.ansi1, modifiers: [.option, .shift]).mayBeBlockedBySystem)
        XCTAssertTrue(KeyCombo(keyCode: KeyCodeNames.ansi1, modifiers: [.option]).mayBeBlockedBySystem)
        XCTAssertFalse(KeyCombo(keyCode: KeyCodeNames.ansi1, modifiers: [.control, .option]).mayBeBlockedBySystem)
        XCTAssertFalse(KeyCombo(keyCode: KeyCodeNames.ansi1, modifiers: [.command, .shift]).mayBeBlockedBySystem)
    }
}
