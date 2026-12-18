import Foundation

/// GitHub Releases 上的一個正式版本（已排除 draft／prerelease）。
public struct UpdateRelease: Codable, Equatable, Sendable {
    public let version: SemanticVersion
    public let tagName: String
    public let name: String?
    public let body: String?
    /// API 回傳的原始網址；開啟前一律經 `downloadURL` 驗證。
    public let htmlURL: String
    public let publishedAt: Date?

    public init(version: SemanticVersion, tagName: String, name: String? = nil, body: String? = nil, htmlURL: String, publishedAt: Date? = nil) {
        self.version = version
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.publishedAt = publishedAt
    }

    /// 只會是本專案 GitHub 頁面底下的 https 網址；異常時退回 Releases 首頁。
    public var downloadURL: URL { UpdateSource.safeDownloadURL(htmlURL) }

    /// Release 說明的前幾行純文字摘要；沒有內容回 nil。
    public func summary(maxLines: Int = 4, maxLineLength: Int = 120) -> String? {
        let lines = (body ?? "")
            .components(separatedBy: .newlines)
            .map(Self.plainLine)
            .filter { !$0.isEmpty }
            .prefix(maxLines)
            .map { $0.count > maxLineLength ? String($0.prefix(maxLineLength - 1)) + "…" : $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func plainLine(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        while text.hasPrefix("#") { text.removeFirst() }
        text = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
        text = text.trimmingCharacters(in: .whitespaces)
        for bullet in ["- ", "* ", "+ "] where text.hasPrefix(bullet) {
            text = "• " + text.dropFirst(bullet.count)
        }
        return text
    }
}

/// 查詢端點與允許開啟的網址範圍。
public enum UpdateSource {
    public static let owner = "kay5124"
    public static let repository = "EasyCopyPaste"
    public static let latestReleaseAPI = URL(string: "https://api.github.com/repos/\(owner)/\(repository)/releases/latest")!
    public static let releasesPage = URL(string: "https://github.com/\(owner)/\(repository)/releases")!
    public static let automaticCheckInterval: TimeInterval = 600

    /// 只放行 `https://github.com/kay5124/EasyCopyPaste` 與其子路徑；帶帳密、非預設埠、`..` 路徑段等一律退回 Releases 首頁。
    public static func safeDownloadURL(_ raw: String?) -> URL {
        guard let raw,
              let components = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme?.lowercased() == "https",
              components.host?.lowercased() == "github.com",
              components.user == nil, components.password == nil,
              components.port == nil || components.port == 443,
              let url = components.url
        else { return releasesPage }

        let segments = components.path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        let allowedPrefix = [owner, repository]
        guard components.path.hasPrefix("/"),
              !components.path.contains("\\"),
              segments.count >= allowedPrefix.count,
              Array(segments.prefix(allowedPrefix.count)).map(String.init) == allowedPrefix,
              !segments.contains(where: { $0 == "." || $0 == ".." })
        else { return releasesPage }
        return url
    }
}

// MARK: - 依賴

public struct UpdateHTTPResponse: Equatable, Sendable {
    public let statusCode: Int
    public let etag: String?
    public let body: Data

    public init(statusCode: Int, etag: String? = nil, body: Data = Data()) {
        self.statusCode = statusCode
        self.etag = etag
        self.body = body
    }
}

public protocol UpdateHTTPFetching: AnyObject {
    func fetch(_ request: URLRequest) async throws -> UpdateHTTPResponse
}

/// 真實網路實作。關掉 URLCache：自己處理 ETag，GitHub 回 304 時才拿得到 304 而不是被系統快取改寫成 200。
public final class URLSessionUpdateFetcher: UpdateHTTPFetching {
    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        session = URLSession(configuration: configuration)
    }

    public func fetch(_ request: URLRequest) async throws -> UpdateHTTPResponse {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return UpdateHTTPResponse(statusCode: http.statusCode, etag: http.value(forHTTPHeaderField: "ETag"), body: data)
    }
}

// MARK: - 設定

/// 上次成功回應的 ETag 與解析結果；`release == nil` 表示當時沒有可用的正式版。兩者一起存，304 才能安全沿用。
public struct UpdateCache: Codable, Equatable, Sendable {
    public let etag: String
    public let release: UpdateRelease?

    public init(etag: String, release: UpdateRelease?) {
        self.etag = etag
        self.release = release
    }
}

public final class UpdateSettingsStore {
    public static let autoCheckKey = "update.autoCheckEnabled.v1"
    public static let skippedVersionKey = "update.skippedVersion.v1"
    public static let lastCheckedAtKey = "update.lastCheckedAt.v1"
    public static let cacheKey = "update.cache.v1"

    private let storage: KeyValueStoring

    public init(storage: KeyValueStoring) {
        self.storage = storage
    }

    public var autoCheckEnabled: Bool {
        get { read(Bool.self, Self.autoCheckKey) ?? true }
        set { write(newValue, Self.autoCheckKey) }
    }

    public var skippedVersion: SemanticVersion? {
        get { read(SemanticVersion.self, Self.skippedVersionKey) }
        set { write(newValue, Self.skippedVersionKey) }
    }

    public var lastCheckedAt: Date? {
        get { read(Date.self, Self.lastCheckedAtKey) }
        set { write(newValue, Self.lastCheckedAtKey) }
    }

    public var cache: UpdateCache? {
        get { read(UpdateCache.self, Self.cacheKey) }
        set { write(newValue, Self.cacheKey) }
    }

    private func read<Value: Decodable>(_ type: Value.Type, _ key: String) -> Value? {
        guard let data = storage.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    private func write<Value: Encodable>(_ value: Value?, _ key: String) {
        storage.setData(value.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
}

// MARK: - 檢查

public enum UpdateCheckTrigger: Sendable {
    case automatic
    case manual
}

public enum UpdateCheckFailure: Error, Equatable, Sendable {
    case network
    case rateLimited
    case httpStatus(Int)
    case invalidResponse

    public var message: String {
        switch self {
        case .network: return "暫時無法連線至 GitHub，請稍後再試"
        case .rateLimited: return "GitHub 查詢次數暫時達上限，請稍後再試"
        case .httpStatus(let code): return "GitHub 暫時無法回應（HTTP \(code)），請稍後再試"
        case .invalidResponse: return "GitHub 回傳的版本資訊無法辨識，請稍後再試"
        }
    }
}

public struct UpdateAvailability: Equatable, Sendable {
    public let release: UpdateRelease
    /// 使用者曾按「略過此版本」；選單列不顯示提醒。
    public let isSkipped: Bool
    /// 介面是否該主動告知：手動檢查一律 true；自動檢查只在未略過、且本次啟動還沒提醒過這個版號時 true。
    public let shouldNotify: Bool
}

public enum UpdateCheckOutcome: Equatable, Sendable {
    /// 自動檢查已關閉，沒有發出任何請求。
    case disabled
    case upToDate(current: SemanticVersion)
    case updateAvailable(UpdateAvailability)
    case failed(UpdateCheckFailure)
}

/// 查 GitHub 最新 Release 並決定要不要提醒。網路、儲存、時鐘都可注入；同時間多次呼叫只會發一個請求。
@MainActor
public final class UpdateChecker {
    public let currentVersion: SemanticVersion
    public let settings: UpdateSettingsStore

    private let fetcher: UpdateHTTPFetching
    private let now: () -> Date
    private var notifiedThisLaunch: Set<SemanticVersion> = []
    private var inFlight: Task<Result<UpdateRelease?, UpdateCheckFailure>, Never>?

    public init(currentVersion: SemanticVersion, settings: UpdateSettingsStore, fetcher: UpdateHTTPFetching, now: @escaping () -> Date = Date.init) {
        self.currentVersion = currentVersion
        self.settings = settings
        self.fetcher = fetcher
        self.now = now
    }

    public var userAgent: String { "EasyCopyPaste/\(currentVersion)" }

    public func check(_ trigger: UpdateCheckTrigger) async -> UpdateCheckOutcome {
        if trigger == .automatic && !settings.autoCheckEnabled { return .disabled }
        switch await latestRelease() {
        case .failure(let failure):
            return .failed(failure)
        case .success(let release):
            return evaluate(release, trigger: trigger)
        }
    }

    public func skip(_ version: SemanticVersion) {
        settings.skippedVersion = version
    }

    public func clearSkippedVersion() {
        settings.skippedVersion = nil
    }

    private func evaluate(_ release: UpdateRelease?, trigger: UpdateCheckTrigger) -> UpdateCheckOutcome {
        if let skipped = settings.skippedVersion,
           skipped <= currentVersion || (release.map { $0.version > skipped } ?? false) {
            settings.skippedVersion = nil
        }
        guard let release, release.version > currentVersion else { return .upToDate(current: currentVersion) }

        let isSkipped = settings.skippedVersion == release.version
        let shouldNotify: Bool
        switch trigger {
        case .manual:
            shouldNotify = true
        case .automatic:
            shouldNotify = !isSkipped && !notifiedThisLaunch.contains(release.version)
        }
        if shouldNotify { notifiedThisLaunch.insert(release.version) }
        return .updateAvailable(UpdateAvailability(release: release, isSkipped: isSkipped, shouldNotify: shouldNotify))
    }

    private func latestRelease() async -> Result<UpdateRelease?, UpdateCheckFailure> {
        if let inFlight { return await inFlight.value }
        let task = Task { await self.fetchLatestRelease() }
        inFlight = task
        let result = await task.value
        inFlight = nil
        return result
    }

    private func fetchLatestRelease() async -> Result<UpdateRelease?, UpdateCheckFailure> {
        let cache = settings.cache
        var request = URLRequest(url: UpdateSource.latestReleaseAPI, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let cache { request.setValue(cache.etag, forHTTPHeaderField: "If-None-Match") }

        let response: UpdateHTTPResponse
        do {
            response = try await fetcher.fetch(request)
        } catch {
            return .failure(.network)
        }

        switch response.statusCode {
        case 304:
            guard let cache else { return .failure(.invalidResponse) }
            settings.lastCheckedAt = now()
            return .success(cache.release)
        case 200:
            let release: UpdateRelease?
            do {
                release = try GitHubRelease.parse(response.body)
            } catch {
                return .failure(.invalidResponse)
            }
            settings.cache = response.etag.map { UpdateCache(etag: $0, release: release) }
            settings.lastCheckedAt = now()
            return .success(release)
        case 404:
            settings.cache = nil
            settings.lastCheckedAt = now()
            return .success(nil)
        case 403, 429:
            return .failure(.rateLimited)
        default:
            return .failure(.httpStatus(response.statusCode))
        }
    }
}

/// GitHub `releases/latest` 的回應格式（只取需要的欄位）。
enum GitHubRelease {
    private struct Payload: Decodable {
        let tag_name: String
        let html_url: String
        let name: String?
        let body: String?
        let draft: Bool
        let prerelease: Bool
        let published_at: String?
    }

    struct InvalidTag: Error {}

    /// draft／prerelease 回 nil（視為沒有可用的新版）；tag 不是合法版號則丟錯。
    static func parse(_ data: Data) throws -> UpdateRelease? {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        if payload.draft || payload.prerelease { return nil }
        guard let version = SemanticVersion(payload.tag_name) else { throw InvalidTag() }
        return UpdateRelease(version: version,
                             tagName: payload.tag_name,
                             name: payload.name,
                             body: payload.body,
                             htmlURL: payload.html_url,
                             publishedAt: payload.published_at.flatMap { ISO8601DateFormatter().date(from: $0) })
    }
}
