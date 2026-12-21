<p align="right"><a href="README.md">繁體中文</a> | English</p>

<p align="center">
  <img src="docs/images/logo.png" width="128" height="128" alt="EasyCopyPaste app icon">
</p>

<h1 align="center">EasyCopyPaste</h1>

<p align="center">
  <strong>Shoot a burst of screenshots, copy them all with one shortcut, paste straight into any chat.</strong><br>
  A native macOS menu bar app. Screenshots and clipboard are handled 100% locally, with zero telemetry and no Accessibility permission.<br>
  The only network request is the built-in update check (GitHub Releases, every 10 minutes, can be turned off in Settings), which looks up the latest version number.
</p>

<p align="center">
  <a href="https://github.com/kay5124/EasyCopyPaste/actions/workflows/ci.yml"><img src="https://github.com/kay5124/EasyCopyPaste/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111111?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/SwiftPM-ready-F05138?logo=swift&logoColor=white" alt="Swift Package Manager">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-3B82F6" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/Accessibility%20permission-not%20required-22A06B" alt="No Accessibility permission required">
</p>

<p align="center">
  <img src="docs/images/panel-dark.png" width="400" alt="Floating thumbnail panel in dark mode: four history captures numbered #1 to #4 in capture order, two selected">
  &nbsp;
  <img src="docs/images/panel-light.png" width="400" alt="Floating thumbnail panel in light mode: four history captures numbered #1 to #4, with a Delete All button above">
</p>

> [!NOTE]
> The interface is currently in Traditional Chinese. English localization is the top item on the [roadmap](#roadmap) and contributions are very welcome.

## Why EasyCopyPaste?

Sharing several screenshots in a chat usually means: take one, switch apps, paste, switch back, repeat. EasyCopyPaste turns that into a single flow:

1. **Capture in bursts.** Every screenshot lands in the current batch and is copied to the clipboard right away.
2. **Copy the whole batch.** Press <kbd>⌥</kbd><kbd>⇧</kbd><kbd>A</kbd> and every screenshot from the batch is placed on the clipboard, oldest first.
3. **Paste with <kbd>⌘</kbd><kbd>V</kbd>.** Your chat app receives all of them at once, and the batch is archived automatically so the next burst starts clean.

It never simulates key presses and never reads your clipboard history. It only *writes* to the clipboard when you ask it to, so it needs no Accessibility permission, only Screen Recording, which every screenshot tool needs.

## Features

- **Three capture modes**
  - **Full screen**: captures the display under your mouse pointer, so external monitors work as expected.
  - **Focused window**: captures the frontmost app's window, and never the EasyCopyPaste panel or HUD.
  - **Region**: interactive selection. Pressing <kbd>Esc</kbd> cancels cleanly without leaving an empty record or file.
- **Current batch with auto-archive.** New captures join the batch. Copying the batch archives it while keeping everything in history, so you can paste or drag it again later.
- **Clipboard only, never steals focus.** A single image is written as both PNG data and a file URL; multiple images are written as file URLs in capture order. Toasts are shown in a non-activating HUD.
- **Floating thumbnail panel** (<kbd>⌥</kbd><kbd>⇧</kbd><kbd>E</kbd>). A non-activating `NSPanel` with batch and history tabs. Drag one or several thumbnails straight into any chat app or editor that accepts dropped image files; each thumbnail is a real PNG file URL. Clicking anywhere outside the panel closes it.
  - **Opens on the screen you're using.** Each time it opens, the panel appears on the screen of the frontmost window (external monitors included). When opened from the menu bar, it appears on the screen whose menu bar you clicked. Your custom panel size is kept.
  - **Capture order numbers.** Each thumbnail shows `#1` (oldest) to `#N` (newest) in its lower-left corner, matching the paste order of Copy All, Copy Selected, and multi-item drag. The batch tab numbers only the current batch; the history tab numbers every capture.
- **Zoomed preview and annotation editor.** Double-click a thumbnail, click the expand button in its top-right corner, choose "Preview & Edit" from the right-click menu, press <kbd>Space</kbd> with thumbnails selected, or pick "Edit Latest Screenshot…" from the menu bar. The editor opens centered on the screen you're using and hides the thumbnail panel so it never covers the canvas.
  - **Zoom and browse.** Fit to window, 100% actual size, <kbd>⌘</kbd><kbd>+</kbd> / <kbd>⌘</kbd><kbd>−</kbd>, pinch, or <kbd>⌘</kbd> + scroll wheel; when zoomed in, scroll or hold <kbd>Space</kbd> and drag to pan. The top bar shows `#N`, capture time and source; <kbd>←</kbd> / <kbd>→</kbd> moves to the previous or next capture.
  - **11 annotation tools.** Select/move, pen, highlighter, arrow, rectangle, ellipse, line, text (works with input methods such as Chinese, supports multiple lines, and sits on a backdrop that stays readable on light and dark screenshots), mosaic (real pixelation that can't be undone once saved), numbered steps (auto-incrementing 1, 2, 3…), and crop (drag edges and corners, live pixel size). An 8-color high-contrast palette and thin/medium/thick sizes control both stroke width and text size; select an existing annotation and pick a color or size to restyle it.
  - **Undo and save.** Full undo/redo (including move, delete, clear all and crop). Output always uses the original pixel size (Retina captures stay 2x with their original DPI). "Save & Copy" overwrites the capture (same item, same `#N`, thumbnail refreshes right away) and puts it on the clipboard; "Save as New" keeps the original and adds the result to the current batch; "Copy" only writes the clipboard. If you have unsaved edits, closing or switching captures asks first.
- **Select, copy, delete.** Multi-select with click, <kbd>⌘</kbd><kbd>A</kbd>, <kbd>⌘</kbd><kbd>C</kbd>, and <kbd>⌫</kbd>, plus a right-click menu. Both tabs show a "Delete All" button that asks for confirmation: in the batch tab it deletes only the current batch (archived history stays), in the history tab it deletes every capture. Deleting a record also deletes its PNG file.
- **Automatic retention.** Keep the newest *N* captures (default 20, range 5 to 200). Older captures and their files are removed automatically, including when you lower the limit.
- **Customizable global shortcuts** with conflict detection and per-shortcut or global reset to defaults.
- **Update check (optional).** By default, the app asks GitHub Releases for the latest version number every 10 minutes (with ETag support, so unchanged results don't count against the rate limit). When a new version is out, the top of the menu shows "New version — Download…", and Settings shows the release notes with buttons to open the download page or skip that version. You can also check anytime from the menu. It only opens the release page in your browser; it never downloads or replaces the app by itself.

<p align="center">
  <img src="docs/images/editor-dark.png" width="720" alt="Preview and edit window in dark mode: annotation tools on the left, a canvas with a mosaic-covered sidebar, a red box with step numbers 1 and 2, an arrow and a text note, and the color palette, size picker and Save & Copy button at the bottom">
</p>

<p align="center">
  <img src="docs/images/settings.png" width="520" alt="Settings window with retention limit, global shortcuts, capture folder, permission status and software update">
</p>

## Keyboard Shortcuts

| Action | Default shortcut |
| --- | --- |
| Capture full screen (display under the pointer) | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>1</kbd> |
| Capture focused window | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>2</kbd> |
| Capture region (<kbd>Esc</kbd> to cancel) | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>3</kbd> |
| Copy latest screenshot | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>V</kbd> |
| Copy current batch and archive it | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>A</kbd> |
| Show or hide the thumbnail panel | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>E</kbd> |

Shortcuts inside the preview and edit window (single-letter tools and arrow keys are ignored while you're typing text):

| Action | Shortcut |
| --- | --- |
| Select/move, pen, highlighter, arrow, rectangle, ellipse, line, text, mosaic, step, crop | <kbd>V</kbd> <kbd>P</kbd> <kbd>H</kbd> <kbd>A</kbd> <kbd>R</kbd> <kbd>O</kbd> <kbd>L</kbd> <kbd>T</kbd> <kbd>M</kbd> <kbd>N</kbd> <kbd>C</kbd> |
| Previous / next capture | <kbd>←</kbd> / <kbd>→</kbd> |
| Zoom in / out / fit to window | <kbd>⌘</kbd><kbd>+</kbd> / <kbd>⌘</kbd><kbd>−</kbd> / <kbd>⌘</kbd><kbd>0</kbd> |
| Pan | Hold <kbd>Space</kbd> and drag |
| Undo / redo | <kbd>⌘</kbd><kbd>Z</kbd> / <kbd>⇧</kbd><kbd>⌘</kbd><kbd>Z</kbd> |
| Delete selected annotation | <kbd>⌫</kbd> |
| Confirm text | <kbd>⌘</kbd><kbd>↵</kbd> or click an empty spot on the canvas |
| Apply / cancel crop | <kbd>↵</kbd> / <kbd>Esc</kbd> |
| Save & Copy / Copy | <kbd>⌘</kbd><kbd>S</kbd> / <kbd>⌘</kbd><kbd>C</kbd> |
| Close | <kbd>Esc</kbd> or <kbd>⌘</kbd><kbd>W</kbd> |

Hold <kbd>⇧</kbd> while drawing a rectangle or ellipse to make a square or circle, or while drawing a line or arrow to snap to 45° angles.

All global shortcuts can be changed in **Settings**. Shortcuts are registered with Carbon `RegisterEventHotKey`, which does not require the Accessibility permission. Some macOS versions refuse to register shortcuts that use only <kbd>⌥</kbd> or <kbd>⌥</kbd><kbd>⇧</kbd>; if that happens, Settings shows the error and you can add <kbd>⌃</kbd> or <kbd>⌘</kbd>.

## Installation

### Build and install from source (recommended)

Requirements: macOS 14 Sonoma or later and Xcode 15.3 or later (Swift 5.10 or later).

```bash
git clone https://github.com/kay5124/EasyCopyPaste.git
cd EasyCopyPaste
bash scripts/install-app.sh
```

`install-app.sh` builds a release binary, assembles and signs `EasyCopyPaste.app`, installs it to `/Applications`, registers it with Spotlight, and launches it. Use `INSTALL_DIR=~/Applications` to install for your user only.

To only build the bundle without installing:

```bash
bash scripts/build-app.sh   # produces dist/EasyCopyPaste.app
```

### Screen Recording permission and code signing

The first capture asks for **Screen Recording** permission in *System Settings › Privacy & Security › Screen Recording*. Quit and reopen the app after granting it.

macOS ties this permission to the app's code signature:

- If your keychain has an **Apple Development** certificate (any free Apple ID signed into Xcode provides one), the scripts use it automatically. The signature stays stable, so rebuilding keeps the permission.
- Otherwise the app is **ad-hoc signed** and macOS treats every rebuild as a new app, so you need to grant the permission again. Set `SIGN_IDENTITY="Your Identity"` to choose a certificate explicitly.

### Prebuilt releases

Tagged versions publish `EasyCopyPaste-vX.Y.Z-macos.zip` and `SHA256SUMS.txt` on the [Releases](https://github.com/kay5124/EasyCopyPaste/releases) page. These builds are ad-hoc signed and not notarized, so on first launch right-click the app and choose **Open**, or run:

```bash
xattr -dr com.apple.quarantine /Applications/EasyCopyPaste.app
```

A notarized build and a Homebrew Cask are planned.

## Architecture

| Module | Responsibility | Tested by |
| --- | --- | --- |
| `EasyCopyPasteCore` | Pure, dependency-injected logic: `CaptureStore` (history, batch, retention, `index.json` persistence and self-healing), `PasteboardService` and `ClipboardActions` (clipboard contract), `HotKeyConfiguration` (defaults, conflicts, persistence), `WindowLocator` and `DisplayLocator` (target selection), `ScreenCaptureCommand` (`screencapture` arguments), `SemanticVersion` and `UpdateChecker` (version comparison, GitHub Releases lookup with ETag caching, skip and notification rules, download URL allowlist), `AnnotationDocument` and `AnnotationRenderer` (annotations, selection, crop, undo/redo, full-resolution rendering and mosaic). | XCTest (`Tests/EasyCopyPasteCoreTests`), using temporary directories and in-memory fakes |
| `EasyCopyPaste` | AppKit and SwiftUI shell: menu bar item, Carbon hotkeys, HUD, floating panel with multi-item `NSDraggingSource`, preview and edit window, settings window, update check scheduling and prompts, `screencapture` process runner, `os.Logger` diagnostics. | Build checks plus manual verification; `--render-previews` renders the UI off-screen |

Data lives in `~/Library/Application Support/EasyCopyPaste/` (`captures/*.png` and `index.json`). Settings live in `UserDefaults`.

## Development & Testing

```bash
swift build          # debug build
swift test           # unit tests for EasyCopyPasteCore
bash scripts/build-app.sh
```

Diagnostic logs (shortcut registration, received shortcuts, `screencapture` exit codes):

```bash
/usr/bin/log show --last 10m --predicate 'subsystem == "app.easycopypaste"'
```

Render the UI to PNG files without opening windows or registering shortcuts, which is useful for reviewing UI changes (add `--sample-data` to use neutral mock captures in a temporary folder instead of your real screenshots):

```bash
dist/EasyCopyPaste.app/Contents/MacOS/EasyCopyPaste --render-previews /tmp/ecp-previews --sample-data
```

Regenerate the README screenshots (always from mock captures; writes only `panel-light.png`, `panel-dark.png` and `editor-dark.png`):

```bash
dist/EasyCopyPaste.app/Contents/MacOS/EasyCopyPaste --render-readme-images docs/images
```

Exercise the editor end to end without opening windows or touching the system clipboard: multi-display placement, Save & Copy, Save as New, Copy and thumbnail refresh run against mock captures in a temporary folder. Results go to `verify-report.txt`, and the command exits with 0 only if every check passes:

```bash
dist/EasyCopyPaste.app/Contents/MacOS/EasyCopyPaste --verify-editor /tmp/ecp-verify
```

## Contributing

Bug reports, ideas, and pull requests are all welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) for the development setup, architecture boundaries, and the pull request checklist, and follow our [Code of Conduct](CODE_OF_CONDUCT.md). For security issues, see [SECURITY.md](SECURITY.md).

### Roadmap

Contributions in these areas are especially appreciated:

- [ ] English UI and a localization pipeline (String Catalog)
- [ ] Homebrew Cask and notarized releases
- [ ] Launch at login (`SMAppService`)
- [ ] Optional, opt-in auto-paste for users who are willing to grant Accessibility
- [ ] Capture all displays at once

## License

EasyCopyPaste is released under the [MIT License](LICENSE).
