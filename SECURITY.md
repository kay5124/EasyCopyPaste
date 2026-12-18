# Security Policy

## Supported versions

Only the latest release receives security fixes.

| Version | Supported |
| --- | --- |
| 1.x (latest) | ✅ |
| Older | ❌ |

## Reporting a vulnerability

**Please do not report security vulnerabilities in public issues, discussions, or pull requests.**

Report them privately through GitHub's [private vulnerability reporting](https://github.com/kay5124/EasyCopyPaste/security/advisories/new). Please include:

- A description of the issue and its impact
- Steps to reproduce, or a proof of concept
- The EasyCopyPaste version and macOS version you tested on

You can expect an initial response within 7 days. Once a fix is available, we will publish a GitHub Security Advisory and credit you unless you prefer to stay anonymous.

Public issues are fine for hardening ideas that do not describe an exploitable problem, for example "the capture folder could use stricter permissions".

## Privacy guarantees

EasyCopyPaste is designed to keep your screenshots on your Mac:

- **No network access.** The app makes no network requests: no analytics, telemetry, crash reporting, or update checks.
- **No clipboard reading.** The app only writes to the clipboard when you trigger a copy action. It never reads or stores clipboard history.
- **No Accessibility permission.** Global shortcuts use Carbon `RegisterEventHotKey`. The app never simulates key presses or observes your typing.
- **Local storage only.** Captures are saved as PNG files in `~/Library/Application Support/EasyCopyPaste/captures/` with an `index.json` alongside, and are deleted automatically according to your retention limit.
- **Only Screen Recording.** This permission is required by macOS for any screenshot tool, and is used only when you take a capture.

If you find behavior that contradicts any of these guarantees, please treat it as a security issue and report it privately.
