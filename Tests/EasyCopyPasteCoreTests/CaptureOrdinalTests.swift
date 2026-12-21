import Foundation
import XCTest
@testable import EasyCopyPasteCore

final class CaptureOrdinalTests: XCTestCase {
    func testEmptyAndSingle() throws {
        XCTAssertTrue(CaptureOrdinal.numbers(oldestFirst: []).isEmpty)

        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let only = try store.add(imageData: Fixtures.pngData(), source: .region).record
        XCTAssertEqual(CaptureOrdinal.numbers(newestFirst: store.newestFirst), [only.id: 1])
    }

    func testBatchNumbersOldestFirstFromOne() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let added = try (1...3).map { try store.add(imageData: Fixtures.pngData(UInt8($0)), source: .fullScreen).record }

        let numbers = CaptureOrdinal.numbers(newestFirst: Array(store.pendingBatch.reversed()))
        XCTAssertEqual(numbers, [added[0].id: 1, added[1].id: 2, added[2].id: 3], "#1 是最早拍的那張")
    }

    func testHistoryCountsArchivedAndBatchWhileBatchCountsOnlyPending() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let archived = try (1...2).map { try store.add(imageData: Fixtures.pngData(UInt8($0)), source: .window).record }
        _ = try store.archivePendingBatch()
        let pending = try (3...4).map { try store.add(imageData: Fixtures.pngData(UInt8($0)), source: .region).record }

        let history = CaptureOrdinal.numbers(newestFirst: store.newestFirst)
        XCTAssertEqual(history, [archived[0].id: 1, archived[1].id: 2, pending[0].id: 3, pending[1].id: 4])

        let batch = CaptureOrdinal.numbers(oldestFirst: store.pendingBatch)
        XCTAssertEqual(batch, [pending[0].id: 1, pending[1].id: 2])
    }

    func testDeletingMiddleRenumbersWithoutGaps() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let added = try (1...4).map { try store.add(imageData: Fixtures.pngData(UInt8($0)), source: .fullScreen).record }
        _ = try store.delete(ids: [added[1].id])

        let numbers = CaptureOrdinal.numbers(oldestFirst: store.records)
        XCTAssertEqual(numbers, [added[0].id: 1, added[2].id: 2, added[3].id: 3])
        XCTAssertEqual(CaptureOrdinal.numbers(oldestFirst: store.pendingBatch), numbers)
    }
}
