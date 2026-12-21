import AppKit
import EasyCopyPasteCore
import SwiftUI

enum HUDStyle {
    case success
    case info
    case warning

    var symbol: String {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .success: return .green
        case .info: return Brand.accent
        case .warning: return .orange
        }
    }
}

/// 不搶焦點的輕量提示：無邊框、不接收滑鼠、不成為 key window。
/// 每次顯示都建立新 `NSPanel` 並移除 `.stationary`，避免長期複用的視窗在全螢幕空間切換或重建後被 WindowServer 鎖在非作用中空間。
@MainActor
final class HUDController {
    private var panel: NSPanel?
    private var gate = HUDPresentationGate()
    private var hideWorkItem: DispatchWorkItem?
    private static let visibleDuration: TimeInterval = 1.8
    /// 開發自我檢查時不在螢幕上顯示，只記下最後一則訊息供比對。
    var isMuted = false
    private(set) var lastMessage: (text: String, style: HUDStyle)?

    init() {}

    func show(_ message: String, style: HUDStyle = .success, detail: String? = nil, thumbnail: NSImage? = nil) {
        lastMessage = (message, style)
        guard !isMuted else { return }
        hideWorkItem?.cancel()
        hideWorkItem = nil
        if let existing = panel {
            dismiss(existing)
            panel = nil
        }

        let token = gate.beginShow()
        let hosting = NSHostingView(rootView: HUDView(message: message, detail: detail, style: style, thumbnail: thumbnail))
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize

        let nextPanel = makePanel(size: size, contentView: hosting)
        position(nextPanel, size: size)
        panel = nextPanel

        nextPanel.alphaValue = 0
        nextPanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            nextPanel.animator().alphaValue = 1
        }
        AppLog.hud.notice("顯示 HUD #\(nextPanel.windowNumber) activeSpace=\(nextPanel.isOnActiveSpace) frame=(\(Int(nextPanel.frame.origin.x)),\(Int(nextPanel.frame.origin.y)),\(Int(nextPanel.frame.width)),\(Int(nextPanel.frame.height))) thumb=\(thumbnail != nil)")

        let work = DispatchWorkItem { [weak self, weak nextPanel] in
            guard let self, let nextPanel else { return }
            self.fadeOut(token: token, target: nextPanel)
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.visibleDuration, execute: work)
    }

    func hideImmediately() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        gate.hideImmediately()
        if let existing = panel {
            dismiss(existing)
            panel = nil
        }
    }

    private func fadeOut(token: UInt64, target: NSPanel) {
        guard gate.shouldStartFadeOut(for: token) else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            target.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak target] in
            MainActor.assumeIsolated {
                guard let self, let target, self.gate.completeFadeOut(for: token) else { return }
                self.dismiss(target)
                if self.panel === target {
                    self.panel = nil
                }
            }
        })
    }

    private func makePanel(size: NSSize, contentView: NSView) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentView = contentView
        panel.setContentSize(size)
        return panel
    }

    private func dismiss(_ target: NSPanel) {
        target.orderOut(nil)
        target.close()
    }

    private func position(_ target: NSPanel, size: NSSize) {
        let screens = NSScreen.screens.map { HUDScreenMetrics(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        guard let origin = HUDPlacement.origin(
            for: size,
            mouse: NSEvent.mouseLocation,
            screens: screens,
            fallbackVisibleFrame: NSScreen.main?.visibleFrame
        ) else { return }
        target.setFrameOrigin(origin)
    }
}

private struct HUDView: View {
    let message: String
    let detail: String?
    let style: HUDStyle
    let thumbnail: NSImage?

    var body: some View {
        HStack(spacing: 12) {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 44, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.18)))
            } else {
                Image(systemName: style.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(style.tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(message)
                    .font(.system(size: 13, weight: .semibold))
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(VisualEffectBackground(material: .hudWindow))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary.opacity(0.08)))
    }
}

enum Brand {
    static let accent = Color(red: 0.278, green: 0.384, blue: 0.976)
}

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}
