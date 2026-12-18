# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.1.1] - 2026-12-19

### 修正

- 修正截圖完成後「已截圖並複製」HUD 與縮圖預覽在原生全螢幕空間（Obsidian、Chrome、T3 Code 等）中不顯示的問題：改為每次顯示建立新提示視窗並移除 `.stationary`、提高視窗層級至 `.popUpMenu`，不再被系統鎖在非作用中空間。
- 修正連續快速截圖時，前一次 HUD 淡出動畫完成回呼誤關新提示的競態條件，並補齊世代控制與多螢幕定位單元測試。
- 修正 `scripts/install-app.sh` 在 macOS 內建 bash 下的變數展開錯誤，以及發版流程自動從 `CHANGELOG.md` 帶入該版本更新內容（缺少說明時阻擋發版）。

## [1.1.0] - 2026-12-18

### Added

- Automatic update check: on by default, checks GitHub Releases once at launch and then every 10 minutes; can be turned off in Settings, which stops the timer immediately. Uses `ETag` / `If-None-Match`, so a `304 Not Modified` reuses the cached result and doesn't count against GitHub's rate limit. Drafts and prereleases are ignored.
- "Check for Updates…" in the menu bar, and a "Software Update" section in Settings showing the current version, last check time or status, a "Check Now" button, and a new-version card with release notes, "Open Download Page", and "Skip This Version".
- When a new version is available, the top of the menu bar menu shows "New version vX.Y.Z — Download…" and the menu bar icon gets a small dot. A background check shows the HUD at most once per version per launch, and stays quiet for skipped versions; a newer release clears the skip automatically.
- The download page only opens for `https://github.com/kay5124/EasyCopyPaste/...` URLs; anything else falls back to the Releases page.
- `SemanticVersion` (numeric comparison, so `1.10.0 > 1.2.0`) and `UpdateChecker` in `EasyCopyPasteCore`, with XCTest coverage.

### Changed

- Privacy wording in README, SECURITY, and CONTRIBUTING: screenshots and clipboard stay 100% local with zero telemetry; the optional update check is the only network request.

## [1.0.0] - 2026-12-18

### Added

- Native macOS menu bar app (`LSUIElement`), built with Swift Package Manager, SwiftUI, and AppKit.
- Three capture modes, available from global shortcuts, the menu bar, and the thumbnail panel:
  - Full screen of the display under the mouse pointer (`⌥⇧1`)
  - Focused window of the frontmost app, excluding EasyCopyPaste's own panel and HUD (`⌥⇧2`)
  - Interactive region selection; `Esc` cancels without leaving an empty record (`⌥⇧3`)
- Current batch: every capture joins the batch and is copied to the clipboard immediately.
- Copy latest screenshot (`⌥⇧V`) and copy the whole batch in capture order, then archive it (`⌥⇧A`).
- Clipboard contract: a single image is written as PNG data plus a file URL; multiple images are written as file URLs.
- Floating, non-activating thumbnail panel (`⌥⇧E`) with batch and history tabs, multi-select, multi-file drag and drop, copy, delete, and a confirmed "clear history". The panel closes when you click outside it.
- Retention limit (default 20, range 5 to 200) that deletes the oldest captures and their files automatically.
- Settings window: retention limit, customizable global shortcuts with conflict detection and reset to defaults, capture folder shortcut, and Screen Recording permission status.
- `index.json` persistence with self-healing when capture files are deleted outside the app.
- Non-activating HUD notifications that never steal focus.
- Diagnostic logging via `os.Logger` (subsystem `app.easycopypaste`).
- `scripts/build-app.sh` to build a signed `.app` bundle (Apple Development certificate when available, ad-hoc otherwise), and `scripts/install-app.sh` to install it to `/Applications` and register it with Spotlight.
- XCTest suite for `EasyCopyPasteCore`, GitHub Actions CI, and a tag-triggered release workflow.

[Unreleased]: https://github.com/kay5124/EasyCopyPaste/compare/v1.1.1...HEAD
[1.1.1]: https://github.com/kay5124/EasyCopyPaste/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/kay5124/EasyCopyPaste/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/kay5124/EasyCopyPaste/releases/tag/v1.0.0
