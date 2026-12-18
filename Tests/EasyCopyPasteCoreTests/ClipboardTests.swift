import Foundation
import XCTest
@testable import EasyCopyPasteCore

final class PasteboardServiceTests: XCTestCase {
    func testSingleFileWritesImageDataAndFileURL() throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appendingPathComponent("one.png")
        try Fixtures.pngData(7).write(to: url)
        let writer = RecordingPasteboard()

        let result = PasteboardService(writer: writer).copy(fileURLs: [url])

        XCTAssertEqual(result, .copied(count: 1))
        XCTAssertEqual(writer.writes, [[PasteboardPayload(fileURL: url, pngData: Fixtures.pngData(7))]])
    }

    func testMultipleFilesWriteFileURLsInGivenOrderWithoutImageData() throws {
        let directory = try TemporaryDirectory()
        let urls = try (1...3).map { index -> URL in
            let url = directory.url.appendingPathComponent("\(index).png")
            try Fixtures.pngData(UInt8(index)).write(to: url)
            return url
        }
        let writer = RecordingPasteboard()

        XCTAssertEqual(PasteboardService(writer: writer).copy(fileURLs: urls), .copied(count: 3))
        XCTAssertEqual(writer.writes.first?.map(\.fileURL), urls)
        XCTAssertEqual(writer.writes.first?.compactMap(\.pngData), [])
    }

    func testMissingFilesAreSkippedAndEmptyMeansNothingToCopy() throws {
        let directory = try TemporaryDirectory()
        let writer = RecordingPasteboard()
        let service = PasteboardService(writer: writer)

        XCTAssertEqual(service.copy(fileURLs: [directory.url.appendingPathComponent("gone.png")]), .nothingToCopy)
        XCTAssertEqual(service.copy(fileURLs: []), .nothingToCopy)
        XCTAssertTrue(writer.writes.isEmpty)
    }
}

final class ClipboardActionsTests: XCTestCase {
    private func makeSubject() throws -> (CaptureStore, RecordingPasteboard, ClipboardActions, TemporaryDirectory) {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let writer = RecordingPasteboard()
        let actions = ClipboardActions(store: store, pasteboard: PasteboardService(writer: writer))
        return (store, writer, actions, directory)
    }

    func testCopyLatestWritesNewestWithImageData() throws {
        let (store, writer, actions, _) = try makeSubject()
        try store.add(imageData: Fixtures.pngData(1), source: .fullScreen)
        let latest = try store.add(imageData: Fixtures.pngData(2), source: .region).record

        XCTAssertEqual(actions.copyLatest(), .copiedLatest)
        XCTAssertEqual(writer.writes.last, [PasteboardPayload(fileURL: store.fileURL(for: latest), pngData: Fixtures.pngData(2))])
        XCTAssertEqual(store.pendingCount, 2, "複製最新一張不動本次批次")
        XCTAssertEqual(ClipboardActionOutcome.copiedLatest.message, "已複製最新截圖，按 ⌘V 貼上")
    }

    func testCopyLatestOnEmptyHistory() throws {
        let (_, writer, actions, _) = try makeSubject()
        XCTAssertEqual(actions.copyLatest(), .emptyHistory)
        XCTAssertTrue(writer.writes.isEmpty)
    }

    func testCopyBatchWritesOldestToNewestThenArchives() throws {
        let (store, writer, actions, _) = try makeSubject()
        let archived = try store.add(imageData: Fixtures.pngData(0), source: .fullScreen).record
        try store.archivePendingBatch()
        let batch = try (1...3).map { try store.add(imageData: Fixtures.pngData(UInt8($0)), source: .window).record }

        let outcome = actions.copyPendingBatchAndArchive()

        XCTAssertEqual(outcome, .copiedBatch(count: 3))
        XCTAssertEqual(outcome.message, "已複製 3 張並歸檔，按 ⌘V 貼上")
        XCTAssertEqual(writer.writes.last?.map(\.fileURL), batch.map(store.fileURL(for:)))
        XCTAssertTrue(store.pendingBatch.isEmpty)
        XCTAssertEqual(store.records.map(\.id), [archived.id] + batch.map(\.id), "歸檔後歷史完整保留")
    }

    func testCopyBatchWithSingleItemIncludesImageData() throws {
        let (store, writer, actions, _) = try makeSubject()
        let only = try store.add(imageData: Fixtures.pngData(9), source: .region).record

        XCTAssertEqual(actions.copyPendingBatchAndArchive(), .copiedBatch(count: 1))
        XCTAssertEqual(writer.writes.last, [PasteboardPayload(fileURL: store.fileURL(for: only), pngData: Fixtures.pngData(9))])
    }

    func testCopyEmptyBatchDoesNotTouchPasteboard() throws {
        let (store, writer, actions, _) = try makeSubject()
        try store.add(imageData: Fixtures.pngData(), source: .fullScreen)
        try store.archivePendingBatch()

        let outcome = actions.copyPendingBatchAndArchive()

        XCTAssertEqual(outcome, .emptyBatch)
        XCTAssertEqual(outcome.message, "本次批次無新截圖")
        XCTAssertTrue(writer.writes.isEmpty)
    }

    func testPasteboardFailureKeepsBatch() throws {
        let (store, writer, actions, _) = try makeSubject()
        try store.add(imageData: Fixtures.pngData(), source: .fullScreen)
        writer.shouldSucceed = false

        XCTAssertEqual(actions.copyPendingBatchAndArchive(), .pasteboardFailed)
        XCTAssertEqual(store.pendingCount, 1, "寫剪貼簿失敗不能歸檔")
    }

    func testBatchSkipsExternallyDeletedFiles() throws {
        let (store, writer, actions, _) = try makeSubject()
        let gone = try store.add(imageData: Fixtures.pngData(1), source: .fullScreen).record
        let kept = try store.add(imageData: Fixtures.pngData(2), source: .fullScreen).record
        try FileManager.default.removeItem(at: store.fileURL(for: gone))

        XCTAssertEqual(actions.copyPendingBatchAndArchive(), .copiedBatch(count: 1))
        XCTAssertEqual(writer.writes.last?.map(\.fileURL), [store.fileURL(for: kept)])
        XCTAssertEqual(store.records.map(\.id), [kept.id])
    }

    func testCopySelectionUsesHistoryOrderAndKeepsBatch() throws {
        let (store, writer, actions, _) = try makeSubject()
        let records = try (1...3).map { try store.add(imageData: Fixtures.pngData(UInt8($0)), source: .region).record }

        let outcome = actions.copySelection([records[2].id, records[0].id])

        XCTAssertEqual(outcome, .copiedSelection(count: 2))
        XCTAssertEqual(writer.writes.last?.map(\.fileURL), [records[0], records[2]].map(store.fileURL(for:)))
        XCTAssertEqual(store.pendingCount, 3)
        XCTAssertEqual(actions.copySelection([]), .emptySelection)
    }
}
