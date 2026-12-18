import os

/// 診斷用日誌：`log show --last 10m --predicate 'subsystem == "app.easycopypaste"'`
enum AppLog {
    static let subsystem = "app.easycopypaste"
    static let hotKey = Logger(subsystem: subsystem, category: "hotkey")
    static let capture = Logger(subsystem: subsystem, category: "capture")
    static let hud = Logger(subsystem: subsystem, category: "hud")
    static let update = Logger(subsystem: subsystem, category: "update")
}
