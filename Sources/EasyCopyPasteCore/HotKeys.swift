import Foundation

public enum HotKeyAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case captureFullScreen
    case captureWindow
    case captureRegion
    case copyLatest
    case copyPendingBatch
    case togglePanel

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .captureFullScreen: return "全螢幕截圖"
        case .captureWindow: return "焦點視窗截圖"
        case .captureRegion: return "框選區域截圖"
        case .copyLatest: return "複製最新截圖"
        case .copyPendingBatch: return "複製本次批次並歸檔"
        case .togglePanel: return "顯示／隱藏縮圖面板"
        }
    }
}

public struct KeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let command = KeyModifiers(rawValue: 1 << 0)
    public static let option = KeyModifiers(rawValue: 1 << 1)
    public static let control = KeyModifiers(rawValue: 1 << 2)
    public static let shift = KeyModifiers(rawValue: 1 << 3)

    /// Carbon `cmdKey`／`shiftKey`／`optionKey`／`controlKey` 的位元值（Events.h）。
    public var carbonFlags: UInt32 {
        var flags: UInt32 = 0
        if contains(.command) { flags |= 0x0100 }
        if contains(.shift) { flags |= 0x0200 }
        if contains(.option) { flags |= 0x0800 }
        if contains(.control) { flags |= 0x1000 }
        return flags
    }

    /// 依 macOS 慣例順序 ⌃⌥⇧⌘。
    public var symbols: String {
        var text = ""
        if contains(.control) { text += "⌃" }
        if contains(.option) { text += "⌥" }
        if contains(.shift) { text += "⇧" }
        if contains(.command) { text += "⌘" }
        return text
    }
}

public struct KeyCombo: Codable, Hashable, Sendable {
    public let keyCode: UInt32
    public let modifiers: KeyModifiers

    public init(keyCode: UInt32, modifiers: KeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// 至少要有 ⌘、⌥ 或 ⌃ 其中一個，避免吃掉一般打字。
    public var isValid: Bool {
        !modifiers.intersection([.command, .option, .control]).isEmpty
    }

    public var displayString: String {
        modifiers.symbols + KeyCodeNames.name(for: keyCode)
    }

    /// macOS 15 起系統可能攔下只用 ⌥ 或 ⌥⇧ 的全域快捷鍵（防鍵盤側錄），
    /// https://developer.apple.com/forums/thread/763878
    public var mayBeBlockedBySystem: Bool {
        modifiers.isSubset(of: [.option, .shift]) && modifiers.contains(.option)
    }
}

/// macOS 虛擬鍵碼（HIToolbox `kVK_*`）對照顯示文字。
public enum KeyCodeNames {
    public static let ansi1: UInt32 = 0x12
    public static let ansi2: UInt32 = 0x13
    public static let ansi3: UInt32 = 0x14
    public static let ansiA: UInt32 = 0x00
    public static let ansiE: UInt32 = 0x0E
    public static let ansiV: UInt32 = 0x09

    private static let names: [UInt32: String] = [
        0x00: "A", 0x01: "S", 0x02: "D", 0x03: "F", 0x04: "H", 0x05: "G", 0x06: "Z", 0x07: "X",
        0x08: "C", 0x09: "V", 0x0B: "B", 0x0C: "Q", 0x0D: "W", 0x0E: "E", 0x0F: "R", 0x10: "Y",
        0x11: "T", 0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4", 0x16: "6", 0x17: "5", 0x18: "=",
        0x19: "9", 0x1A: "7", 0x1B: "-", 0x1C: "8", 0x1D: "0", 0x1E: "]", 0x1F: "O", 0x20: "U",
        0x21: "[", 0x22: "I", 0x23: "P", 0x25: "L", 0x26: "J", 0x27: "'", 0x28: "K", 0x29: ";",
        0x2A: "\\", 0x2B: ",", 0x2C: "/", 0x2D: "N", 0x2E: "M", 0x2F: ".", 0x32: "`",
        0x24: "↩", 0x30: "⇥", 0x31: "Space", 0x33: "⌫", 0x35: "⎋",
        0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6",
        0x62: "F7", 0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12",
        0x7B: "←", 0x7C: "→", 0x7D: "↓", 0x7E: "↑",
    ]

    public static func name(for keyCode: UInt32) -> String {
        names[keyCode] ?? "Key\(keyCode)"
    }
}

public enum HotKeyBindingError: Error, Equatable {
    case missingModifier
    case conflict(with: HotKeyAction)
}

public struct HotKeyConfiguration: Codable, Equatable, Sendable {
    public private(set) var bindings: [HotKeyAction: KeyCombo]

    public init(bindings: [HotKeyAction: KeyCombo]) {
        self.bindings = bindings
    }

    public static let defaults = HotKeyConfiguration(bindings: [
        .captureFullScreen: KeyCombo(keyCode: KeyCodeNames.ansi1, modifiers: [.option, .shift]),
        .captureWindow: KeyCombo(keyCode: KeyCodeNames.ansi2, modifiers: [.option, .shift]),
        .captureRegion: KeyCombo(keyCode: KeyCodeNames.ansi3, modifiers: [.option, .shift]),
        .copyLatest: KeyCombo(keyCode: KeyCodeNames.ansiV, modifiers: [.option, .shift]),
        .copyPendingBatch: KeyCombo(keyCode: KeyCodeNames.ansiA, modifiers: [.option, .shift]),
        .togglePanel: KeyCombo(keyCode: KeyCodeNames.ansiE, modifiers: [.option, .shift]),
    ])

    public func combo(for action: HotKeyAction) -> KeyCombo? {
        bindings[action]
    }

    public func action(using combo: KeyCombo, excluding: HotKeyAction? = nil) -> HotKeyAction? {
        HotKeyAction.allCases.first { $0 != excluding && bindings[$0] == combo }
    }

    /// 設定單一動作的快捷鍵；`nil` 代表停用。和其他動作重複時丟 `.conflict`，不改動原設定。
    public mutating func setCombo(_ combo: KeyCombo?, for action: HotKeyAction) throws {
        guard let combo else {
            bindings[action] = nil
            return
        }
        guard combo.isValid else { throw HotKeyBindingError.missingModifier }
        if let other = self.action(using: combo, excluding: action) {
            throw HotKeyBindingError.conflict(with: other)
        }
        bindings[action] = combo
    }

    public mutating func resetToDefault(_ action: HotKeyAction) throws {
        try setCombo(Self.defaults.combo(for: action), for: action)
    }

    enum CodingKeys: String, CodingKey { case bindings }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode([String: KeyCombo].self, forKey: .bindings)
        var bindings: [HotKeyAction: KeyCombo] = [:]
        for (key, combo) in raw {
            if let action = HotKeyAction(rawValue: key) { bindings[action] = combo }
        }
        self.bindings = bindings
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let raw = Dictionary(uniqueKeysWithValues: bindings.map { ($0.key.rawValue, $0.value) })
        try container.encode(raw, forKey: .bindings)
    }
}

/// 快捷鍵設定的持久化；讀不到或格式壞掉時回預設值。
public final class HotKeySettingsStore {
    public static let storageKey = "hotKeyConfiguration.v1"

    private let storage: KeyValueStoring
    private let key: String

    public init(storage: KeyValueStoring, key: String = HotKeySettingsStore.storageKey) {
        self.storage = storage
        self.key = key
    }

    public func load() -> HotKeyConfiguration {
        guard let data = storage.data(forKey: key),
              let configuration = try? JSONDecoder().decode(HotKeyConfiguration.self, from: data)
        else { return .defaults }
        return configuration
    }

    public func save(_ configuration: HotKeyConfiguration) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        storage.setData(try encoder.encode(configuration), forKey: key)
    }

    @discardableResult
    public func resetToDefaults() -> HotKeyConfiguration {
        storage.setData(nil, forKey: key)
        return .defaults
    }
}

/// 一般設定（保留上限）。
public final class AppSettingsStore {
    public static let retentionKey = "retentionLimit.v1"

    private let storage: KeyValueStoring

    public init(storage: KeyValueStoring) {
        self.storage = storage
    }

    public var retentionLimit: Int {
        get {
            guard let data = storage.data(forKey: Self.retentionKey),
                  let value = try? JSONDecoder().decode(Int.self, from: data)
            else { return RetentionPolicy.defaultLimit }
            return RetentionPolicy.clamp(value)
        }
        set {
            storage.setData(try? JSONEncoder().encode(RetentionPolicy.clamp(newValue)), forKey: Self.retentionKey)
        }
    }
}
