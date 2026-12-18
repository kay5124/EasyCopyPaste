import Foundation

/// 寫進剪貼簿的一個項目：一定有本機 PNG 的 fileURL；只有單張時才附 PNG 圖片資料。
public struct PasteboardPayload: Equatable {
    public let fileURL: URL
    public let pngData: Data?

    public init(fileURL: URL, pngData: Data?) {
        self.fileURL = fileURL
        self.pngData = pngData
    }
}

public protocol PasteboardWriting: AnyObject {
    /// 清空剪貼簿後依序寫入；回傳是否成功。
    func write(_ payloads: [PasteboardPayload]) -> Bool
}

public enum PasteboardCopyResult: Equatable {
    case copied(count: Int)
    case nothingToCopy
    case failed
}

public final class PasteboardService {
    private let writer: PasteboardWriting
    private let fileSystem: FileSystem

    public init(writer: PasteboardWriting, fileSystem: FileSystem = LocalFileSystem()) {
        self.writer = writer
        self.fileSystem = fileSystem
    }

    /// 規則：單張 → 一個項目同時含 PNG 資料與 fileURL；多張 → 依 `fileURLs` 傳入順序（呼叫端給舊→新）各一個 fileURL 項目。
    public func makePayloads(for fileURLs: [URL]) -> [PasteboardPayload] {
        let existing = fileURLs.filter { fileSystem.fileExists(at: $0) }
        if existing.count == 1, let url = existing.first {
            return [PasteboardPayload(fileURL: url, pngData: try? fileSystem.readData(at: url))]
        }
        return existing.map { PasteboardPayload(fileURL: $0, pngData: nil) }
    }

    @discardableResult
    public func copy(fileURLs: [URL]) -> PasteboardCopyResult {
        let payloads = makePayloads(for: fileURLs)
        guard !payloads.isEmpty else { return .nothingToCopy }
        return writer.write(payloads) ? .copied(count: payloads.count) : .failed
    }
}
