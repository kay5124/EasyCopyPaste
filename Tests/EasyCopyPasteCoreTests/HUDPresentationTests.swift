import CoreGraphics
import XCTest
@testable import EasyCopyPasteCore

final class HUDPresentationGateTests: XCTestCase {
    func testNormalShowAndFadeOutCompletes() {
        var gate = HUDPresentationGate()
        let token = gate.beginShow()

        XCTAssertTrue(gate.isVisible)
        XCTAssertTrue(gate.shouldStartFadeOut(for: token))
        XCTAssertTrue(gate.completeFadeOut(for: token))
        XCTAssertFalse(gate.isVisible)
        XCTAssertFalse(gate.completeFadeOut(for: token), "同一輪淡出不可重複完成")
    }

    func testNewShowDuringFadeOutInvalidatesStaleCompletion() {
        var gate = HUDPresentationGate()
        let first = gate.beginShow()
        XCTAssertTrue(gate.shouldStartFadeOut(for: first))

        let second = gate.beginShow()
        XCTAssertNotEqual(first, second)
        XCTAssertFalse(gate.shouldStartFadeOut(for: first))
        XCTAssertFalse(gate.completeFadeOut(for: first), "前一次淡出結束不可誤關剛顯示的新 HUD")
        XCTAssertTrue(gate.isVisible)

        XCTAssertTrue(gate.shouldStartFadeOut(for: second))
        XCTAssertTrue(gate.completeFadeOut(for: second))
        XCTAssertFalse(gate.isVisible)
    }

    func testHideImmediatelyInvalidatesInFlightFadeOut() {
        var gate = HUDPresentationGate()
        let token = gate.beginShow()
        gate.hideImmediately()

        XCTAssertFalse(gate.isVisible)
        XCTAssertFalse(gate.shouldStartFadeOut(for: token))
        XCTAssertFalse(gate.completeFadeOut(for: token))
    }
}

final class HUDPlacementTests: XCTestCase {
    private let builtIn = HUDScreenMetrics(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 949)
    )
    private let externalLeft = HUDScreenMetrics(
        frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: -1920, y: 40, width: 1920, height: 1015)
    )

    func testCentersNearTopOfScreenUnderMouse() {
        let size = CGSize(width: 246, height: 54)
        let origin = HUDPlacement.origin(
            for: size,
            mouse: CGPoint(x: 646, y: 254),
            screens: [builtIn, externalLeft]
        )

        XCTAssertEqual(origin, CGPoint(x: 633, y: 867))
    }

    func testPlacesOnNegativeCoordinateExternalDisplayUnderMouse() {
        let size = CGSize(width: 246, height: 54)
        let origin = HUDPlacement.origin(
            for: size,
            mouse: CGPoint(x: -900, y: 500),
            screens: [builtIn, externalLeft]
        )

        XCTAssertEqual(origin, CGPoint(x: -1083, y: 973))
    }

    func testFallsBackWhenMouseOutsideKnownScreens() {
        let size = CGSize(width: 246, height: 54)
        let origin = HUDPlacement.origin(
            for: size,
            mouse: CGPoint(x: 9999, y: 9999),
            screens: [builtIn],
            fallbackVisibleFrame: builtIn.visibleFrame
        )

        XCTAssertEqual(origin, CGPoint(x: 633, y: 867))
    }

    func testClampsWhenHUDExceedsScreenWidth() {
        let narrow = HUDScreenMetrics(
            frame: CGRect(x: 0, y: 0, width: 200, height: 120),
            visibleFrame: CGRect(x: 10, y: 20, width: 180, height: 90)
        )
        let origin = HUDPlacement.origin(
            for: CGSize(width: 300, height: 80),
            mouse: CGPoint(x: 50, y: 50),
            screens: [narrow]
        )

        XCTAssertEqual(origin, CGPoint(x: 10, y: 20))
    }

    func testReturnsNilWhenNoScreenAvailable() {
        XCTAssertNil(HUDPlacement.origin(for: CGSize(width: 246, height: 54), mouse: .zero, screens: []))
    }
}
