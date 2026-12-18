import Foundation

public enum CaptureSource: String, Codable, CaseIterable, Sendable {
    case fullScreen
    case window
    case region

    public var displayName: String {
        switch self {
        case .fullScreen: return "全螢幕"
        case .window: return "視窗"
        case .region: return "區域"
        }
    }

    public var fileTag: String {
        switch self {
        case .fullScreen: return "screen"
        case .window: return "window"
        case .region: return "region"
        }
    }
}

public struct CaptureRecord: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let fileName: String
    public let createdAt: Date
    public let source: CaptureSource

    public init(id: UUID, fileName: String, createdAt: Date, source: CaptureSource) {
        self.id = id
        self.fileName = fileName
        self.createdAt = createdAt
        self.source = source
    }
}

public enum RetentionPolicy {
    public static let defaultLimit = 20
    public static let allowedRange = 5...200

    public static func clamp(_ value: Int) -> Int {
        min(max(value, allowedRange.lowerBound), allowedRange.upperBound)
    }
}

struct CaptureIndex: Codable, Equatable {
    static let currentVersion = 1

    var version: Int
    var records: [CaptureRecord]
    var pendingBatch: [UUID]

    static let empty = CaptureIndex(version: currentVersion, records: [], pendingBatch: [])
}
