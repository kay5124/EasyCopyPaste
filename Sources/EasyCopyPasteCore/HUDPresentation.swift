import CoreGraphics
import Foundation

public struct HUDPresentationGate: Sendable {
    public private(set) var currentToken: UInt64 = 0
    public private(set) var isVisible = false

    public init() {}

    @discardableResult
    public mutating func beginShow() -> UInt64 {
        currentToken &+= 1
        isVisible = true
        return currentToken
    }

    public mutating func hideImmediately() {
        currentToken &+= 1
        isVisible = false
    }

    public func shouldStartFadeOut(for token: UInt64) -> Bool {
        isVisible && token == currentToken
    }

    @discardableResult
    public mutating func completeFadeOut(for token: UInt64) -> Bool {
        guard isVisible, token == currentToken else { return false }
        isVisible = false
        return true
    }
}

/// 螢幕的 Cocoa 座標描述（左下原點，與 `DisplayLocator` 的 CG 左上原點不同）。
public struct HUDScreenMetrics: Equatable, Sendable {
    public let frame: CGRect
    public let visibleFrame: CGRect

    public init(frame: CGRect, visibleFrame: CGRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

public enum HUDPlacement {
    public static let topMargin: CGFloat = 28

    public static func origin(
        for size: CGSize,
        mouse: CGPoint,
        screens: [HUDScreenMetrics],
        fallbackVisibleFrame: CGRect? = nil
    ) -> CGPoint? {
        let targetVisibleFrame = screens.first { $0.frame.contains(mouse) }?.visibleFrame
            ?? fallbackVisibleFrame
            ?? screens.first?.visibleFrame
        guard let visible = targetVisibleFrame else { return nil }

        let idealX = visible.midX - size.width / 2
        let maxX = max(visible.minX, visible.maxX - size.width)
        let clampedX = min(max(idealX, visible.minX), maxX)

        let idealY = visible.maxY - size.height - topMargin
        let clampedY = max(visible.minY, idealY)

        return CGPoint(x: clampedX, y: clampedY)
    }
}
