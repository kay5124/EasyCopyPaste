import CoreGraphics
import Foundation
import XCTest
@testable import EasyCopyPasteCore

final class CaptureStoreReplaceTests: XCTestCase {
    func testReplaceOverwritesFileAndKeepsIdentityOrderAndBatch() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let first = try store.add(imageData: Fixtures.pngData(1), source: .window).record
        let second = try store.add(imageData: Fixtures.pngData(2), source: .region).record
        try store.archivePendingBatch()
        let third = try store.add(imageData: Fixtures.pngData(3), source: .fullScreen).record
        var notifications = 0
        store.onChange = { notifications += 1 }

        let replaced = try store.replaceImageData(Fixtures.pngData(9), for: second.id)

        XCTAssertEqual(replaced, second, "同一筆紀錄：id、檔名、時間、來源都不變")
        XCTAssertEqual(try Data(contentsOf: store.fileURL(for: second)), Fixtures.pngData(9))
        XCTAssertEqual(try Data(contentsOf: store.fileURL(for: first)), Fixtures.pngData(1), "其他截圖不受影響")
        XCTAssertEqual(store.records.map(\.id), [first.id, second.id, third.id], "順序不跑位，#N 編號維持")
        XCTAssertEqual(store.pendingBatch.map(\.id), [third.id], "批次歸屬不變")
        XCTAssertEqual(notifications, 1, "覆寫後通知畫面刷新縮圖")
        XCTAssertEqual(CaptureOrdinal.numbers(oldestFirst: store.records)[second.id], 2)

        let reloaded = try Fixtures.makeStore(in: directory)
        XCTAssertEqual(reloaded.records.map(\.id), [first.id, second.id, third.id], "重新載入後索引一致")
    }

    func testReplaceRejectsEmptyDataWithoutTouchingFile() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let record = try store.add(imageData: Fixtures.pngData(1), source: .window).record
        var notifications = 0
        store.onChange = { notifications += 1 }

        XCTAssertThrowsError(try store.replaceImageData(Data(), for: record.id)) { error in
            XCTAssertEqual(error as? CaptureStoreError, .emptyCapture)
        }
        XCTAssertEqual(try Data(contentsOf: store.fileURL(for: record)), Fixtures.pngData(1), "空資料不覆寫原檔")
        XCTAssertEqual(notifications, 0)
    }

    func testReplaceUnknownRecordThrowsAndWritesNothing() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let record = try store.add(imageData: Fixtures.pngData(1), source: .window).record
        try store.delete(ids: [record.id])

        XCTAssertThrowsError(try store.replaceImageData(Fixtures.pngData(2), for: record.id)) { error in
            XCTAssertEqual(error as? CaptureStoreError, .recordNotFound)
        }
        XCTAssertFalse(Fixtures.fileExists(store.fileURL(for: record)), "已刪除的截圖不會被寫回")
        XCTAssertTrue(store.records.isEmpty)
    }
}

final class EditorWindowPlacementTests: XCTestCase {
    private let defaultSize = CGSize(width: 960, height: 680)
    private let minSize = CGSize(width: 720, height: 520)

    func testCentersDefaultSizeOnLargeExternalScreen() {
        let external = PanelScreen(frame: CGRect(x: -1920, y: -180, width: 1920, height: 1080),
                                   visibleFrame: CGRect(x: -1920, y: -180, width: 1920, height: 1055))
        let frame = PanelPlacement.centeredFrame(defaultSize: defaultSize, minSize: minSize, target: external)
        XCTAssertEqual(frame.size, defaultSize)
        XCTAssertEqual(frame.midX, external.visibleFrame.midX, accuracy: 1)
        XCTAssertEqual(frame.midY, external.visibleFrame.midY, accuracy: 1)
        XCTAssertTrue(external.visibleFrame.contains(frame))
    }

    func testShrinksProportionallyOnSmallScreenButNotBelowMinSize() {
        let small = PanelScreen(frame: CGRect(x: 0, y: 0, width: 1024, height: 640),
                                visibleFrame: CGRect(x: 0, y: 0, width: 1024, height: 615))
        let frame = PanelPlacement.centeredFrame(defaultSize: defaultSize, minSize: minSize, target: small)
        XCTAssertLessThan(frame.height, defaultSize.height)
        XCTAssertGreaterThanOrEqual(frame.width, minSize.width)
        XCTAssertGreaterThanOrEqual(frame.height, minSize.height)
        XCTAssertTrue(small.visibleFrame.contains(frame), "不超出螢幕可視範圍")
    }

    func testScreenSmallerThanMinSizeUsesWholeVisibleFrame() {
        let tiny = PanelScreen(frame: CGRect(x: 0, y: 0, width: 640, height: 480),
                               visibleFrame: CGRect(x: 0, y: 0, width: 640, height: 455))
        let frame = PanelPlacement.centeredFrame(defaultSize: defaultSize, minSize: minSize, target: tiny)
        XCTAssertEqual(frame, tiny.visibleFrame)
    }
}
