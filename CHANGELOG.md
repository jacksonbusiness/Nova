# Changelog

All notable changes to NOVA are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- Experimental, opt-in lid-closed keep-awake through one admin-approved sudo rule (`pmset -a disablesleep`, undocumented by Apple). Battery and heat safety, quit and watchdog restoration, and a setup screen. See PLATFORM_CONSTRAINTS.md section 8.
- Lid-closed time limit: 8 hours by default, with 1, 2, 4, 8, 12 hours, or no limit.
- A notification when lid-closed mode turns off, saying why: time limit, low battery, heat, quit, crash, or turned off by you. After a crash, the notice appears when NOVA next opens.

### Changed
- The App Sandbox is off (owner decision), so the sudo rule can be installed. NOVA still has no network entitlement.

### Added

- Project foundation: README, MIT license, contribution guidelines, security policy, architecture status, platform constraints, development workflow, issue and pull request templates, `.gitignore`, and `.editorconfig`.
- Technical validation of keep-awake, cleanup, power-state, battery-rule, and sandbox behavior, with reproducible scripts (`Validation/`).
- `NOVAKit` Swift package (`NOVACore`, `NOVASystem`) with XCTest suites, and a sandbox entitlements file.
- GitHub Actions workflow running the package tests and the application build and tests.
- Session model in `NOVACore`: a deterministic state machine (inactive, active, completed) with explicit end reasons, enforced maximum duration, idempotent stops, and rejected duplicate starts. Deadlines use a monotonic clock.
- `SessionController` in `NOVASystem`: the main-actor owner of the session and its system activity. Start rolls back if the activity fails. Expiry is scheduled from the monotonic deadline, with a heartbeat backstop, and wakes and power changes are re-checked. Termination ends the session with reason `quit`.
- Lifecycle observers for wake, termination, and power-source changes, wired in the app's composition root.
- `ActivityProviding.beginActivity` now throws, so the rollback contract is honest for future providers.
- SwiftUI interface: a dashboard window (status, remaining time, start and stop, display mode, duration up to 24 hours, power and battery protection status), a menu bar item with the same commands, and a settings window (battery protection toggle and threshold 5 to 50%, launch at login). All three share one session controller.
- Preferences persist settings only. No session is restored after relaunch.
- XCUITest target with end-to-end checks.
- Release hardening (Milestone 5): the dashboard refresh runs only while a session is active; power refreshes come from events, not polling; the numeric countdown respects Reduce Motion; picker labels are announced once; the CI workflow separates a required build-and-test job from an informational UI-test job; distribution preparation is documented in docs/DISTRIBUTION.md.
- Xcode project `NOVA.xcodeproj` (Swift 6, macOS 14 deployment target, App Sandbox with no network entitlement), with an application entry point, a dependency container (`AppEnvironment`), an empty main window, and a shared `NOVA` scheme.

### Fixed

- The main window showed an old placeholder, and five UI tests failed. Both came from a stale copy of the app registered with LaunchServices under the same bundle identifier. Builds now use only the default DerivedData location (docs/DEVELOPMENT.md).

### Changed

- The menu bar item opens a custom popover (`MenuBarExtra` with the `.window` style) instead of a command list. It shares the main window's controller.
- The main window has a NOVA header, a shared countdown dial, and a settings link.

### Added (expansion)

- Scheduling: multiple schedules with overnight windows, weekdays, weekends, and custom days; DST- and time-zone-aware evaluation; reconciliation on wake, clock changes, and edits; a weekly overview; persistence.
- One assertion coordinator shared by manual sessions and schedules, so there are no duplicate assertions and no cross-release.
- Presets: four built-in presets and user-defined presets, starting ordinary sessions.
- A local, bounded power activity history.
- Sidebar navigation: Overview, Scheduling, Presets, Activity, AI Guardian.
- AI Guardian: off by default; three permission modes; a tested decision engine. No agent integration is implemented yet.
- Documentation: FEATURES.md (implemented, partial, and not implemented), PRIVACY.md, SECURITY.md, USER_GUIDE.md, INSTALLATION.md, TESTING.md.

