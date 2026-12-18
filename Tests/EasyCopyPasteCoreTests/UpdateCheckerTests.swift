import Foundation
import XCTest
@testable import EasyCopyPasteCore

final class SemanticVersionTests: XCTestCase {
    func testParsesCommonFormats() {
        XCTAssertEqual(SemanticVersion("1.2.3"), SemanticVersion(major: 1, minor: 2, patch: 3))
        XCTAssertEqual(SemanticVersion("v1.0.0"), SemanticVersion(major: 1))
        XCTAssertEqual(SemanticVersion("V2.5"), SemanticVersion(major: 2, minor: 5))
        XCTAssertEqual(SemanticVersion("3"), SemanticVersion(major: 3))
        XCTAssertEqual(SemanticVersion("  v1.2.3\n"), SemanticVersion(major: 1, minor: 2, patch: 3))
        XCTAssertEqual(SemanticVersion("1.2.3+build.7"), SemanticVersion(major: 1, minor: 2, patch: 3))
        XCTAssertEqual(SemanticVersion("1.2.3-beta.1")?.prerelease, ["beta", "1"])
    }

    func testRejectsInvalidStrings() {
        for text in ["", "v", "abc", "1.2.3.4", "1..2", ".1", "1.", "-1.0", "1.a.0", "1.2.3-", "1.2.3+", "1.2.3-be$ta", "１.２.３", "v 1.2", "99999999999999999999.0"] {
            XCTAssertNil(SemanticVersion(text), "應拒絕「\(text)」")
        }
    }

    func testComparesNumericallyNotLexically() throws {
        let v1_10 = try XCTUnwrap(SemanticVersion("1.10.0"))
        let v1_2 = try XCTUnwrap(SemanticVersion("1.2.0"))
        XCTAssertGreaterThan(v1_10, v1_2)
        XCTAssertLessThan(SemanticVersion("1.2.9")!, SemanticVersion("1.10.0")!)
        XCTAssertLessThan(SemanticVersion("0.9.9")!, SemanticVersion("1.0.0")!)
        XCTAssertLessThan(SemanticVersion("1.0.9")!, SemanticVersion("1.0.10")!)
        XCTAssertEqual(SemanticVersion("v1.2"), SemanticVersion("1.2.0"))
        XCTAssertEqual(SemanticVersion("1.2.0+a"), SemanticVersion("1.2.0+b"))
    }

    func testPrereleaseSortsBeforeRelease() {
        XCTAssertLessThan(SemanticVersion("1.2.0-beta")!, SemanticVersion("1.2.0")!)
        XCTAssertLessThan(SemanticVersion("1.2.0-alpha")!, SemanticVersion("1.2.0-beta")!)
        XCTAssertLessThan(SemanticVersion("1.2.0-beta.2")!, SemanticVersion("1.2.0-beta.10")!)
        XCTAssertLessThan(SemanticVersion("1.2.0-1")!, SemanticVersion("1.2.0-alpha")!)
        XCTAssertLessThan(SemanticVersion("1.2.0-alpha")!, SemanticVersion("1.2.0-alpha.1")!)
    }

    func testDisplayAndCodableRoundTrip() throws {
        let version = try XCTUnwrap(SemanticVersion("v1.4"))
        XCTAssertEqual(version.description, "1.4.0")
        XCTAssertEqual(version.displayString, "v1.4.0")
        let data = try JSONEncoder().encode(version)
        XCTAssertEqual(try JSONDecoder().decode(SemanticVersion.self, from: data), version)
        XCTAssertThrowsError(try JSONDecoder().decode(SemanticVersion.self, from: Data("\"nope\"".utf8)))
    }

    func testAppVersionFallsBackWhenInfoPlistIsMissing() {
        let bundled = AppVersionInfo(shortVersionString: "1.3.0")
        XCTAssertEqual(bundled.version, SemanticVersion(major: 1, minor: 3))
        XCTAssertFalse(bundled.isDevelopmentBuild)
        XCTAssertEqual(bundled.displayString, "v1.3.0")

        let development = AppVersionInfo(shortVersionString: nil)
        XCTAssertEqual(development.version, AppVersionInfo.fallback)
        XCTAssertTrue(development.isDevelopmentBuild)
        XCTAssertEqual(development.displayString, "v1.0.0（開發版）")
        XCTAssertTrue(AppVersionInfo(shortVersionString: "garbage").isDevelopmentBuild)
    }
}

final class UpdateURLPolicyTests: XCTestCase {
    func testAllowsProjectReleasePages() {
        for raw in ["https://github.com/kay5124/EasyCopyPaste/releases/tag/v1.2.0",
                    "https://github.com/kay5124/EasyCopyPaste",
                    "https://GitHub.com/kay5124/EasyCopyPaste/releases"] {
            XCTAssertEqual(UpdateSource.safeDownloadURL(raw).absoluteString, raw)
        }
    }

    func testRejectsForeignOrMalformedURLs() {
        let rejected = [
            nil,
            "",
            "not a url",
            "http://github.com/kay5124/EasyCopyPaste/releases/tag/v1.2.0",
            "https://evil.example.com/kay5124/EasyCopyPaste/releases",
            "https://github.com.evil.example/kay5124/EasyCopyPaste/releases",
            "https://github.com/someone-else/EasyCopyPaste/releases",
            "https://github.com/kay5124/EasyCopyPasteEvil/releases",
            "https://github.com/kay5124/EasyCopyPaste/../../evil/repo",
            "https://github.com/kay5124/EasyCopyPaste/%2E%2E/%2E%2E/evil",
            "https://user:pass@github.com/kay5124/EasyCopyPaste/releases",
            "https://github.com:8443/kay5124/EasyCopyPaste/releases",
            "javascript:alert(1)",
            "file:///Applications/EasyCopyPaste.app",
            "https://github.com/kay5124\\EasyCopyPaste",
        ]
        for raw in rejected {
            XCTAssertEqual(UpdateSource.safeDownloadURL(raw), UpdateSource.releasesPage, "應拒絕「\(raw ?? "nil")」")
        }
        XCTAssertEqual(UpdateSource.releasesPage.absoluteString, "https://github.com/kay5124/EasyCopyPaste/releases")
    }

    func testReleaseDownloadURLUsesPolicy() {
        let hostile = UpdateRelease(version: SemanticVersion(major: 9), tagName: "v9.0.0", htmlURL: "https://evil.example.com/x")
        XCTAssertEqual(hostile.downloadURL, UpdateSource.releasesPage)
    }
}

@MainActor
final class UpdateCheckerTests: XCTestCase {
    private var storage: InMemoryKeyValueStore!
    private var settings: UpdateSettingsStore!
    private var fetcher: StubUpdateFetcher!
    private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        storage = InMemoryKeyValueStore()
        settings = UpdateSettingsStore(storage: storage)
        fetcher = StubUpdateFetcher()
    }

    private func makeChecker(current: String = "1.0.0") -> UpdateChecker {
        UpdateChecker(currentVersion: SemanticVersion(current)!, settings: settings, fetcher: fetcher, now: { [fixedNow] in fixedNow })
    }

    private func available(_ checker: UpdateChecker, _ trigger: UpdateCheckTrigger,
                           file: StaticString = #filePath, line: UInt = #line) async throws -> UpdateAvailability {
        let outcome = await checker.check(trigger)
        guard case .updateAvailable(let availability) = outcome else {
            XCTFail("預期有新版，實際是 \(outcome)", file: file, line: line)
            throw XCTSkip("前置條件不成立")
        }
        return availability
    }

    func testReportsNewerReleaseAndSendsRequiredHeaders() async throws {
        fetcher.responses = [.ok(tag: "v1.2.0", etag: "\"abc\"", body: "## 新功能\n- 自動檢查更新\n\n**Full Changelog**: x")]
        let checker = makeChecker()

        let result = try await available(checker, .automatic)

        XCTAssertEqual(result.release.version, SemanticVersion("1.2.0"))
        XCTAssertEqual(result.release.downloadURL.absoluteString, "https://github.com/kay5124/EasyCopyPaste/releases/tag/v1.2.0")
        XCTAssertTrue(result.shouldNotify)
        XCTAssertFalse(result.isSkipped)
        XCTAssertEqual(result.release.summary(), "新功能\n• 自動檢查更新\nFull Changelog: x")

        let request = try XCTUnwrap(fetcher.requests.first)
        XCTAssertEqual(request.url, UpdateSource.latestReleaseAPI)
        XCTAssertEqual(request.url?.absoluteString, "https://api.github.com/repos/kay5124/EasyCopyPaste/releases/latest")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/vnd.github+json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "EasyCopyPaste/1.0.0")
        XCTAssertNil(request.value(forHTTPHeaderField: "If-None-Match"))
        XCTAssertEqual(settings.lastCheckedAt, fixedNow)
        XCTAssertEqual(settings.cache?.etag, "\"abc\"")
    }

    func testUpToDateWhenRemoteIsSameOrOlder() async {
        fetcher.responses = [.ok(tag: "v1.2.0"), .ok(tag: "1.1.9")]
        let checker = makeChecker(current: "1.2.0")
        let same = await checker.check(.manual)
        let older = await checker.check(.manual)
        XCTAssertEqual(same, .upToDate(current: SemanticVersion("1.2.0")!))
        XCTAssertEqual(older, .upToDate(current: SemanticVersion("1.2.0")!))
    }

    func testNotModifiedReusesCachedReleaseWithIfNoneMatch() async throws {
        fetcher.responses = [.ok(tag: "v1.3.0", etag: "W/\"etag-1\""), UpdateHTTPResponse(statusCode: 304, etag: "W/\"etag-1\"")]
        let checker = makeChecker()
        _ = await checker.check(.manual)

        let reused = try await available(checker, .manual)

        XCTAssertEqual(reused.release.version, SemanticVersion("1.3.0"))
        XCTAssertEqual(fetcher.requests.count, 2)
        XCTAssertEqual(fetcher.requests[1].value(forHTTPHeaderField: "If-None-Match"), "W/\"etag-1\"")
    }

    func testCacheSurvivesRelaunch() async throws {
        fetcher.responses = [.ok(tag: "v1.3.0", etag: "\"e\"")]
        _ = await makeChecker().check(.automatic)

        fetcher.responses = [UpdateHTTPResponse(statusCode: 304)]
        let relaunched = UpdateChecker(currentVersion: SemanticVersion(major: 1), settings: UpdateSettingsStore(storage: storage), fetcher: fetcher)
        let result = try await available(relaunched, .automatic)
        XCTAssertEqual(result.release.version, SemanticVersion("1.3.0"))
        XCTAssertEqual(fetcher.requests.last?.value(forHTTPHeaderField: "If-None-Match"), "\"e\"")
    }

    func testNotModifiedWithoutCacheIsInvalid() async {
        fetcher.responses = [UpdateHTTPResponse(statusCode: 304)]
        let outcome = await makeChecker().check(.manual)
        XCTAssertEqual(outcome, .failed(.invalidResponse))
    }

    func testDraftAndPrereleaseAreIgnored() async {
        fetcher.responses = [.ok(tag: "v2.0.0", draft: true), .ok(tag: "v2.0.0-beta.1", prerelease: true)]
        let checker = makeChecker()
        let draft = await checker.check(.manual)
        let prerelease = await checker.check(.manual)
        XCTAssertEqual(draft, .upToDate(current: SemanticVersion(major: 1)))
        XCTAssertEqual(prerelease, .upToDate(current: SemanticVersion(major: 1)))
    }

    func testFilteredReleaseIsCachedForNotModified() async {
        fetcher.responses = [.ok(tag: "v2.0.0", etag: "\"d\"", draft: true), UpdateHTTPResponse(statusCode: 304)]
        let checker = makeChecker()
        _ = await checker.check(.manual)
        let outcome = await checker.check(.manual)
        XCTAssertEqual(outcome, .upToDate(current: SemanticVersion(major: 1)))
    }

    func testSkippedVersionIsSilentForAutomaticButShownForManual() async throws {
        fetcher.responses = [.ok(tag: "v1.5.0"), .ok(tag: "v1.5.0")]
        let checker = makeChecker()
        checker.skip(SemanticVersion("1.5.0")!)

        let automatic = try await available(checker, .automatic)
        XCTAssertTrue(automatic.isSkipped)
        XCTAssertFalse(automatic.shouldNotify)

        let manual = try await available(checker, .manual)
        XCTAssertTrue(manual.isSkipped)
        XCTAssertTrue(manual.shouldNotify)
        XCTAssertEqual(settings.skippedVersion, SemanticVersion("1.5.0"), "手動檢查不應自動解除略過")
    }

    func testNewerReleaseThanSkippedClearsSkip() async throws {
        fetcher.responses = [.ok(tag: "v1.6.0")]
        let checker = makeChecker()
        checker.skip(SemanticVersion("1.5.0")!)

        let result = try await available(checker, .automatic)

        XCTAssertFalse(result.isSkipped)
        XCTAssertTrue(result.shouldNotify)
        XCTAssertNil(settings.skippedVersion)
    }

    func testSkipIsClearedAfterUpgradingPastIt() async {
        fetcher.responses = [.ok(tag: "v1.5.0")]
        settings.skippedVersion = SemanticVersion("1.5.0")
        _ = await makeChecker(current: "1.5.0").check(.automatic)
        XCTAssertNil(settings.skippedVersion)
    }

    func testClearSkippedVersionRestoresAutomaticNotification() async throws {
        fetcher.responses = [.ok(tag: "v1.5.0"), .ok(tag: "v1.5.0")]
        let checker = makeChecker()
        checker.skip(SemanticVersion("1.5.0")!)
        _ = await checker.check(.automatic)

        checker.clearSkippedVersion()
        let result = try await available(checker, .automatic)
        XCTAssertFalse(result.isSkipped)
        XCTAssertTrue(result.shouldNotify)
    }

    func testSameVersionNotifiesOnlyOncePerLaunch() async throws {
        fetcher.responses = [.ok(tag: "v1.2.0"), .ok(tag: "v1.2.0"), .ok(tag: "v1.3.0"), .ok(tag: "v1.3.0")]
        let checker = makeChecker()

        let first = try await available(checker, .automatic)
        let second = try await available(checker, .automatic)
        let newer = try await available(checker, .automatic)
        let manual = try await available(checker, .manual)

        XCTAssertTrue(first.shouldNotify)
        XCTAssertFalse(second.shouldNotify, "同一版號本次啟動不再彈第二次")
        XCTAssertTrue(newer.shouldNotify, "出現更新的版號要再提醒")
        XCTAssertTrue(manual.shouldNotify, "手動檢查一律告知")

        fetcher.responses = [.ok(tag: "v1.3.0")]
        let relaunched = makeChecker()
        let afterRelaunch = try await available(relaunched, .automatic)
        XCTAssertTrue(afterRelaunch.shouldNotify, "重新啟動後可再提醒一次")
    }

    func testHostileHTMLURLFallsBackToReleasesPage() async throws {
        fetcher.responses = [.ok(tag: "v1.2.0", htmlURL: "https://evil.example.com/kay5124/EasyCopyPaste/releases")]
        let result = try await available(makeChecker(), .manual)
        XCTAssertEqual(result.release.downloadURL, UpdateSource.releasesPage)
    }

    func testFailuresAreClassified() async {
        fetcher.responses = [UpdateHTTPResponse(statusCode: 429), UpdateHTTPResponse(statusCode: 403), UpdateHTTPResponse(statusCode: 502),
                             UpdateHTTPResponse(statusCode: 200, body: Data("{oops".utf8)), .ok(tag: "latest")]
        let checker = makeChecker()
        var outcomes: [UpdateCheckOutcome] = []
        for _ in 0..<5 { outcomes.append(await checker.check(.manual)) }
        fetcher.error = URLError(.notConnectedToInternet)
        outcomes.append(await checker.check(.automatic))

        XCTAssertEqual(outcomes, [.failed(.rateLimited), .failed(.rateLimited), .failed(.httpStatus(502)),
                                  .failed(.invalidResponse), .failed(.invalidResponse), .failed(.network)])
        XCTAssertNil(settings.lastCheckedAt, "失敗不更新上次檢查時間")
        XCTAssertEqual(UpdateCheckFailure.network.message, "暫時無法連線至 GitHub，請稍後再試")
    }

    func testFailureKeepsPreviousCache() async {
        fetcher.responses = [.ok(tag: "v1.2.0", etag: "\"keep\""), UpdateHTTPResponse(statusCode: 429)]
        let checker = makeChecker()
        _ = await checker.check(.manual)
        _ = await checker.check(.manual)
        XCTAssertEqual(settings.cache?.etag, "\"keep\"")
    }

    func testNoPublishedReleaseIsUpToDate() async {
        fetcher.responses = [UpdateHTTPResponse(statusCode: 404)]
        let outcome = await makeChecker().check(.manual)
        XCTAssertEqual(outcome, .upToDate(current: SemanticVersion(major: 1)))
    }

    func testDisabledAutomaticCheckMakesNoRequest() async {
        settings.autoCheckEnabled = false
        fetcher.responses = [.ok(tag: "v9.0.0")]
        let checker = makeChecker()

        let automatic = await checker.check(.automatic)
        XCTAssertEqual(automatic, .disabled)
        XCTAssertTrue(fetcher.requests.isEmpty)

        _ = await checker.check(.manual)
        XCTAssertEqual(fetcher.requests.count, 1, "關閉自動檢查仍可手動檢查")
    }

    func testConcurrentChecksShareOneRequest() async {
        fetcher.responses = [.ok(tag: "v1.2.0")]
        fetcher.delayNanoseconds = 50_000_000
        let checker = makeChecker()
        async let first = checker.check(.automatic)
        async let second = checker.check(.manual)
        let results = await [first, second]
        XCTAssertEqual(fetcher.requests.count, 1)
        XCTAssertEqual(results.count, 2)
    }

    func testSettingsPersistAndDefaultToAutoCheckOn() {
        XCTAssertTrue(settings.autoCheckEnabled)
        XCTAssertNil(settings.skippedVersion)
        XCTAssertNil(settings.lastCheckedAt)
        XCTAssertNil(settings.cache)

        let release = UpdateRelease(version: SemanticVersion("1.4.0")!, tagName: "v1.4.0", body: "x",
                                    htmlURL: "https://github.com/kay5124/EasyCopyPaste/releases/tag/v1.4.0")
        settings.autoCheckEnabled = false
        settings.skippedVersion = SemanticVersion("1.4.0")
        settings.lastCheckedAt = fixedNow
        settings.cache = UpdateCache(etag: "\"z\"", release: release)

        let reloaded = UpdateSettingsStore(storage: storage)
        XCTAssertFalse(reloaded.autoCheckEnabled)
        XCTAssertEqual(reloaded.skippedVersion, SemanticVersion("1.4.0"))
        XCTAssertEqual(reloaded.lastCheckedAt, fixedNow)
        XCTAssertEqual(reloaded.cache, UpdateCache(etag: "\"z\"", release: release))

        reloaded.skippedVersion = nil
        XCTAssertNil(UpdateSettingsStore(storage: storage).skippedVersion)
    }

    func testCorruptStoredValuesFallBackToDefaults() {
        storage.setData(Data("garbage".utf8), forKey: UpdateSettingsStore.autoCheckKey)
        storage.setData(Data("garbage".utf8), forKey: UpdateSettingsStore.cacheKey)
        XCTAssertTrue(settings.autoCheckEnabled)
        XCTAssertNil(settings.cache)
    }

    func testSummaryIsNilForEmptyBodyAndLimitsLines() {
        let empty = UpdateRelease(version: SemanticVersion(major: 2), tagName: "v2.0.0", body: "  \n\n", htmlURL: "")
        XCTAssertNil(empty.summary())
        let long = UpdateRelease(version: SemanticVersion(major: 2), tagName: "v2.0.0", body: "a\nb\nc\nd\ne\nf", htmlURL: "")
        XCTAssertEqual(long.summary(maxLines: 3), "a\nb\nc")
    }
}

final class StubUpdateFetcher: UpdateHTTPFetching {
    var responses: [UpdateHTTPResponse] = []
    var error: Error?
    var delayNanoseconds: UInt64 = 0
    private(set) var requests: [URLRequest] = []

    func fetch(_ request: URLRequest) async throws -> UpdateHTTPResponse {
        requests.append(request)
        if delayNanoseconds > 0 { try await Task.sleep(nanoseconds: delayNanoseconds) }
        if let error { throw error }
        guard !responses.isEmpty else { throw URLError(.cannotConnectToHost) }
        return responses.removeFirst()
    }
}

extension UpdateHTTPResponse {
    static func ok(tag: String, etag: String? = nil, body: String? = nil, draft: Bool = false, prerelease: Bool = false,
                   htmlURL: String? = nil) -> UpdateHTTPResponse {
        var payload: [String: Any] = [
            "tag_name": tag,
            "html_url": htmlURL ?? "https://github.com/kay5124/EasyCopyPaste/releases/tag/\(tag)",
            "name": "EasyCopyPaste \(tag)",
            "draft": draft,
            "prerelease": prerelease,
            "published_at": "2026-12-18T08:03:29Z",
        ]
        if let body { payload["body"] = body }
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return UpdateHTTPResponse(statusCode: 200, etag: etag, body: data)
    }
}
