import AppKit
import Carbon.HIToolbox
import EasyCopyPasteCore

/// 用 Carbon `RegisterEventHotKey` 註冊全域快捷鍵：不需要輔助使用權限，也不攔截或模擬其他按鍵。
@MainActor
final class HotKeyCenter {
    var onAction: ((HotKeyAction) -> Void)?

    private var registered: [HotKeyAction: EventHotKeyRef] = [:]
    private var handlerRef: EventHandlerRef?
    nonisolated private static let signature: OSType = 0x4543_5048

    init() {
        installHandler()
    }

    /// 依設定重新註冊；回傳註冊失敗（多半是被其他 App 佔用）的動作與原因。
    @discardableResult
    func apply(_ configuration: HotKeyConfiguration) -> [HotKeyAction: String] {
        unregisterAll()
        var failures: [HotKeyAction: String] = [:]
        for (index, action) in HotKeyAction.allCases.enumerated() {
            guard let combo = configuration.combo(for: action) else { continue }
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: Self.signature, id: UInt32(index + 1))
            let status = RegisterEventHotKey(combo.keyCode, combo.modifiers.carbonFlags, hotKeyID, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                registered[action] = ref
            } else if status == eventHotKeyExistsErr {
                failures[action] = "\(combo.displayString) 已被其他 App 或系統佔用"
            } else {
                failures[action] = "\(combo.displayString) 註冊失敗（\(status)）"
            }
        }
        return failures
    }

    func unregisterAll() {
        for ref in registered.values {
            UnregisterEventHotKey(ref)
        }
        registered.removeAll()
    }

    private func handle(hotKeyID: UInt32) {
        let index = Int(hotKeyID) - 1
        guard HotKeyAction.allCases.indices.contains(index) else { return }
        onAction?(HotKeyAction.allCases[index])
    }

    private func installHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == HotKeyCenter.signature else { return OSStatus(eventNotHandledErr) }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
            let id = hotKeyID.id
            MainActor.assumeIsolated {
                center.handle(hotKeyID: id)
            }
            return noErr
        }, 1, &eventType, context, &handlerRef)
    }
}

extension KeyModifiers {
    init(eventFlags: NSEvent.ModifierFlags) {
        var modifiers: KeyModifiers = []
        if eventFlags.contains(.command) { modifiers.insert(.command) }
        if eventFlags.contains(.option) { modifiers.insert(.option) }
        if eventFlags.contains(.control) { modifiers.insert(.control) }
        if eventFlags.contains(.shift) { modifiers.insert(.shift) }
        self = modifiers
    }

    var eventFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if contains(.command) { flags.insert(.command) }
        if contains(.option) { flags.insert(.option) }
        if contains(.control) { flags.insert(.control) }
        if contains(.shift) { flags.insert(.shift) }
        return flags
    }
}
