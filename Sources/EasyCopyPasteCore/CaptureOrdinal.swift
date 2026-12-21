import Foundation

/// 縮圖上的 `#N`：依拍攝先後（舊→新）從 1 編號，與複製全部、複製所選、多張拖曳的貼上順序一致。
public enum CaptureOrdinal {
    public static func numbers(oldestFirst records: [CaptureRecord]) -> [UUID: Int] {
        Dictionary(uniqueKeysWithValues: records.enumerated().map { ($1.id, $0 + 1) })
    }

    public static func numbers(newestFirst records: [CaptureRecord]) -> [UUID: Int] {
        numbers(oldestFirst: records.reversed())
    }
}
