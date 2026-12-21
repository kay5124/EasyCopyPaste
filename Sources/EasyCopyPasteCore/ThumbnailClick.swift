import Foundation

/// 縮圖點擊：單擊切換勾選；雙擊時第一下已切換過，第二下切回原狀再開編輯器，勾選狀態不殘留。
public enum ThumbnailClick {
    public enum Action: Equatable {
        case toggleSelection
        case openEditor
    }

    public static func actions(forClickCount count: Int) -> [Action] {
        switch count {
        case 1: return [.toggleSelection]
        case 2: return [.toggleSelection, .openEditor]
        default: return []
        }
    }
}
