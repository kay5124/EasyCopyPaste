import Foundation

public enum ClipboardActionOutcome: Equatable {
    case copiedLatest
    case copiedBatch(count: Int)
    case copiedSelection(count: Int)
    case emptyHistory
    case emptyBatch
    case emptySelection
    case pasteboardFailed
    case persistFailed(count: Int)

    public var message: String {
        switch self {
        case .copiedLatest: return "已複製最新截圖，按 ⌘V 貼上"
        case .copiedBatch(let count): return "已複製 \(count) 張並歸檔，按 ⌘V 貼上"
        case .copiedSelection(let count): return "已複製 \(count) 張，按 ⌘V 貼上"
        case .emptyHistory: return "還沒有截圖"
        case .emptyBatch: return "本次批次無新截圖"
        case .emptySelection: return "沒有選取任何截圖"
        case .pasteboardFailed: return "寫入剪貼簿失敗，請再試一次"
        case .persistFailed(let count): return "已複製 \(count) 張，但歸檔寫入失敗"
        }
    }

    public var isSuccess: Bool {
        switch self {
        case .copiedLatest, .copiedBatch, .copiedSelection, .persistFailed: return true
        default: return false
        }
    }
}

/// 只寫剪貼簿，不模擬 ⌘V；貼上由使用者自己按。
public final class ClipboardActions {
    private let store: CaptureStore
    private let pasteboard: PasteboardService

    public init(store: CaptureStore, pasteboard: PasteboardService) {
        self.store = store
        self.pasteboard = pasteboard
    }

    public func copyLatest() -> ClipboardActionOutcome {
        _ = try? store.pruneMissingFiles()
        guard let latest = store.latest else { return .emptyHistory }
        switch pasteboard.copy(fileURLs: [store.fileURL(for: latest)]) {
        case .copied: return .copiedLatest
        case .nothingToCopy: return .emptyHistory
        case .failed: return .pasteboardFailed
        }
    }

    /// 依舊→新寫入本次批次所有截圖，成功後自動歸檔（紀錄仍留在歷史）。
    public func copyPendingBatchAndArchive() -> ClipboardActionOutcome {
        _ = try? store.pruneMissingFiles()
        let batch = store.pendingBatch
        guard !batch.isEmpty else { return .emptyBatch }
        switch pasteboard.copy(fileURLs: batch.map(store.fileURL(for:))) {
        case .copied(let count):
            do {
                try store.archivePendingBatch()
                return .copiedBatch(count: count)
            } catch {
                return .persistFailed(count: count)
            }
        case .nothingToCopy: return .emptyBatch
        case .failed: return .pasteboardFailed
        }
    }

    /// 複製勾選的截圖（舊→新），不動本次批次。
    public func copySelection(_ ids: Set<UUID>) -> ClipboardActionOutcome {
        let selected = store.records(withIDs: ids)
        guard !selected.isEmpty else { return .emptySelection }
        switch pasteboard.copy(fileURLs: selected.map(store.fileURL(for:))) {
        case .copied(let count): return .copiedSelection(count: count)
        case .nothingToCopy: return .emptySelection
        case .failed: return .pasteboardFailed
        }
    }
}
