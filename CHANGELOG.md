# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.3.0] - 2026-12-21

### 新增

- **截圖放大預覽與標註編輯**：雙擊縮圖、縮圖右上角放大按鈕、右鍵「放大預覽與編輯」、勾選後按空白鍵，或選單列「編輯最新截圖…」開啟編輯視窗；視窗開在目前焦點螢幕中央並自動收起縮圖面板。支援符合視窗／100%／⌘+⌘−／雙指與 ⌘＋滾輪縮放、空白鍵拖曳平移、←→ 切換上一張／下一張。
- **11 種標註工具**：選取移動、畫筆、螢光筆、箭頭、矩形、橢圓、直線、文字（支援中文輸入法與多行）、馬賽克（真正像素化）、步驟序號（自動遞增）、裁切；8 色調色盤與細／中／粗三檔，完整復原／重做與清除全部。
- **原解析度存檔與剪貼簿**：「儲存並複製」覆寫原截圖（同一張、`#N` 不變、縮圖立即更新）、「另存為新張」加入本次批次、「複製」只寫剪貼簿；Retina 截圖維持 2x 與原 DPI。有未儲存編輯時關閉或切換前會先詢問。
- 開發用 `--verify-editor` 自我檢查（假資料、私有剪貼簿、不開視窗）與編輯器離屏預覽圖。

## [1.2.0] - 2026-12-21

### 新增

- **縮圖面板跟隨目前焦點螢幕**：每次開啟縮圖面板會依前景視窗所在螢幕（無前景視窗時退回主螢幕／滑鼠螢幕）自動定位；從選單列開啟時優先出現在點擊的該顆螢幕。已在目標螢幕上時保留原位，切換螢幕時移至右上角可視區並保留使用者調整過的尺寸；截圖暫時收起後放回原位。
- **縮圖拍攝順序編號**：每張縮圖左下角固定顯示 `#1`（最早拍）至 `#N`（最新拍）編號，與批次複製及多張拖曳的貼上順序一致，刪除中間項目後自動連號，並納入螢幕閱讀器朗讀。
- **預設顯示「刪除全部」按鈕**：「本次批次」與「全部歷史」兩個分頁未選取項目時皆直接顯示紅色「刪除全部」按鈕，點擊後以行內二次確認防誤刪（批次頁只刪本次批次、不動已歸檔歷史；歷史頁清空全部）。

### 改善

- 修正「確認刪除」按鈕在非作用中面板顯示為白字不易辨識的問題，以及面板最小寬度（340px）下縮圖時間戳折行問題。
- 更新雙語 README 說明與去敏假截圖預覽（新增 `--sample-data` 與 `--render-readme-images` 離屏產圖模式）。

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

[Unreleased]: https://github.com/kay5124/EasyCopyPaste/compare/v1.3.0...HEAD
[1.3.0]: https://github.com/kay5124/EasyCopyPaste/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/kay5124/EasyCopyPaste/compare/v1.1.1...v1.2.0
[1.1.1]: https://github.com/kay5124/EasyCopyPaste/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/kay5124/EasyCopyPaste/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/kay5124/EasyCopyPaste/releases/tag/v1.0.0
