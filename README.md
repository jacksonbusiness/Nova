# NOVA

NOVA is a native macOS application written in Swift and SwiftUI, targeting macOS 14 (Sonoma) and later.

> **Status:** Session engine, scheduling, presets, history, notifications, low-battery warnings, a menu bar popover with presets, and an interactive weekly timeline are implemented and unit-tested. Several parts are not verified on hardware, and the AI Guardian integration is partial. See [docs/FEATURES.md](docs/FEATURES.md) for the exact status of each feature.

## Principles

- **Native first.** Swift and SwiftUI, built on supported Apple APIs only.
- **Honest about platform limits.** NOVA cannot keep a closed Mac awake except through its experimental, opt-in lid-closed mode, which uses an undocumented `pmset` setting and a one-time administrator approval. Nothing in this project should claim more than that. See [docs/PLATFORM_CONSTRAINTS.md](docs/PLATFORM_CONSTRAINTS.md).
- **Private by default.** No network access, no telemetry. See [docs/PRIVACY.md](docs/PRIVACY.md).
- **Production quality.** Tested, documented, and reviewed before merge.

## Requirements

- macOS 14.0 or later (deployment target)
- NOVA is distributed without an Apple Developer ID, so macOS shows an "unidentified developer" warning. Open it with Control-click › Open the first time.
- Xcode 27.3 or later for local builds (full Xcode, not Command Line Tools alone). CI is pinned to Xcode 26.6 on macOS 26; that pin has not been run yet. See [docs/TESTING.md](docs/TESTING.md).

## What NOVA does

- **Keep awake now**: a session from 15 minutes to 24 hours, with the display on or allowed to sleep.
- **Schedules**: keep awake only inside windows you set, including overnight and across daylight saving time.
- **Presets**: Work, Downloading, Presenting, and Development, or your own. Start one from the main window or the menu bar.
- **Battery protection and warnings**: stop a session at a low battery (optional), and warn when the battery is low.
- **Notifications**: each kind of event has its own switch. NOVA asks for permission only when you turn one on.
- **Lid-closed mode (experimental)**: keep the Mac awake with the lid closed. It needs a one-time administrator approval, uses an undocumented macOS setting, and turns off automatically at a time limit, at a low battery, when the Mac gets hot, and when NOVA quits. See [docs/USER_GUIDE.md](docs/USER_GUIDE.md).
- **AI Guardian**: off by default. Not connected to any AI agent yet.

NOVA makes no network connections and collects no data. See [docs/PRIVACY.md](docs/PRIVACY.md).

## Build and run

```bash
# Build and test the application
xcodebuild -project NOVA.xcodeproj -scheme NOVA -destination 'platform=macOS' test

# Test the core and system package
cd Packages/NOVAKit && swift test && cd -

# Run the app from the command line
xcodebuild -project NOVA.xcodeproj -scheme NOVA -destination 'platform=macOS' -derivedDataPath build build
open build/Build/Products/Debug/NOVA.app
```

Or open `NOVA.xcodeproj` in Xcode and press Run. See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for details.

## Repository layout

```
App/              Application target: entry point, app delegate, dependency container, views, entitlements
AppTests/         Application unit tests
UITests/          UI tests (informational in CI)
Packages/NOVAKit  Swift package: NOVACore (pure logic) and NOVASystem (OS adapters), with their tests
NOVA.xcodeproj    Application project and shared scheme
Validation/       Technical spikes and reproducible checks
docs/             Architecture, platform constraints, privacy, security, testing, and feature status
.github/          CI workflow and issue and pull request templates
CHANGELOG.md      Release notes (Keep a Changelog format)
CONTRIBUTING.md   How to contribute
SECURITY.md       How to report vulnerabilities
LICENSE           MIT License
```

## Documentation

- [Progress and changelog notes](docs/PROGRESS.md): what is built, what is verified, and what is not yet
- [Feature status](docs/FEATURES.md): implemented, partial, and not implemented, with the verification behind each
- [User guide](docs/USER_GUIDE.md): how to use NOVA and its limits
- [Architecture](docs/ARCHITECTURE.md): decisions and open items
- [Platform constraints](docs/PLATFORM_CONSTRAINTS.md): what NOVA can and cannot do on macOS
- [Privacy](docs/PRIVACY.md) and [security model](docs/SECURITY.md)
- [Testing](docs/TESTING.md): what is automated, what is not, and how to run it
- [Installation](docs/INSTALLATION.md) and [development workflow](docs/DEVELOPMENT.md)
- [Distribution preparation](docs/DISTRIBUTION.md): Developer ID, notarization, and sandbox requirements (not yet executed)
- [Technical and manual validation](docs/TECHNICAL_VALIDATION.md): spike results, measurements, and the manual checklist
- [Contributing](CONTRIBUTING.md) and [Security policy](SECURITY.md)

## License

Released under the [MIT License](LICENSE).
