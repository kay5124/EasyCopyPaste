# Contributing to EasyCopyPaste

Thanks for taking the time to contribute! Bug reports, feature ideas, documentation fixes, and code are all welcome.

By participating you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md). Please report security issues privately as described in [SECURITY.md](SECURITY.md), not in public issues.

## Before you start

- **Bugs:** search [existing issues](https://github.com/kay5124/EasyCopyPaste/issues) first, then open one with the *Bug report* form. Diagnostic logs help a lot (see below).
- **Features:** open a *Feature request* first for anything larger than a small fix, so we can agree on the approach before you spend time on it.
- **Small fixes** (typos, docs, obvious bugs) can go straight to a pull request.

## Development setup

Requirements:

- macOS 14 Sonoma or later
- Xcode 15.3 or later (Swift 5.10 or later), with the command line tools selected (`xcode-select -p`)

```bash
git clone https://github.com/kay5124/EasyCopyPaste.git
cd EasyCopyPaste
swift build
swift test
bash scripts/install-app.sh   # build, sign, install to /Applications and launch
```

Screen Recording permission is tied to the code signature. If you have an *Apple Development* certificate in your keychain, the scripts sign with it and the permission survives rebuilds; otherwise every rebuild is ad-hoc signed and you will need to grant the permission again. See the README for details.

## Architecture boundaries

The project has two targets. Keep the boundary clean:

| Target | What belongs here | Rules |
| --- | --- | --- |
| `EasyCopyPasteCore` | Business logic: capture history, batch and archiving, retention, persistence, clipboard contract, shortcut configuration, window and display selection, `screencapture` arguments. | No AppKit or SwiftUI UI code. Depend on protocols (`FileSystem`, `PasteboardWriting`, `KeyValueStoring`, `WindowListProviding`) so everything is testable. **Every behavior change needs an XCTest.** |
| `EasyCopyPaste` | The app shell: menu bar, Carbon hotkeys, HUD, floating panel, drag and drop, settings window, process execution, logging. | Keep views thin; move decisions into `EasyCopyPasteCore` when they can be tested. |

Project principles that pull requests should respect:

- **Never simulate key presses or require the Accessibility permission** by default. Any opt-in feature that needs it must be clearly labeled and off by default.
- **No new network requests.** Screenshots and clipboard contents stay 100% local, with zero telemetry. The only network request is the optional update check (`UpdateChecker`, GitHub Releases version lookup, can be turned off in Settings); don't add others, and never send captures or personal data.
- **Never read clipboard history.** The app only writes to the clipboard when the user asks.
- **Don't steal focus.** Panels and HUDs stay non-activating.

## Verifying your change

Run these before opening a pull request. CI runs the same commands on every pull request.

```bash
swift build
swift test
SIGN_IDENTITY=- bash scripts/build-app.sh
```

Before merging, check **Build, test and package** on the latest pull request commit.
Confirm that the build, tests, ad-hoc signing, ZIP and artifact upload all succeeded.
Download the ZIP from that run’s artifacts. Publishing a release is a separate tag-triggered workflow.

For UI changes, render the interface off-screen and attach before and after screenshots to your pull request:

```bash
dist/EasyCopyPaste.app/Contents/MacOS/EasyCopyPaste --render-previews /tmp/ecp-previews
```

For behavior that only shows up at runtime (shortcuts, capture, drag and drop), check the diagnostic log:

```bash
/usr/bin/log show --last 10m --predicate 'subsystem == "app.easycopypaste"'
```

For changes to the preview and edit window, also run the end-to-end self-check (mock captures, private pasteboard, no visible windows; exits non-zero on any failure):

```bash
dist/EasyCopyPaste.app/Contents/MacOS/EasyCopyPaste --verify-editor /tmp/ecp-verify
```

The README panel and editor screenshots in `docs/images/` are generated from neutral mock captures with `dist/EasyCopyPaste.app/Contents/MacOS/EasyCopyPaste --render-readme-images docs/images` (run it from the `.app` so the header shows the real app icon). Never commit real screenshots that could contain personal information.

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>: <short summary in the imperative mood>
```

Common types: `feat`, `fix`, `docs`, `refactor`, `test`, `ci`, `chore`. A `fix:` should come with a regression test whenever the bug is reproducible in `EasyCopyPasteCore`.

## Pull request checklist

- [ ] The change is focused on one topic, and the description explains *why*.
- [ ] `swift build`, `swift test`, and `SIGN_IDENTITY=- bash scripts/build-app.sh` pass locally.
- [ ] New or changed logic in `EasyCopyPasteCore` has XCTest coverage.
- [ ] UI changes include screenshots (light and dark mode when relevant).
- [ ] README, README.en, and CHANGELOG are updated when user-facing behavior changes.
- [ ] No new Accessibility, network, or clipboard-reading behavior (or it is opt-in and documented).

## Releasing (maintainers)

1. Update `CHANGELOG.md` and move items from *Unreleased* to the new version.
2. Tag the release: `git tag v1.2.3 && git push origin v1.2.3`.
3. The *Release* workflow builds the app, attaches `EasyCopyPaste-v1.2.3-macos.zip` and `SHA256SUMS.txt`, and publishes a GitHub Release.
