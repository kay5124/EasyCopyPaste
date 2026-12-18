import CoreGraphics
import Foundation

public enum DisplayLocator {
    /// 回傳包含 `point` 的螢幕範圍（全域座標、左上為原點，與 `CGDisplayBounds` 相同）；都不包含時回第一個（主螢幕）。
    public static func bounds(containing point: CGPoint, displays: [CGRect]) -> CGRect? {
        displays.first { $0.contains(point) } ?? displays.first
    }
}

public enum PanelDismissPolicy {
    /// 面板顯示中、且點擊落在面板外（座標系需與 `panelFrame` 相同）時收起面板。
    public static func shouldDismiss(click: CGPoint, panelFrame: CGRect, isPanelVisible: Bool) -> Bool {
        isPanelVisible && !panelFrame.contains(click)
    }
}

/// 同一個快捷鍵按住不放時，系統會一直送「按下」事件；只有放開後（或停止重複超過 `repeatWindow`）再按才算新的一次。
public struct HotKeyPressGate {
    public let repeatWindow: TimeInterval
    private var held: [UInt32: Date] = [:]

    public init(repeatWindow: TimeInterval = 0.6) {
        self.repeatWindow = repeatWindow
    }

    public mutating func shouldFire(id: UInt32, at now: Date) -> Bool {
        if let lastSeen = held[id], now.timeIntervalSince(lastSeen) < repeatWindow {
            held[id] = now
            return false
        }
        held[id] = now
        return true
    }

    public mutating func release(id: UInt32) {
        held[id] = nil
    }
}
