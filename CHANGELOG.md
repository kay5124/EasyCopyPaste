# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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

[Unreleased]: https://github.com/kay5124/EasyCopyPaste/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/kay5124/EasyCopyPaste/releases/tag/v1.0.0
