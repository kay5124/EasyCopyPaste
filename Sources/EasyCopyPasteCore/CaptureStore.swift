import Foundation

public enum CaptureStoreError: Error, Equatable {
    case emptyCapture
    case recordNotFound
}

public struct PendingCapture: Equatable {
    public let id: UUID
    public let fileName: String
    public let fileURL: URL
    public let createdAt: Date
    public let source: CaptureSource
}

public struct CaptureAddResult: Equatable {
    public let record: CaptureRecord
    public let evicted: [CaptureRecord]
}

public struct CaptureLoadReport: Equatable {
    public var removedMissing: [CaptureRecord] = []
    public var evicted: [CaptureRecord] = []
    public var indexWasCorrupt = false
}

/// 截圖歷史與「本次批次」的唯一來源。`records` 一律舊→新排序；
/// 每次異動都同步寫回 `index.json`，並刪掉被移除紀錄的 PNG 實體檔。
public final class CaptureStore {
    public let rootDirectory: URL
    public var capturesDirectory: URL { rootDirectory.appendingPathComponent("captures", isDirectory: true) }
    public var indexURL: URL { rootDirectory.appendingPathComponent("index.json") }

    public private(set) var records: [CaptureRecord] = []
    public private(set) var retentionLimit: Int
    public var onChange: (() -> Void)?

    private var pendingIDs: [UUID] = []
    private let fileSystem: FileSystem
    private let now: () -> Date
    private let makeID: () -> UUID

    private static let fileNameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss-SSS"
        return formatter
    }()

    public init(
        rootDirectory: URL,
        fileSystem: FileSystem = LocalFileSystem(),
        retentionLimit: Int = RetentionPolicy.defaultLimit,
        now: @escaping () -> Date = Date.init,
        makeID: @escaping () -> UUID = UUID.init
    ) {
        self.rootDirectory = rootDirectory
        self.fileSystem = fileSystem
        self.retentionLimit = max(1, retentionLimit)
        self.now = now
        self.makeID = makeID
    }

    public static var defaultRootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("EasyCopyPaste", isDirectory: true)
    }

    // MARK: - 查詢

    public var latest: CaptureRecord? { records.last }

    public var newestFirst: [CaptureRecord] { records.reversed() }

    public var pendingBatch: [CaptureRecord] {
        let pending = Set(pendingIDs)
        return records.filter { pending.contains($0.id) }
    }

    public var pendingCount: Int { pendingIDs.count }

    public func isInPendingBatch(_ id: UUID) -> Bool {
        pendingIDs.contains(id)
    }

    public func fileURL(for record: CaptureRecord) -> URL {
        capturesDirectory.appendingPathComponent(record.fileName)
    }

    /// 依歷史順序（舊→新）取回指定紀錄，忽略不存在的 id。
    public func records(withIDs ids: Set<UUID>) -> [CaptureRecord] {
        records.filter { ids.contains($0.id) }
    }

    // MARK: - 載入

    @discardableResult
    public func load() throws -> CaptureLoadReport {
        try fileSystem.createDirectory(at: capturesDirectory)
        var report = CaptureLoadReport()

        var index = CaptureIndex.empty
        if fileSystem.fileExists(at: indexURL) {
            do {
                let data = try fileSystem.readData(at: indexURL)
                index = try Self.decoder.decode(CaptureIndex.self, from: data)
            } catch {
                report.indexWasCorrupt = true
            }
        }

        records = index.records
        pendingIDs = index.pendingBatch
        report.removedMissing = removeRecordsWithMissingFiles()
        dropDanglingPendingIDs()
        report.evicted = evictOverflow()

        let normalized = CaptureIndex(version: CaptureIndex.currentVersion, records: records, pendingBatch: pendingIDs)
        if !report.indexWasCorrupt && normalized != index {
            try persist()
        }
        notify()
        return report
    }

    // MARK: - 新增

    public func makePendingCapture(source: CaptureSource) -> PendingCapture {
        let id = makeID()
        let createdAt = now()
        let stamp = Self.fileNameFormatter.string(from: createdAt)
        let shortID = id.uuidString.prefix(8).lowercased()
        let fileName = "\(stamp)_\(source.fileTag)_\(shortID).png"
        return PendingCapture(
            id: id,
            fileName: fileName,
            fileURL: capturesDirectory.appendingPathComponent(fileName),
            createdAt: createdAt,
            source: source
        )
    }

    /// 截圖程式寫完檔後呼叫。檔案不存在或為 0 bytes（例如框選時按 Esc）會清掉空檔並丟 `.emptyCapture`，不新增紀錄。
    @discardableResult
    public func commit(_ pending: PendingCapture) throws -> CaptureAddResult {
        guard let size = fileSystem.fileSize(at: pending.fileURL), size > 0 else {
            try? fileSystem.removeItem(at: pending.fileURL)
            throw CaptureStoreError.emptyCapture
        }
        let record = CaptureRecord(id: pending.id, fileName: pending.fileName, createdAt: pending.createdAt, source: pending.source)
        records.append(record)
        pendingIDs.append(record.id)
        let evicted = evictOverflow()
        try persist()
        notify()
        return CaptureAddResult(record: record, evicted: evicted)
    }

    @discardableResult
    public func add(imageData: Data, source: CaptureSource) throws -> CaptureAddResult {
        try fileSystem.createDirectory(at: capturesDirectory)
        let pending = makePendingCapture(source: source)
        try fileSystem.writeData(imageData, to: pending.fileURL)
        return try commit(pending)
    }

    /// 編輯後覆寫原 PNG：保留同一筆紀錄（id、檔名、拍攝時間、批次歸屬與 `#N` 順序都不變），`index.json` 不需改寫。
    /// 空資料丟 `.emptyCapture`、找不到紀錄丟 `.recordNotFound`，兩者都不碰磁碟；寫檔走 `FileSystem.writeData`（本機為原子寫入）。
    @discardableResult
    public func replaceImageData(_ imageData: Data, for id: UUID) throws -> CaptureRecord {
        guard !imageData.isEmpty else { throw CaptureStoreError.emptyCapture }
        guard let record = records.first(where: { $0.id == id }) else { throw CaptureStoreError.recordNotFound }
        try fileSystem.createDirectory(at: capturesDirectory)
        try fileSystem.writeData(imageData, to: fileURL(for: record))
        notify()
        return record
    }

    // MARK: - 批次

    /// 把本次批次歸檔：紀錄留在歷史，只是不再屬於批次。回傳歸檔前的批次（舊→新）。
    @discardableResult
    public func archivePendingBatch() throws -> [CaptureRecord] {
        let batch = pendingBatch
        guard !pendingIDs.isEmpty else { return batch }
        pendingIDs.removeAll()
        try persist()
        notify()
        return batch
    }

    // MARK: - 刪除與上限

    @discardableResult
    public func delete(ids: Set<UUID>) throws -> [CaptureRecord] {
        let removed = records.filter { ids.contains($0.id) }
        guard !removed.isEmpty else { return [] }
        remove(removed)
        try persist()
        notify()
        return removed
    }

    @discardableResult
    public func clearAll() throws -> [CaptureRecord] {
        let removed = records
        remove(removed)
        pendingIDs.removeAll()
        try persist()
        notify()
        return removed
    }

    /// Store 只保證上限 ≥ 1；設定頁的 5～200 範圍由 `RetentionPolicy.clamp` 在設定層處理。
    @discardableResult
    public func setRetentionLimit(_ limit: Int) throws -> [CaptureRecord] {
        retentionLimit = max(1, limit)
        let evicted = evictOverflow()
        if !evicted.isEmpty {
            try persist()
        }
        notify()
        return evicted
    }

    /// 磁碟檔被外部刪除時，把對應紀錄與批次一起清掉。
    @discardableResult
    public func pruneMissingFiles() throws -> [CaptureRecord] {
        let removed = removeRecordsWithMissingFiles()
        guard !removed.isEmpty else { return [] }
        dropDanglingPendingIDs()
        try persist()
        notify()
        return removed
    }

    // MARK: - 內部

    private func removeRecordsWithMissingFiles() -> [CaptureRecord] {
        let missing = records.filter { !fileSystem.fileExists(at: fileURL(for: $0)) }
        guard !missing.isEmpty else { return [] }
        let missingIDs = Set(missing.map(\.id))
        records.removeAll { missingIDs.contains($0.id) }
        return missing
    }

    private func dropDanglingPendingIDs() {
        let known = Set(records.map(\.id))
        var seen = Set<UUID>()
        pendingIDs = pendingIDs.filter { known.contains($0) && seen.insert($0).inserted }
    }

    private func evictOverflow() -> [CaptureRecord] {
        let overflow = records.count - retentionLimit
        guard overflow > 0 else { return [] }
        let evicted = Array(records.prefix(overflow))
        remove(evicted)
        return evicted
    }

    private func remove(_ targets: [CaptureRecord]) {
        let ids = Set(targets.map(\.id))
        for record in targets {
            try? fileSystem.removeItem(at: fileURL(for: record))
        }
        records.removeAll { ids.contains($0.id) }
        pendingIDs.removeAll { ids.contains($0) }
    }

    private func persist() throws {
        let index = CaptureIndex(version: CaptureIndex.currentVersion, records: records, pendingBatch: pendingIDs)
        try fileSystem.createDirectory(at: rootDirectory)
        try fileSystem.writeData(try Self.encoder.encode(index), to: indexURL)
    }

    private func notify() {
        onChange?()
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
