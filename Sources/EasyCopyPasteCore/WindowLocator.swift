import CoreGraphics
import Foundation

public struct WindowInfo: Equatable, Sendable {
    public let windowID: UInt32
    public let ownerPID: Int32
    public let ownerName: String
    public let layer: Int
    public let bounds: CGRect
    public let alpha: Double
    public let isOnScreen: Bool

    public init(windowID: UInt32, ownerPID: Int32, ownerName: String, layer: Int, bounds: CGRect, alpha: Double, isOnScreen: Bool) {
        self.windowID = windowID
        self.ownerPID = ownerPID
        self.ownerName = ownerName
        self.layer = layer
        self.bounds = bounds
        self.alpha = alpha
        self.isOnScreen = isOnScreen
    }
}

public protocol WindowListProviding {
    /// 由前到後（z-order）排列的螢幕上視窗。
    func onScreenWindows() -> [WindowInfo]
}

public enum WindowLocatorResult: Equatable {
    case found(WindowInfo)
    case noEligibleWindow(appName: String?)
}

/// 找出「焦點視窗截圖」要擷取的視窗：排除 EasyCopyPaste 自己的面板／HUD、非一般層級、透明或過小的視窗。
public struct WindowLocator {
    public static let minimumSide: CGFloat = 40
    public static let normalWindowLayer = 0

    private let provider: WindowListProviding
    private let ownPID: Int32

    public init(provider: WindowListProviding, ownPID: Int32) {
        self.provider = provider
        self.ownPID = ownPID
    }

    public func isEligible(_ window: WindowInfo) -> Bool {
        window.ownerPID != ownPID
            && window.layer == Self.normalWindowLayer
            && window.isOnScreen
            && window.alpha > 0.01
            && window.bounds.width >= Self.minimumSide
            && window.bounds.height >= Self.minimumSide
    }

    /// 前景 App 已知且不是自己時，只取該 App 最上層的視窗；否則取任何 App 最上層的合格視窗。
    public func locate(frontmostAppPID: Int32?, frontmostAppName: String? = nil) -> WindowLocatorResult {
        let candidates = provider.onScreenWindows().filter(isEligible)
        if let pid = frontmostAppPID, pid != ownPID {
            if let window = candidates.first(where: { $0.ownerPID == pid }) {
                return .found(window)
            }
            return .noEligibleWindow(appName: frontmostAppName)
        }
        if let window = candidates.first {
            return .found(window)
        }
        return .noEligibleWindow(appName: nil)
    }
}

public enum CaptureMode: Equatable {
    /// `displayBounds` 為要截的那顆螢幕（全域座標）；`nil` 時只截主螢幕。
    case fullScreen(displayBounds: CGRect?)
    case window(id: UInt32)
    case region

    public var source: CaptureSource {
        switch self {
        case .fullScreen: return .fullScreen
        case .window: return .window
        case .region: return .region
        }
    }
}

/// `/usr/sbin/screencapture` 參數：`-x` 靜音、`-R` 指定螢幕範圍（輸出仍是 Retina 原生解析度）、`-o` 視窗不含陰影、`-l` 指定視窗 ID、`-i` 互動框選。
public enum ScreenCaptureCommand {
    public static let executable = URL(fileURLWithPath: "/usr/sbin/screencapture")

    public static func arguments(for mode: CaptureMode, output: URL) -> [String] {
        let common = ["-x", "-t", "png"]
        switch mode {
        case .fullScreen(let bounds?):
            let rect = bounds.integral
            let region = "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))"
            return common + ["-R\(region)", output.path]
        case .fullScreen(nil):
            return common + ["-m", output.path]
        case .window(let id):
            return common + ["-o", "-l", String(id), output.path]
        case .region:
            return ["-i"] + common + [output.path]
        }
    }
}
