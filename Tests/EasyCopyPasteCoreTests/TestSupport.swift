import Foundation
import XCTest
@testable import EasyCopyPasteCore

final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("EasyCopyPasteTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

final class SteppingClock {
    private var current: Date

    init(start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        current = start
    }

    func now() -> Date {
        defer { current = current.addingTimeInterval(1) }
        return current
    }
}

final class RecordingPasteboard: PasteboardWriting {
    var writes: [[PasteboardPayload]] = []
    var shouldSucceed = true

    func write(_ payloads: [PasteboardPayload]) -> Bool {
        guard shouldSucceed else { return false }
        writes.append(payloads)
        return true
    }
}

final class StubWindowList: WindowListProviding {
    var windows: [WindowInfo]

    init(_ windows: [WindowInfo]) {
        self.windows = windows
    }

    func onScreenWindows() -> [WindowInfo] {
        windows
    }
}

enum Fixtures {
    static func pngData(_ marker: UInt8 = 1) -> Data {
        Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, marker])
    }

    static func makeStore(in directory: TemporaryDirectory, limit: Int = RetentionPolicy.defaultLimit, clock: SteppingClock = SteppingClock()) throws -> CaptureStore {
        let store = CaptureStore(rootDirectory: directory.url, retentionLimit: limit, now: clock.now)
        try store.load()
        return store
    }

    static func fileExists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}
