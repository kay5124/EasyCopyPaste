import Foundation

/// 語意化版本（major.minor.patch[-prerelease][+build]）。逐欄以數字比對，`1.10.0 > 1.2.0`。
/// 接受 `v` 前綴與省略的欄位（`1.2` 視為 `1.2.0`），build metadata 不參與比對。
public struct SemanticVersion: Hashable, Comparable, CustomStringConvertible, Codable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    /// 預發布識別碼（`1.2.0-beta.1` 的 `beta.1`）；有預發布的版本小於同號正式版。
    public let prerelease: [String]

    public init(major: Int, minor: Int = 0, patch: Int = 0, prerelease: [String] = []) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    public init?(_ text: String) {
        var raw = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if raw.first == "v" || raw.first == "V" { raw = raw.dropFirst() }
        if let plus = raw.firstIndex(of: "+") {
            let build = raw[raw.index(after: plus)...]
            guard Self.isValidIdentifierList(build) else { return nil }
            raw = raw[..<plus]
        }
        var prerelease: [String] = []
        if let dash = raw.firstIndex(of: "-") {
            let tail = raw[raw.index(after: dash)...]
            guard Self.isValidIdentifierList(tail) else { return nil }
            prerelease = tail.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            raw = raw[..<dash]
        }
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isASCIIDigit), let value = Int(part) else { return nil }
            numbers.append(value)
        }
        while numbers.count < 3 { numbers.append(0) }
        self.init(major: numbers[0], minor: numbers[1], patch: numbers[2], prerelease: prerelease)
    }

    public var description: String {
        let core = "\(major).\(minor).\(patch)"
        return prerelease.isEmpty ? core : core + "-" + prerelease.joined(separator: ".")
    }

    /// 給使用者看的版號，例如 `v1.2.3`。
    public var displayString: String { "v" + description }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        return comparePrerelease(lhs.prerelease, rhs.prerelease)
    }

    /// SemVer 2.0 §11：無預發布 > 有預發布；逐段比，純數字段以數值比且小於文字段；前段都相同時段數少者較小。
    private static func comparePrerelease(_ lhs: [String], _ rhs: [String]) -> Bool {
        if lhs.isEmpty || rhs.isEmpty { return !lhs.isEmpty && rhs.isEmpty }
        for (left, right) in zip(lhs, rhs) where left != right {
            switch (Int(left), Int(right)) {
            case let (l?, r?): return l < r
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return left < right
            }
        }
        return lhs.count < rhs.count
    }

    private static func isValidIdentifierList(_ text: Substring) -> Bool {
        let identifiers = text.split(separator: ".", omittingEmptySubsequences: false)
        return !identifiers.isEmpty && identifiers.allSatisfy { identifier in
            !identifier.isEmpty && identifier.allSatisfy { $0.isASCIIDigit || $0.isASCIILetter || $0 == "-" }
        }
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let version = SemanticVersion(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "不是合法版號：\(text)"))
        }
        self = version
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
    var isASCIILetter: Bool { ("a"..."z").contains(self) || ("A"..."Z").contains(self) }
}

/// 從 Info.plist 的 `CFBundleShortVersionString` 決定目前版本；直接跑 SwiftPM binary 沒有 Info.plist 時退回 `fallback`。
public struct AppVersionInfo: Equatable, Sendable {
    public static let fallback = SemanticVersion(major: 1)

    public let version: SemanticVersion
    public let isDevelopmentBuild: Bool

    public init(shortVersionString: String?) {
        if let text = shortVersionString, let parsed = SemanticVersion(text) {
            version = parsed
            isDevelopmentBuild = false
        } else {
            version = Self.fallback
            isDevelopmentBuild = true
        }
    }

    /// 設定頁顯示用，例如 `v1.2.0`；開發版加註 `（開發版）`。
    public var displayString: String {
        isDevelopmentBuild ? "\(version.displayString)（開發版）" : version.displayString
    }
}
