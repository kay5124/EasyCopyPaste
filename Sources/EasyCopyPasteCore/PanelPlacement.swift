import CoreGraphics
import Foundation

/// 螢幕的 Cocoa 座標描述（全域座標、左下原點，與 `NSScreen.frame` 相同）。
public struct PanelScreen: Equatable, Sendable {
    public let frame: CGRect
    public let visibleFrame: CGRect

    public init(frame: CGRect, visibleFrame: CGRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// 縮圖面板要開在哪顆螢幕：使用者指定（點的那條選單列）→ 前景視窗交集最大 → 主螢幕 → 滑鼠所在 → 第一顆。
public enum PanelScreenSelector {
    public static func targetIndex(
        screens: [PanelScreen],
        preferredIndex: Int? = nil,
        frontWindowFrame: CGRect? = nil,
        mainIndex: Int? = nil,
        mouse: CGPoint? = nil
    ) -> Int? {
        guard !screens.isEmpty else { return nil }
        if let preferredIndex, screens.indices.contains(preferredIndex) {
            return preferredIndex
        }
        if let frontWindowFrame, let index = indexOfLargestIntersection(with: frontWindowFrame, screens: screens) {
            return index
        }
        if let mainIndex, screens.indices.contains(mainIndex) {
            return mainIndex
        }
        if let mouse, let index = screens.firstIndex(where: { $0.frame.contains(mouse) }) {
            return index
        }
        return 0
    }

    public static func indexOfLargestIntersection(with rect: CGRect, screens: [PanelScreen]) -> Int? {
        var best: (index: Int, area: CGFloat)?
        for (index, screen) in screens.enumerated() {
            let overlap = screen.frame.intersection(rect)
            guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { continue }
            let area = overlap.width * overlap.height
            if area > (best?.area ?? 0) {
                best = (index, area)
            }
        }
        return best?.index
    }

    /// `CGWindowList` 是左上原點；`primaryScreenHeight` 是 Cocoa 原點 (0,0) 那顆主螢幕的高度。
    public static func cocoaRect(fromCoreGraphics rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}

public enum PanelPlacement {
    public static let edgeMargin: CGFloat = 24

    /// `current` 為 `nil` 代表首次開啟。面板中心已在目標螢幕就保留位置，否則移到目標螢幕右上角；一律 clamp 進可視範圍且不小於 `minSize`。
    public static func frame(
        current: CGRect?,
        defaultSize: CGSize,
        minSize: CGSize,
        target: PanelScreen
    ) -> CGRect {
        let visible = target.visibleFrame
        let requested = current?.size ?? defaultSize
        let size = CGSize(
            width: max(minSize.width, min(requested.width, visible.width)),
            height: max(minSize.height, min(requested.height, visible.height))
        )

        let origin: CGPoint
        if let current, target.frame.contains(CGPoint(x: current.midX, y: current.midY)) {
            origin = CGPoint(x: current.minX, y: current.maxY - size.height)
        } else {
            origin = CGPoint(x: visible.maxX - size.width - edgeMargin, y: visible.maxY - size.height - edgeMargin)
        }
        return CGRect(origin: clampKeepingTopLeftVisible(origin, size: size, into: visible), size: size)
    }

    private static func clampKeepingTopLeftVisible(_ origin: CGPoint, size: CGSize, into visible: CGRect) -> CGPoint {
        let x = min(max(origin.x, visible.minX), max(visible.minX, visible.maxX - size.width))
        let y = max(min(origin.y, visible.maxY - size.height), min(visible.minY, visible.maxY - size.height))
        return CGPoint(x: x, y: y)
    }
}
