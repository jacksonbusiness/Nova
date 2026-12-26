# Testing

## Automated suites

| Suite | What it covers | How to run |
|---|---|---|
| NOVACoreTests | Session state machine, durations, battery protection rule, low-battery warning policy, schedule evaluation (overnight, DST, time zones), presets, AI Guardian decision engine, Claude Code hook parsing, classification, and output, notification policy and gate | `cd Packages/NOVAKit && swift test` |
| NOVASystemTests | Assertion coordinator (union, release, failure rollback), schedule manager, session controller, shared-assertion integration, activity log, notification manager (authorization, denial, duplicates, delivery failure) | `cd Packages/NOVAKit && swift test` |
| NOVAAppTests | Dashboard and settings models, schedule editor and timeline draft validation, presets and the popover preset path, manual assertion failures, notification routing, AI Guardian state, history, rendering of views to images | `xcodebuild -project NOVA.xcodeproj -scheme NOVA -destination 'platform=macOS' test -only-testing:NOVAAppTests` |
| LidClosed (package) | Stop rules for battery and heat, exact sudo arguments, `pmset -g` parsing, sudoers text and username validation, watchdog decision, LaunchAgent plist. A fake runner covers permission probe, set and read-back, admin install and remove, cancelled prompt, heartbeat, watchdog passes. The generated admin script is checked with `sh -n`, and the rule with `visudo -cf`. None of these runs a real command as root. | `swift test` (package) |
| NOVAUITests | Main window shows the real dashboard at launch, start and stop, zero-duration validation, pickers, Settings toggle, closing the main window keeps the app running | `... test -only-testing:NOVAUITests` |

The package and app tests use fake clocks, fake schedulers, fake activity providers, and fake notification centers. None sleeps for the real clock, shows a permission dialog, or posts to the real Notification Center. DST and time-zone tests use fixed calendars and fixed dates. The Claude Code tests use mock payloads shaped like the documented hook input.

Exact counts change with each run. The result of the most recent full run is recorded in the release notes and the final verification report, not here.

## Not automated

- Opening the menu bar popover from a test. XCUITest cannot reliably open a `MenuBarExtra`.
- Dock click behaviour. The reopen path was checked by scripting a reopen request (see FEATURES.md), not inside XCUITest.
- The one-off launch failure. A launch UI test failed once with the main window absent and passed in later runs. Its cause is not identified (see FEATURES.md).
- Real sleep and wake, charger connection, battery discharge, launch at login across a login, and real notification delivery.
- Screenshots of the running app are captured with `screencapture` and a window ID. Rendered images from `RenderingTests` are not screenshots of the running app.

These are listed as manual checks in TECHNICAL_VALIDATION.md.

## Continuous integration

The workflow in `.github/workflows/ci.yml` runs on `macos-26` with Xcode 26.6 selected. It has not been run: running it needs a push. The UI job is informational and does not gate merges. If the pinned Xcode is missing from the image, the first step fails with a message.

## Known environment hazard

If the UI tests fail at their first step, check for a stale copy of NOVA registered with LaunchServices (DEVELOPMENT.md, "Build location rule"). This caused the earlier failures.

## Lid-closed mode: what the tests do not do

- They never run `pmset` or `sudo` for real, and never ask for an administrator password. The app's tests and UI tests use an inert runner, so they can't change this Mac's sleep setting.
- They do not close a lid, and they do not confirm that a closed Mac stays awake. That needs a physical test on each Mac.

