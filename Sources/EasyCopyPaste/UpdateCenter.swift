import AppKit
import EasyCopyPasteCore

/// 自動／手動檢查更新的狀態與排程。只查 GitHub Releases 的版本資訊，下載交給瀏覽器開 Release 頁。
@MainActor
final class UpdateCenter: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(UpdateRelease, isSkipped: Bool)
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var autoCheckEnabled: Bool
    @Published private(set) var lastCheckedAt: Date?

    let version: AppVersionInfo
    var onChange: (() -> Void)?

    private let checker: UpdateChecker
    private let settings: UpdateSettingsStore
    private let hud: HUDController
    private var schedule: Task<Void, Never>?

    init(defaults: UserDefaults, hud: HUDController, fetcher: UpdateHTTPFetching = URLSessionUpdateFetcher()) {
        version = AppVersionInfo(shortVersionString: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
        settings = UpdateSettingsStore(storage: defaults)
        checker = UpdateChecker(currentVersion: version.version, settings: settings, fetcher: fetcher)
        self.hud = hud
        autoCheckEnabled = settings.autoCheckEnabled
        lastCheckedAt = settings.lastCheckedAt
    }

    /// 選單列要醒目顯示的新版本（已略過的不算）。
    var menuRelease: UpdateRelease? {
        if case .available(let release, false) = status { return release }
        return nil
    }

    var isChecking: Bool { status == .checking }

    func start() {
        if autoCheckEnabled { startSchedule() }
    }

    func setAutoCheckEnabled(_ enabled: Bool) {
        settings.autoCheckEnabled = enabled
        autoCheckEnabled = enabled
        if enabled {
            startSchedule()
        } else {
            stopSchedule()
        }
    }

    /// 設定頁的「立即檢查」：結果只顯示在設定頁。
    func checkNow() {
        Task { await run(.manual) }
    }

    /// 選單列的「檢查更新…」：結果用對話框明確告知。
    func checkFromMenu() {
        hud.show("正在檢查更新…", style: .info)
        Task {
            let outcome = await run(.manual)
            hud.hideImmediately()
            presentAlert(for: outcome)
        }
    }

    func openDownloadPage(_ release: UpdateRelease?) {
        let url = release?.downloadURL ?? UpdateSource.releasesPage
        AppLog.update.notice("開啟下載頁 \(url.absoluteString, privacy: .public)")
        NSWorkspace.shared.open(url)
    }

    func skip(_ release: UpdateRelease) {
        checker.skip(release.version)
        status = .available(release, isSkipped: true)
        onChange?()
    }

    func clearSkipped() {
        checker.clearSkippedVersion()
        if case .available(let release, _) = status {
            status = .available(release, isSkipped: false)
        }
        onChange?()
    }

    /// 只給 `--render-previews` 用：不發網路請求，直接擺出指定狀態。
    func showPreviewState(_ status: Status, lastCheckedAt: Date?) {
        self.status = status
        self.lastCheckedAt = lastCheckedAt
    }

    // MARK: - 排程與檢查

    private func startSchedule() {
        guard schedule == nil else { return }
        AppLog.update.notice("啟動自動檢查更新，每 \(Int(UpdateSource.automaticCheckInterval)) 秒一次")
        schedule = Task { [weak self] in
            while !Task.isCancelled {
                await self?.run(.automatic)
                try? await Task.sleep(nanoseconds: UInt64(UpdateSource.automaticCheckInterval * 1_000_000_000))
            }
        }
    }

    private func stopSchedule() {
        schedule?.cancel()
        schedule = nil
        AppLog.update.notice("已關閉自動檢查更新")
    }

    @discardableResult
    private func run(_ trigger: UpdateCheckTrigger) async -> UpdateCheckOutcome {
        if trigger == .manual || status == .idle { status = .checking }
        var outcome = await checker.check(trigger)
        if trigger == .automatic && !autoCheckEnabled { outcome = .disabled }
        apply(outcome, trigger: trigger)
        return outcome
    }

    private func apply(_ outcome: UpdateCheckOutcome, trigger: UpdateCheckTrigger) {
        lastCheckedAt = settings.lastCheckedAt
        switch outcome {
        case .disabled:
            if status == .checking { status = .idle }
        case .upToDate(let current):
            AppLog.update.notice("已是最新版本 \(current.description, privacy: .public)")
            status = .upToDate
        case .updateAvailable(let availability):
            let release = availability.release
            AppLog.update.notice("有新版本 \(release.version.description, privacy: .public)（略過：\(availability.isSkipped)）")
            status = .available(release, isSkipped: availability.isSkipped)
            if trigger == .automatic && availability.shouldNotify {
                hud.show("有新版本 \(release.version.displayString)", style: .info, detail: "點選單列圖示 → 前往下載")
            }
        case .failed(let failure):
            AppLog.update.error("檢查更新失敗：\(String(describing: failure), privacy: .public)")
            switch trigger {
            case .manual:
                status = .failed(failure.message)
            case .automatic:
                if status == .checking { status = .idle }
            }
        }
        onChange?()
    }

    private func presentAlert(for outcome: UpdateCheckOutcome) {
        let alert = NSAlert()
        switch outcome {
        case .updateAvailable(let availability):
            let release = availability.release
            alert.messageText = "有新版本 \(release.version.displayString)"
            var lines = ["目前版本 \(version.displayString)。"]
            if availability.isSkipped { lines.append("你先前略過了這個版本，背景檢查不會再提醒。") }
            if let summary = release.summary() { lines.append("\n" + summary) }
            alert.informativeText = lines.joined(separator: "\n")
            alert.addButton(withTitle: "前往下載頁")
            alert.addButton(withTitle: availability.isSkipped ? "取消略過" : "略過此版本")
            alert.addButton(withTitle: "稍後")
            NSApp.activate(ignoringOtherApps: true)
            switch alert.runModal() {
            case .alertFirstButtonReturn: openDownloadPage(release)
            case .alertSecondButtonReturn: availability.isSkipped ? clearSkipped() : skip(release)
            default: break
            }
            return
        case .upToDate:
            alert.messageText = "目前已是最新版本（\(version.displayString)）"
        case .failed(let failure):
            alert.alertStyle = .warning
            alert.messageText = "無法檢查更新"
            alert.informativeText = failure.message
        case .disabled:
            return
        }
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
