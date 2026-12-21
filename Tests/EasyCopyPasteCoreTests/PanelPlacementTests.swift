import CoreGraphics
import XCTest
@testable import EasyCopyPasteCore

private enum Screens {
    /// 內建螢幕：Cocoa 原點 (0,0)，上方 25pt 選單列。
    static let builtIn = PanelScreen(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                     visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875))
    /// 放在左邊、底部比內建螢幕低的外接螢幕（x、y 皆為負座標）。
    static let externalLeft = PanelScreen(frame: CGRect(x: -1920, y: -180, width: 1920, height: 1080),
                                          visibleFrame: CGRect(x: -1920, y: -180, width: 1920, height: 1055))
    static let all = [builtIn, externalLeft]
}

final class PanelScreenSelectorTests: XCTestCase {
    func testFrontWindowOnExternalNegativeScreenWins() {
        let cgWindow = CGRect(x: -1800, y: 100, width: 800, height: 600)
        let cocoa = PanelScreenSelector.cocoaRect(fromCoreGraphics: cgWindow, primaryScreenHeight: 900)
        XCTAssertEqual(cocoa, CGRect(x: -1800, y: 200, width: 800, height: 600))

        let index = PanelScreenSelector.targetIndex(screens: Screens.all, frontWindowFrame: cocoa, mainIndex: 0, mouse: CGPoint(x: 100, y: 100))
        XCTAssertEqual(index, 1, "前景視窗在外接螢幕就開在外接螢幕，不跟主螢幕或滑鼠")
    }

    func testWindowSpanningScreensPicksLargestIntersection() {
        let mostlyOnBuiltIn = CGRect(x: -300, y: 100, width: 1000, height: 500)
        XCTAssertEqual(PanelScreenSelector.targetIndex(screens: Screens.all, frontWindowFrame: mostlyOnBuiltIn), 0)

        let mostlyOnExternal = CGRect(x: -900, y: 100, width: 1000, height: 500)
        XCTAssertEqual(PanelScreenSelector.targetIndex(screens: Screens.all, frontWindowFrame: mostlyOnExternal), 1)
    }

    func testNoFrontWindowFallsBackToMainThenMouseThenFirst() {
        XCTAssertEqual(PanelScreenSelector.targetIndex(screens: Screens.all, frontWindowFrame: nil, mainIndex: 1, mouse: CGPoint(x: 10, y: 10)), 1)
        XCTAssertEqual(PanelScreenSelector.targetIndex(screens: Screens.all, mainIndex: nil, mouse: CGPoint(x: -100, y: -100)), 1)
        XCTAssertEqual(PanelScreenSelector.targetIndex(screens: Screens.all, mouse: CGPoint(x: 9999, y: 9999)), 0)
        XCTAssertEqual(PanelScreenSelector.targetIndex(screens: Screens.all), 0)
        XCTAssertNil(PanelScreenSelector.targetIndex(screens: []))
    }

    func testWindowOutsideEveryScreenFallsBackToMain() {
        let offscreen = CGRect(x: 5000, y: 5000, width: 400, height: 400)
        XCTAssertEqual(PanelScreenSelector.targetIndex(screens: Screens.all, frontWindowFrame: offscreen, mainIndex: 1), 1)
    }

    func testPreferredScreenFromStatusMenuBeatsFrontWindow() {
        let onBuiltIn = CGRect(x: 100, y: 100, width: 600, height: 400)
        XCTAssertEqual(PanelScreenSelector.targetIndex(screens: Screens.all, preferredIndex: 1, frontWindowFrame: onBuiltIn, mainIndex: 0), 1)
        XCTAssertEqual(PanelScreenSelector.targetIndex(screens: Screens.all, preferredIndex: 7, frontWindowFrame: onBuiltIn), 0, "無效的指定索引要忽略")
    }
}

final class PanelPlacementTests: XCTestCase {
    private let defaultSize = CGSize(width: 400, height: 560)
    private let minSize = CGSize(width: 340, height: 360)

    func testFirstOpenGoesToTopRightOfTarget() {
        let frame = PanelPlacement.frame(current: nil, defaultSize: defaultSize, minSize: minSize, target: Screens.externalLeft)
        XCTAssertEqual(frame, CGRect(x: -1920 + 1920 - 400 - 24, y: -180 + 1055 - 560 - 24, width: 400, height: 560))
    }

    func testPanelOnOtherScreenMovesToTargetKeepingUserSize() {
        let onBuiltIn = CGRect(x: 900, y: 200, width: 480, height: 640)
        let frame = PanelPlacement.frame(current: onBuiltIn, defaultSize: defaultSize, minSize: minSize, target: Screens.externalLeft)
        XCTAssertEqual(frame.size, CGSize(width: 480, height: 640))
        XCTAssertEqual(frame.maxX, Screens.externalLeft.visibleFrame.maxX - 24)
        XCTAssertEqual(frame.maxY, Screens.externalLeft.visibleFrame.maxY - 24)
    }

    func testPanelAlreadyOnTargetKeepsPosition() {
        let current = CGRect(x: 200, y: 150, width: 420, height: 500)
        let frame = PanelPlacement.frame(current: current, defaultSize: defaultSize, minSize: minSize, target: Screens.builtIn)
        XCTAssertEqual(frame, current)
    }

    func testPanelPartlyOutsideVisibleFrameIsClampedIn() {
        let pokingAboveMenuBar = CGRect(x: 1100, y: 600, width: 400, height: 560)
        let frame = PanelPlacement.frame(current: pokingAboveMenuBar, defaultSize: defaultSize, minSize: minSize, target: Screens.builtIn)
        XCTAssertEqual(frame, CGRect(x: 1040, y: 315, width: 400, height: 560))
        XCTAssertTrue(Screens.builtIn.visibleFrame.contains(frame))
    }

    func testOversizedPanelShrinksToVisibleFrameButNotBelowMinSize() {
        let huge = CGRect(x: 0, y: 0, width: 3000, height: 2000)
        let frame = PanelPlacement.frame(current: huge, defaultSize: defaultSize, minSize: minSize, target: Screens.builtIn)
        XCTAssertEqual(frame, Screens.builtIn.visibleFrame)

        let tiny = PanelScreen(frame: CGRect(x: 0, y: 0, width: 300, height: 300), visibleFrame: CGRect(x: 0, y: 0, width: 300, height: 280))
        let clamped = PanelPlacement.frame(current: nil, defaultSize: defaultSize, minSize: minSize, target: tiny)
        XCTAssertEqual(clamped.size, minSize)
        XCTAssertEqual(clamped.minX, 0, "放不下時左緣對齊可視範圍")
        XCTAssertEqual(clamped.maxY, 280, "放不下時頂端對齊可視範圍，標題列不跑出去")
    }
}
