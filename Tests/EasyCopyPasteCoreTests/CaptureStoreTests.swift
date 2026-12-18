import Foundation
import XCTest
@testable import EasyCopyPasteCore

final class CaptureStoreRetentionTests: XCTestCase {
    func testExceedingLimitOfThreeEvictsOldestAndDeletesFile() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory, limit: 3)
        var added: [CaptureRecord] = []
        var evicted: [CaptureRecord] = []
        for marker in 1...5 {
            let result = try store.add(imageData: Fixtures.pngData(UInt8(marker)), source: .fullScreen)
            added.append(result.record)
            evicted += result.evicted
        }

        XCTAssertEqual(evicted.map(\.id), added.prefix(2).map(\.id))
        XCTAssertEqual(store.records.map(\.id), added.suffix(3).map(\.id))
        XCTAssertEqual(store.pendingBatch.map(\.id), added.suffix(3).map(\.id))
        for record in added.prefix(2) {
            XCTAssertFalse(Fixtures.fileExists(store.fileURL(for: record)), "被淘汰的實體檔要一起刪除")
        }
        for record in added.suffix(3) {
            XCTAssertTrue(Fixtures.fileExists(store.fileURL(for: record)))
        }
    }

    func testSettingsRangeIsFiveToTwoHundredAndStoreNeverBelowOne() throws {
        XCTAssertEqual(RetentionPolicy.clamp(1), 5)
        XCTAssertEqual(RetentionPolicy.clamp(999), 200)
        XCTAssertEqual(RetentionPolicy.clamp(42), 42)

        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        try store.setRetentionLimit(0)
        XCTAssertEqual(store.retentionLimit, 1)
    }

    func testAddingBeyondLimitKeepsNewestNAndEvictsFromBatch() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory, limit: 5)
        var added: [CaptureRecord] = []
        for marker in 1...7 {
            let result = try store.add(imageData: Fixtures.pngData(UInt8(marker)), source: .region)
            added.append(result.record)
            if marker == 6 {
                XCTAssertEqual(result.evicted.map(\.id), [added[0].id])
            }
        }

        XCTAssertEqual(store.records.map(\.id), added.suffix(5).map(\.id))
        XCTAssertEqual(store.pendingBatch.map(\.id), added.suffix(5).map(\.id), "被淘汰的紀錄也要從本次批次移除")
        for record in added.prefix(2) {
            XCTAssertFalse(Fixtures.fileExists(store.fileURL(for: record)))
        }
    }

    func testDefaultLimitOfTwentyKeepsLatestTwenty() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        XCTAssertEqual(store.retentionLimit, 20)
        var added: [CaptureRecord] = []
        for marker in 0..<25 {
            added.append(try store.add(imageData: Fixtures.pngData(UInt8(marker)), source: .window).record)
        }

        XCTAssertEqual(store.records.count, 20)
        XCTAssertEqual(store.records.map(\.id), added.suffix(20).map(\.id))
        let files = try FileManager.default.contentsOfDirectory(atPath: store.capturesDirectory.path)
        XCTAssertEqual(files.count, 20, "磁碟上只留最新 20 個 PNG")
    }

    func testLoweringLimitTrimsImmediatelyAndPersists() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory, limit: 20)
        for marker in 0..<20 {
            try store.add(imageData: Fixtures.pngData(UInt8(marker)), source: .fullScreen)
        }
        let newest = store.records.suffix(5).map(\.id)
        let evicted = try store.setRetentionLimit(5)

        XCTAssertEqual(evicted.count, 15)
        XCTAssertEqual(store.records.map(\.id), newest)

        let reloaded = CaptureStore(rootDirectory: directory.url, retentionLimit: 20)
        try reloaded.load()
        XCTAssertEqual(reloaded.records.map(\.id), newest, "裁切結果要寫回 index.json")
    }
}

final class CaptureStoreBatchTests: XCTestCase {
    func testNewCaptureJoinsPendingBatchInOrder() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let first = try store.add(imageData: Fixtures.pngData(1), source: .fullScreen).record
        let second = try store.add(imageData: Fixtures.pngData(2), source: .window).record

        XCTAssertEqual(store.pendingBatch.map(\.id), [first.id, second.id])
        XCTAssertEqual(store.latest?.id, second.id)
        XCTAssertTrue(store.isInPendingBatch(first.id))
    }

    func testArchiveClearsBatchButKeepsHistory() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let first = try store.add(imageData: Fixtures.pngData(1), source: .fullScreen).record
        let second = try store.add(imageData: Fixtures.pngData(2), source: .region).record

        let archived = try store.archivePendingBatch()

        XCTAssertEqual(archived.map(\.id), [first.id, second.id])
        XCTAssertTrue(store.pendingBatch.isEmpty)
        XCTAssertEqual(store.records.map(\.id), [first.id, second.id])
        XCTAssertTrue(Fixtures.fileExists(store.fileURL(for: first)))

        let third = try store.add(imageData: Fixtures.pngData(3), source: .window).record
        XCTAssertEqual(store.pendingBatch.map(\.id), [third.id], "歸檔後的新截圖開始新的批次")
    }

    func testEmptyCaptureIsRejectedAndLeavesNoFile() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)

        let cancelled = store.makePendingCapture(source: .region)
        XCTAssertThrowsError(try store.commit(cancelled)) { error in
            XCTAssertEqual(error as? CaptureStoreError, .emptyCapture)
        }

        let zeroByte = store.makePendingCapture(source: .region)
        FileManager.default.createFile(atPath: zeroByte.fileURL.path, contents: Data())
        XCTAssertThrowsError(try store.commit(zeroByte))
        XCTAssertFalse(Fixtures.fileExists(zeroByte.fileURL), "按 Esc 取消留下的空檔要清掉")
        XCTAssertTrue(store.records.isEmpty)
        XCTAssertTrue(store.pendingBatch.isEmpty)
    }
}

final class CaptureStoreDeletionTests: XCTestCase {
    func testSingleDeleteRemovesFileAndBatchMembership() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let first = try store.add(imageData: Fixtures.pngData(1), source: .fullScreen).record
        let second = try store.add(imageData: Fixtures.pngData(2), source: .fullScreen).record

        let removed = try store.delete(ids: [first.id])

        XCTAssertEqual(removed.map(\.id), [first.id])
        XCTAssertEqual(store.records.map(\.id), [second.id])
        XCTAssertEqual(store.pendingBatch.map(\.id), [second.id])
        XCTAssertFalse(Fixtures.fileExists(store.fileURL(for: first)))
    }

    func testMultiDeleteRemovesAllSelected() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let records = try (1...4).map { try store.add(imageData: Fixtures.pngData(UInt8($0)), source: .region).record }

        try store.delete(ids: [records[0].id, records[2].id, UUID()])

        XCTAssertEqual(store.records.map(\.id), [records[1].id, records[3].id])
        XCTAssertEqual(store.pendingBatch.map(\.id), [records[1].id, records[3].id])
        XCTAssertFalse(Fixtures.fileExists(store.fileURL(for: records[0])))
        XCTAssertFalse(Fixtures.fileExists(store.fileURL(for: records[2])))
        XCTAssertTrue(Fixtures.fileExists(store.fileURL(for: records[1])))
    }

    func testClearAllRemovesEverythingAndPersists() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let records = try (1...3).map { try store.add(imageData: Fixtures.pngData(UInt8($0)), source: .window).record }

        try store.clearAll()

        XCTAssertTrue(store.records.isEmpty)
        XCTAssertTrue(store.pendingBatch.isEmpty)
        for record in records {
            XCTAssertFalse(Fixtures.fileExists(store.fileURL(for: record)))
        }
        let reloaded = CaptureStore(rootDirectory: directory.url)
        try reloaded.load()
        XCTAssertTrue(reloaded.records.isEmpty)
    }
}

final class CaptureStorePersistenceTests: XCTestCase {
    func testIndexRoundTripPreservesRecordsAndBatch() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let first = try store.add(imageData: Fixtures.pngData(1), source: .fullScreen).record
        try store.archivePendingBatch()
        let second = try store.add(imageData: Fixtures.pngData(2), source: .window).record
        let third = try store.add(imageData: Fixtures.pngData(3), source: .region).record

        XCTAssertTrue(Fixtures.fileExists(store.indexURL))
        let reloaded = CaptureStore(rootDirectory: directory.url)
        let report = try reloaded.load()

        XCTAssertEqual(report, CaptureLoadReport())
        XCTAssertEqual(reloaded.records, [first, second, third])
        XCTAssertEqual(reloaded.pendingBatch.map(\.id), [second.id, third.id])
        XCTAssertEqual(reloaded.records.map(\.source), [.fullScreen, .window, .region])
    }

    func testLoadSelfHealsWhenFilesWereDeletedExternally() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let first = try store.add(imageData: Fixtures.pngData(1), source: .fullScreen).record
        let second = try store.add(imageData: Fixtures.pngData(2), source: .fullScreen).record
        try FileManager.default.removeItem(at: store.fileURL(for: first))

        let reloaded = CaptureStore(rootDirectory: directory.url)
        let report = try reloaded.load()

        XCTAssertEqual(report.removedMissing.map(\.id), [first.id])
        XCTAssertEqual(reloaded.records.map(\.id), [second.id])
        XCTAssertEqual(reloaded.pendingBatch.map(\.id), [second.id])

        let again = CaptureStore(rootDirectory: directory.url)
        XCTAssertEqual(try again.load(), CaptureLoadReport(), "自我清理的結果要寫回 index.json")
    }

    func testPruneMissingFilesAtRuntime() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        let first = try store.add(imageData: Fixtures.pngData(1), source: .fullScreen).record
        try FileManager.default.removeItem(at: store.fileURL(for: first))

        XCTAssertEqual(try store.pruneMissingFiles().map(\.id), [first.id])
        XCTAssertTrue(store.records.isEmpty)
        XCTAssertTrue(store.pendingBatch.isEmpty)
    }

    func testCorruptIndexStartsEmptyWithoutOverwriting() throws {
        let directory = try TemporaryDirectory()
        let store = CaptureStore(rootDirectory: directory.url)
        try FileManager.default.createDirectory(at: directory.url, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.indexURL)

        let report = try store.load()

        XCTAssertTrue(report.indexWasCorrupt)
        XCTAssertTrue(store.records.isEmpty)
        XCTAssertEqual(try Data(contentsOf: store.indexURL), Data("not json".utf8))
    }

    func testOnChangeFiresForMutations() throws {
        let directory = try TemporaryDirectory()
        let store = try Fixtures.makeStore(in: directory)
        var calls = 0
        store.onChange = { calls += 1 }
        let record = try store.add(imageData: Fixtures.pngData(), source: .fullScreen).record
        try store.archivePendingBatch()
        try store.delete(ids: [record.id])
        XCTAssertEqual(calls, 3)
    }
}
