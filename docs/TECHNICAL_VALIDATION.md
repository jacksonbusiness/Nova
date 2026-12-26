# NOVA Technical Validation

This document records the technical spikes that must pass before the application is built. It separates three kinds of evidence:

- **[TESTED-LOCAL]**: executed on the development Mac, with the exact result recorded. Reproducible with [`Validation/spikes/run_local_checks.sh`](../Validation/spikes/run_local_checks.sh).
- **[DOC]**: based on Apple documentation or research. Not executed here.
- **[PHYSICAL]**: requires hardware actions (charger, lid, external display, or sleep observation). Not executed. A procedure is provided.

Anything not in one of these categories has not been verified.

## 1. Test environment (actual)

| Item | Value |
|------|-------|
| Machine | MacBook Pro, model `Mac17,9`, Apple M5 Pro, arm64 |
| OS | macOS 27.0.1 (build 26A434) |
| Swift | Apple Swift 6.3.3 (`swiftlang-6.3.3.1.3`), target `arm64-apple-macosx28.0` |
| Developer tools | Xcode 27.3 (build 27C47) installed at `/Applications/Xcode.app`, with SDK 27.3. Earlier validation in section 3 ran before Xcode was installed (Command Line Tools only). |
| Displays | Built-in display only. No external display connected. |
| Power at test time | Battery, 94–96% charge, discharging |
| Other activity | Pre-existing power assertions from other processes (for example `caffeinate` started by another user process, `coreaudiod`, `powerd`). These were left untouched. |

**Not tested:** macOS 14 (the deployment target), Intel Macs, external displays, lid closure, charger changes, and any real sleep observation. See section 6.

## 2. Results summary

| # | Spike | Result | Evidence |
|---|-------|--------|----------|
| 1 | `ProcessInfo` activity APIs compile in Swift 6 mode | **Pass** | [TESTED-LOCAL] `swiftc -swift-version 6 -strict-concurrency=complete` compiles and runs; token type `_NSActivityAssertion` |
| 2 | Tokens released on normal cleanup | **Pass** | [TESTED-LOCAL] `pmset -g assertions` shows 2 NOVA assertions while held, 0 after `endActivity` |
| 3 | Cleanup on unexpected termination | **Pass** (for the tested cases) | [TESTED-LOCAL] Process exit without `endActivity`, `fatalError`, SIGTERM, SIGKILL: 0 assertions remain afterward, in each case |
| 4 | Battery-state detection | **Pass** | [TESTED-LOCAL] IOPS reading matches `pmset -g batt` (source, charge, and time remaining) |
| 5 | Behavior when power source changes during an active session | **Partially tested.** Listener fires on IOPS change. Real AC↔battery transition is **not yet tested**. | [TESTED-LOCAL] listener fired during idle when the time estimate changed. [PHYSICAL] procedure in section 5.1. |
| 6 | Battery protection rule | **Pass** for rule logic with live reading. **Real threshold trigger is not yet tested** (requires discharge). | [TESTED-LOCAL] rule evaluated against live 95% and 94% readings. [PHYSICAL] procedure in section 5.3. |
| 7 | Sandbox permits every required operation | **Pass** for activities, power reads, and denial of network. Notifications not tested (require an app bundle). | [TESTED-LOCAL] sandboxed probe. See section 3.7. |

Additional verified facts:

- [TESTED-LOCAL] Display-sleep mode: the `idleDisplaySleepDisabled` option creates a `PreventUserIdleDisplaySleep` assertion. The system-only option creates only `PreventUserIdleSystemSleep`. Both modes behave as the architecture describes.
- [TESTED-LOCAL] The package's `ProcessInfoActivityProvider` and `PowerSourceReader` run correctly in a standalone harness (see section 4).

## 3. Detailed results

### 3.1 Spike 1: Compile check (Swift 6)

`activity_compile.swift` was compiled with `-swift-version 6 -strict-concurrency=complete`. It began and ended an activity with `.idleSystemSleepDisabled` and exited with code 0. No concurrency diagnostics were produced.

Limitation: this is a command-line binary, not an app. The app target will be checked again when Xcode is installed.

### 3.2 Spike 2: Normal release

`activity_hold end 3` was run. Assertions were checked at 1.5 seconds and after the process exited.

- During: 2 NOVA assertion lines (`PreventUserIdleSystemSleep` and `PreventUserIdleDisplaySleep`), owned by the test PID, with the reason string.
- After `endActivity`: 0 remain.

### 3.3 Spike 3: Unexpected termination

Each case was run with the activity held for 30 seconds, then the process was stopped in the stated way. Assertions were checked after 1 second.

| Case | Exit code | Assertions during | Assertions after |
|------|-----------|-------------------|------------------|
| Process exits without `endActivity` | 0 | 2 | 0 |
| Uncaught `fatalError` (crash) | 133 (SIGTRAP) | 2 | 0 |
| SIGTERM | 143 | 2 | 0 |
| SIGKILL | 137 | 2 | 0 |
| Sandboxed process, SIGKILL | not recorded | 2 | 0 |

**Conclusion:** The kernel releases process-owned power assertions when the process dies, including on crash and SIGKILL. NOVA cannot leave the Mac stuck awake after a crash. The app should still call `endActivity` on every normal path, so that the state is clean and reported accurately.

**Limit:** Tested for these cases only. Crashes inside a running app (with its run loop and possible hang) are expected to behave the same, but this has not been run in an app.

### 3.4 Spike 4: Battery-state detection

`power_probe snapshot` reads the power source with `IOPSGetProvidingPowerSourceType` and the internal battery's capacity with `IOPSGetPowerSourceDescription`.

| Reading | IOPS | `pmset -g batt` |
|---------|------|------------------|
| Source | Battery Power | Battery Power |
| Charge | 95% (at 03:52 UTC) | 95% |
| Charging | false | discharging |
| Time remaining | 640 min | 10:40 |

**Result: Pass.** The values match. Later reads (94%) also matched.

### 3.5 Spike 5: Power-source change (partial)

`power_probe watch 20` ran with no power change. The IOPS change callback fired once, when the time-to-empty estimate changed from 640 to 650 minutes.

**Result: the listener works. The AC↔battery transition is not yet tested.** See the physical procedure in section 5.1.

### 3.6 Spike 6: Battery protection rule

The rule is: end the session only when on battery power AND charge ≤ threshold. It never ends on AC or with an unknown source.

Checked against the live reading (battery, 95%):

| Threshold | Result | Expected |
|-----------|--------|----------|
| 97 | end | end (95 ≤ 97) |
| 95 | end | end (boundary) |
| 90 | continue | continue |
| 10 | continue | continue |
| AC (simulated, 5%), threshold 50 | continue | continue |

**Result: Pass for rule logic.** The AC case is a simulation, because the power source cannot be changed from here. The unit tests (`BatteryProtectionTests`) cover the same cases and the harness checks them; see section 4.

### 3.7 Spike 7: Sandbox

`sandbox_probe` was built with the App Sandbox entitlement and **no** network entitlement, and it was given an embedded bundle identifier (`com.jacksonbusiness.nova.spike` for the spike only).

| Operation | Result |
|-----------|--------|
| `beginActivity` / `endActivity` | Works. Assertions appear in `pmset` under the sandboxed PID and are released. |
| IOPS power-source read | Works (Battery Power). |
| TCP connect (to 127.0.0.1:9, local only) | Denied with `EPERM` (Operation not permitted). The sandbox enforces the missing network entitlement. |
| SIGKILL during activity | Assertions released. |

**Finding:** A sandboxed command-line binary without an embedded bundle identifier **crashes at startup** inside `_libsecinit_appsandbox` (the first run crashed with SIGTRAP, before any NOVA code executed). Embedding an `__TEXT,__info_plist` section with `CFBundleIdentifier` fixed it. A real app bundle always has an identifier, so this affects only probes. It is recorded here so that the probe harness is not mistaken for an app defect.

**Not yet tested:** `UNUserNotificationCenter` (requires an app bundle with a registered identifier), `SMAppService` (launch at login), and the app's full entitlement set. These are part of the app build.

## 4. Package checks

- [TESTED-LOCAL] `swift build` in `Packages/NOVAKit` compiles `NOVACore` and `NOVASystem` in Swift 6 language mode without errors. The build output also contained warnings about the then-empty test directories. Those directories now contain tests, and the warnings were not re-checked after that change.
- [TESTED-LOCAL] A standalone harness, `Validation/spikes/package_harness_main.swift`, compiled against the package's library sources, ran 17 checks. All passed. These cover battery-rule behavior, percent clamping, display-mode mapping, real `ProcessInfo` begin/end for both modes, and live power reading. The harness was built in Swift 5 mode, because Swift 6 top-level code treats globals as main-actor state. The package itself was built in Swift 6 mode.
- [TESTED-LOCAL] The XCTest suites in `Packages/NOVAKit/Tests` **pass** with full Xcode installed: 9 tests in `NOVACoreTests` and 2 in `NOVASystemTests`, 11 in total, 0 failures, at the time of this validation. The current counts are in `docs/ARCHITECTURE.md`, section 2.10. Earlier, with Command Line Tools only, they did not compile (`no such module 'XCTest'`).
- [TESTED-LOCAL] The application's test target, `NOVAAppTests`, passes 2 of 2 under `xcodebuild test` (scheme NOVA). See the [application build record](#10-application-build-record).

## 5. Physical test procedures (not yet executed)

### 5.1 Power-source change during an active session

Script: [`Validation/physical/power_change_during_session.sh`](../Validation/physical/power_change_during_session.sh). Run it, unplug and replug the charger when prompted, and record the output.

Expected results:
- The activity keeps both NOVA assertions through the change (2 lines at each checkpoint).
- The power listener prints at least one `CHANGE` line for the transition.
- The activity exits with 0, and 0 assertions remain afterward.

Record the actual output here before treating this spike as passed.

### 5.2 Activity actually prevents idle system sleep

Purpose: confirm that the assertion prevents idle sleep, not just that it exists.

1. Run `pmset -g custom` and note the battery "System Sleep Timer" and "Display Sleep Timer" values. Do not change them.
2. Start `Validation/spikes/activity_hold` in `hang` mode for longer than the system sleep timer (for example 3× the timer).
3. Leave the Mac idle with no input. Confirm it stays awake for the full duration.
4. Repeat with no activity running, and confirm that the Mac sleeps after the timer.

Also confirm that `systemonly` keeps the system awake while the display sleeps on schedule.

### 5.3 Battery protection threshold trigger

1. On battery, note the current charge, for example 60%.
2. Start a session with the rule enabled at a threshold equal to the current charge (for example 60).
3. Wait for the charge to drop by one point. The session should end with reason `batteryProtection`.
4. Plug in the charger before the threshold is reached, and confirm the session does not end.

### 5.4 Closed-lid behavior (informational only)

With the lid closed, confirm the Mac's behavior with and without power and with and without an external display, following the conditions in Apple's current support article. This test records observed behavior only. NOVA's copy must match Apple's published guidance, not these observations.

### 5.5 Display-sleep modes with an external display

Confirm that `keepDisplayOn` keeps both displays on and `allowDisplaySleep` lets them sleep on schedule.

## 6. Tests still requiring a physical Mac or other environment

| Test | Requirement |
|------|-------------|
| Power change during session (5.1) | Charger, physical action |
| Idle sleep prevention (5.2) | Observation over the sleep timer |
| Battery threshold trigger (5.3) | Real discharge |
| Closed-lid behavior (5.4) | Physical lid, optionally an external display |
| External display behavior (5.5) | External display |
| macOS 14 behavior of all APIs | macOS 14 machine or VM |
| XCTest suites | Full Xcode installed |
| Notifications, launch at login, full sandbox | App bundle built in Xcode |

## 7. Documentation research (not executed)

- **`ProcessInfo.ActivityOptions`**: Apple's reference lists `idleSystemSleepDisabled` (prevents idle sleep) and `idleDisplaySleepDisabled` (keeps the display on). Apple's `ProcessInfo` documentation advises that activities which disable sleep have a large user impact and should be ended promptly. NOVA follows this advice. Source: Apple developer documentation for `ProcessInfo.ActivityOptions` (URL: <https://developer.apple.com/documentation/foundation/processinfo/activityoptions>, taken from search results; the page itself was not opened and read in full). The exact behavior on macOS 14 was not verified.
- **IOKit power-source APIs** (`IOPowerSources.h`): public and documented for reading battery and power-source state. Used in `PowerSourceReader`.
- **Closed-display requirements**: Apple's current support article should be checked before any NOVA copy is written. Search results pointed to the general "Connect an external display" guide (<https://support.apple.com/guide/macbook-pro/apd8cdd74f57/mac>), which describes power and peripheral requirements. Those requirements were **not** verified against the current Apple text, and archived or forum-quoted versions were inconsistent in places. Copy must not be written from them until verified.
- **Activities and assertions after crash**: Apple's public documentation does not explicitly state this. The behavior is based on the tests in section 3.3.

## 8. Findings that change the architecture

See [ARCHITECTURE.md](ARCHITECTURE.md), section 8, for details. In brief:

1. The `ProcessInfo` activity mechanism is confirmed for both display modes.
2. Cleanup after crash is handled by the OS. NOVA still must end activities on normal paths.
3. The sandbox does not block any required operation. Network is blocked by the absence of an entitlement.
4. A missing bundle identifier crashes sandboxed CLI binaries. Not an app issue, but it means probes need an embedded `Info.plist`.
5. Power-change handling is designed around the IOPS change callback, but it is not yet confirmed on hardware.

## 9. Blockers before application implementation

Resolved since the earlier version of this document:
- Full Xcode is installed (27.3). `xcodebuild` works after `xcodebuild -runFirstLaunch`.
- The package XCTest suites pass (11 of 11).

Still open:
1. **The physical tests in section 5** should be run before the battery protection and power-change behavior are relied on in the UI.
2. **macOS 14 verification** is still needed for the activity and power APIs, since all results here come from macOS 27.
3. **Closed-display copy** requires the current Apple support text.
4. **CI on GitHub** has not run yet. It runs on `macos-latest`, which may not carry Xcode 27.3.

## 10. Application build record

Recorded on the development Mac (macOS 27.0.1, Xcode 27.3). All commands were run from the repository root.

| Check | Command | Result |
|-------|---------|--------|
| Project lint | `plutil -lint NOVA.xcodeproj/project.pbxproj` | OK |
| Scheme XML | `xmllint --noout NOVA.xcodeproj/xcshareddata/xcschemes/NOVA.xcscheme` | OK |
| Debug build | `xcodebuild -project NOVA.xcodeproj -scheme NOVA -destination 'platform=macOS' build` | BUILD SUCCEEDED, no warnings except an informational AppIntents notice |
| Release build | same, with `-configuration Release` | BUILD SUCCEEDED |
| App tests | `xcodebuild ... test` | 2 of 2 passed, TEST SUCCEEDED |
| Package tests | `swift test` in `Packages/NOVAKit` | 11 of 11 passed |
| Bundle identifier | `defaults read .../NOVA.app/Contents/Info CFBundleIdentifier` | `com.jacksonbusiness.nova` |
| Entitlements, Debug | `codesign -d --entitlements :-` | App sandbox true, get-task-allow true (Xcode adds this for debugging) |
| Entitlements, Release | same, Release build | App sandbox true only. No network entitlement. `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO` was set for Release, and it removed `get-task-allow` (tested). |
| Launch | `open` the Debug app | Process started; one 900×450 main window (verified with the CGWindowList API). The app quit cleanly. |
| Idle power assertions | `pmset -g assertions` while NOVA is open and idle | 0 NOVA assertions. The app does not keep the Mac awake at launch. |

Not verified by this record:
- Accessibility of the window (VoiceOver, keyboard) has not been checked.
- The app has not been run on macOS 14.
- The app has not been archived, notarized, or run from a signed build with a development team.

## 11. Milestone 3: session controller, real-system runs

The controller is tested in two ways. Unit tests in `NOVASystemTests` use injected fakes, so they cover logic without any real time, power, or activity. The probe in `Validation/controller_probe/` links the same sources and runs the controller on this Mac with the real clock, the real `ProcessInfo` activity, the real Task-based scheduler, and the real observers. Build it with `Validation/controller_probe/build.sh`.

Everything below was run on the development Mac (macOS 27.0.1, battery power at about 88%). Each run is a real session.

| # | Scenario | Command | Actual result | Verified |
|---|----------|---------|---------------|----------|
| R1 | Expiry at the deadline | `controller_probe 5 keepDisplayOn` | Started. During the run, 2 NOVA power assertions were present (`pmset`). Completed with `reason=expired`, and the recorded end matched start + 5 s. The activity was released, and 0 NOVA assertions remained. Exit 0. | Yes |
| R2 | User stop | `controller_probe 30 allowDisplaySleep --stop-after 2` | During the run, exactly 1 system-sleep assertion and 0 display-sleep assertions. Stop released the activity. 0 remained afterward. Exit 0. | Yes |
| R3 | Application termination, simulated | `controller_probe 30 keepDisplayOn --quit-after 2` | During the run, 2 assertions. The simulated termination released them. 0 remained afterward. Exit 0. | Yes, but simulated by calling `handleApplicationWillTerminate()`. A real `NSApplication` quit was not run. |
| R4 | Power-source notification during a session | Observed during the R5 run (battery 88% → 87%, threshold 50%) | The IOKit notification fired (`POWER-SOURCE notification received`). The controller re-evaluated and kept the session, because 87% is above the threshold. | Yes, for notification delivery. The end-of-session decision was not exercised. |
| R5 | Start refused by battery protection | `controller_probe 30 keepDisplayOn --battery-threshold 100` | **Not exercised.** The threshold is clamped to 5–50% by `BatteryProtection`, so 100 became 50. At 88%, the start was correctly allowed. | **No.** Requires battery at or below the threshold (≤ 50%). Tracked in the physical list below. |

Probe notes:
- The probe runs as a command-line process, not inside the app bundle. `NSApplication.willTerminate` is not posted for it, which is why R3 simulates termination.
- The `--battery-threshold` value is silently clamped to the allowed range. This is existing `BatteryProtection` behavior. A future setting UI must show the valid range.

## 12. Milestone 3: physical tests still required

These cannot be verified by unit tests or by the probe run from a terminal. Each requires an action on the Mac. Record the actual output before treating any of them as passed.

### 12.1 Deadline across system sleep (most important)

Purpose: confirm that `ContinuousClock` keeps counting during sleep, so a session ends at its real deadline.

1. Build the probe. Run `controller_probe 180 allowDisplaySleep` in Terminal.
2. After about 10 seconds, put the Mac to sleep from the Apple menu. Leave it asleep for about 4 minutes, which is longer than the deadline. Wake it.
3. Expected in the output:
   - `WAKE notification received` and `WAKE (probe observer)` after wake.
   - `completed reason=expired`, with `endedAt` close to start + 180 s, not the wake time.
   - Exit 0, and 0 NOVA assertions afterward.
4. Failure signs: the session still active several minutes after wake (would mean the clock pauses during sleep), or `endedAt` equal to the wake time.

### 12.2 Wake before the deadline keeps the activity

1. Run `controller_probe 300 keepDisplayOn`. After about 30 seconds, sleep the Mac for about 60 seconds, then wake it.
2. Expected: the session is still active after wake, with the same activity (2 NOVA assertions in `pmset -g assertions` after wake). Also check whether the activity survived sleep. This is not known yet.
3. Then stop the probe with `Ctrl-C` and confirm 0 NOVA assertions remain.

### 12.3 Charger connected and disconnected during a session

1. Run `controller_probe 600 keepDisplayOn` on battery, with the charge above 20%.
2. Connect the charger, wait 30 seconds, and disconnect it. Expected: the session keeps running throughout. The log shows `POWER-SOURCE` notifications and `POWER` changes.

### 12.4 Battery threshold reached during a session (real discharge)

1. Run `controller_probe 3600 keepDisplayOn --battery-threshold N`, with N set to the current charge percentage (or one or two points above it, if the charge is at or below 50%).
2. Expected: the session ends with `reason=batteryProtection` when the charge drops to N. The activity is released.
3. Then run the same command with the threshold set below the charge, and confirm the session is not refused at start.
4. Start refusal (R5) is verified by running step 1 with a threshold at or above the current charge. The charge must be at or below 50% for this to be allowed.

### 12.5 Application quit through the real app

Once the app has a UI that starts a session, quit it with Cmd-Q while a session is active. Expected: the session ends with `reason=quit`, and `pmset -g assertions` shows no NOVA assertions afterward. Until then, this is covered only by R3, which simulates the call.

### 12.6 Wall-clock change (optional, changes system time)

Changing the system time is intrusive. Do this only on a test machine, and restore the time afterward.

1. Run `controller_probe 300 keepDisplayOn`. Turn off automatic time and move the system clock 1 hour forward, then wait 30 seconds and back.
2. Expected: the session still ends at its 300-second monotonic deadline, not earlier or later. The history `endedAt` may look odd, but the decision is correct.

## 13. Milestone 4: interface results

Recorded on the development Mac (macOS 27.0.1, Xcode 27.3). Commands were run from the repository root.

| Check | Result |
|-------|--------|
| Package clean build (`swift build --build-tests`) | 0 warnings, 0 errors |
| Package tests (`swift test`) | NOVACore 55 passed; NOVASystem 41 passed; 0 failures |
| App Debug build, clean derived data | Succeeded, 0 warnings (excluding an informational AppIntents notice) |
| App Release build | Succeeded, 0 warnings |
| App unit tests (`NOVAAppTests`) | 60 passed, 0 failures |
| UI tests (`NOVAUITests`) | 3 passed, 0 failures: dashboard start and stop; zero duration disables Start with an explanation; Settings opens from the app menu and the battery toggle changes state |

**Defect found and fixed: menu bar CPU loop.** The first menu bar label used `TimelineView`. Measured on the launched app, it held one full CPU core (100%) from launch, even when idle. The sample stack was in AppKit status-item layout. A static label measured about 0.5%. The label now refreshes from a state-driven once-per-second tick, and measured idle CPU is about 1%. CPU was not measured while a session is active, so the active-state figure is unverified.

**Not automated, and why.** XCUITest could not reliably open the `MenuBarExtra` status item on this macOS version. Its menu commands are covered by model tests (`DashboardModelTests`, which share one controller with the dashboard). The status item itself must be checked by hand.

**Manual checks still required** (not performed by any test):
- Open the menu bar item: Start, Stop, Remaining time, Open NOVA, Settings, and Quit all behave.
- VoiceOver announces the dashboard status, the remaining time value, and each control.
- Light and dark appearance both look correct.
- Reduce Motion removes the status animation.
- Launch at login: enabling the toggle creates a login item, and disabling removes it. Check System Settings › General › Login Items. The system may ask for approval.
- Battery protection on a real discharge, and a real charger change.

## 14. Milestone 5: manual validation checklist

Status key:
- **Automated, passing**: covered by a test that ran in this milestone.
- **Automated, partial**: some of the behavior is covered; the rest is listed.
- **Manual, not yet done**: needs a person at the Mac. Record the result and date in the Result column before relying on it.
- **Physical hardware**: needs a charger, a real discharge, a real sleep, or a real login.

### 14.1 Menu bar

| # | Check | Status | Result |
|---|-------|--------|--------|
| M1 | The status item appears on launch with the cup icon | Manual, not yet done | |
| M2 | Starting from the menu shows the filled icon and remaining time, updating once per second | Automated, partial (model: `DashboardModelTests.testMenuBarToggle*`; the status item itself is not automated) | |
| M3 | Stop from the menu returns the icon to its idle state and the dashboard shows "Session ended" | Automated, partial (same model path); manual check of the item | |
| M4 | "Open NOVA" brings the dashboard window forward, including when it is closed | Manual, not yet done | |
| M5 | "Settings…" opens the settings window | Manual, not yet done (the same window is automated through the app menu) | |
| M6 | "Quit NOVA" ends an active session (no NOVA assertions remain, per `pmset -g assertions`) | Manual, not yet done; also covered by `SessionControllerTests` termination tests | |
| M7 | A disabled Start in the menu shows its reason | Manual, not yet done | |

### 14.2 VoiceOver (System Settings › Accessibility › VoiceOver on, Cmd-F5)

| # | Check | Status | Result |
|---|-------|--------|--------|
| V1 | Dashboard status title and subtitle are read as one item | Manual, not yet done | |
| V2 | Remaining time reads "Time remaining" with the value spoken as words, for example "59 minutes, 58 seconds" | Automated, partial (UI test `testRemainingTimeIsLabelledWhileActive` checks the label; the spoken value is manual) | |
| V3 | Session progress reads as a percentage | Manual, not yet done | |
| V4 | Display mode radio group announces the group name "Display" and the selected option | Manual, not yet done | |
| V5 | Hours and Minutes pickers read as "Hours" and "Minutes", not duplicated | Automated, passing (UI test `testPickersHaveSingleAccessibleLabels`) | |
| V6 | Start button reads its label and, when disabled, its reason as a hint | Manual, not yet done | |
| V7 | Error banner is read when it appears, and its dismiss button reads "Dismiss message" | Manual, not yet done | |
| V8 | Battery protection toggle and threshold slider announce their value in percent | Manual, not yet done (slider value set in code) | |
| V9 | Launch at login toggle reads its message when approval is needed | Manual, not yet done | |

### 14.3 Keyboard navigation (System Settings › Keyboard › Keyboard navigation on)

| # | Check | Status | Result |
|---|-------|--------|--------|
| K1 | Tab moves through every control in visual order: display mode, hours, minutes, primary button, then the power and protection rows | Manual, not yet done | |
| K2 | Return activates the primary button (Start) | Manual, not yet done | |
| K3 | Command-period stops an active session | Manual, not yet done | |
| K4 | Command-comma opens settings from the dashboard | Manual, not yet done | |
| K5 | Every focused control shows a visible focus ring in light and dark appearance | Manual, not yet done | |
| K6 | Settings can be completed without a mouse (toggle, slider with arrow keys, launch at login) | Manual, not yet done | |

### 14.4 Appearance and contrast

| # | Check | Status | Result |
|---|-------|--------|--------|
| A1 | Light appearance: all text is legible; secondary text is readable | Manual, not yet done | |
| A2 | Dark appearance: same checks as A1 | Manual, not yet done | |
| A3 | Error banner text and icon in both appearances | Manual, not yet done | |
| A4 | Run Xcode's Accessibility Inspector audit on the dashboard and settings; record each finding | Manual, not yet done | |

Contrast values were not measured. The colours are system semantic colours (`.secondary`, `.quaternary`), and the only fixed colour is the stop button's `.red` tint. The banner's icon is decorative, and its meaning is also in text.

### 14.5 Reduce Motion (System Settings › Accessibility › Display › Reduce motion)

| # | Check | Status | Result |
|---|-------|--------|--------|
| R1 | With Reduce Motion on, the remaining-time digits change without a numeric transition | Manual, not yet done (code gated by `accessibilityReduceMotion`) | |
| R2 | With Reduce Motion on, the dashboard's phase change does not animate | Manual, not yet done (code gated) | |
| R3 | With Reduce Motion off, both animate | Manual, not yet done | |

### 14.6 Launch at login (physical: requires logging out and back in)

| # | Check | Status | Result |
|---|-------|--------|--------|
| L1 | Toggle on: a login item for NOVA appears in System Settings › General › Login Items | Physical, not yet done | |
| L2 | Log out and back in: NOVA opens | Physical, not yet done | |
| L3 | Toggle off: the login item is removed, and NOVA does not open after the next login | Physical, not yet done | |
| L4 | If macOS asks for approval, the settings window shows the approval message and does not claim the item is on | Physical, not yet done | |
| L5 | Failure path: a refused change reverts the toggle to the system's state and shows a message | Automated, passing (`SettingsModelTests.testLaunchAtLoginFailureRevertsToSystemState...`, with a fake login item; the real `SMAppService` failure is not forced) | |

### 14.7 Charger connection and disconnection (physical)

| # | Check | Status | Result |
|---|-------|--------|--------|
| C1 | Start a session on battery above the threshold, then connect the charger: the session continues | Physical, not yet done | |
| C2 | Disconnect the charger at a charge above the threshold: the session continues | Physical, not yet done | |
| C3 | The dashboard's power row updates after the change (no manual refresh) | Physical, not yet done (event-driven refresh: `DashboardModel.notePowerChanged`) | |
| C4 | The power-source notification is delivered (`controller_probe`, section 11, R4 observed this once) | Partly observed | |

### 14.8 Battery protection during discharge (physical)

| # | Check | Status | Result |
|---|-------|--------|--------|
| B1 | Set the threshold to the current charge (or one point above, if the charge is at or below 50%). Starting is refused, and the reason shows | Physical, not yet done (rule and refusal are automated) | |
| B2 | Start a session above the threshold, and let the charge reach it: the session ends with "Stopped because the battery reached N%", and NOVA's assertions are released | Physical, not yet done | |
| B3 | Connecting the charger at the threshold does not end the session | Physical, not yet done (automated: `SessionControllerTests.testChargerConnected...`) | |

### 14.9 Sleep and wake, and expiry across sleep (physical)

| # | Check | Status | Result |
|---|-------|--------|--------|
| S1 | Wake before the deadline keeps the session and its assertions (`pmset -g assertions`) | Physical, not yet done (procedure 12.2) | |
| S2 | Sleeping through the deadline ends the session at the deadline, not at wake (`controller_probe 180`, procedure 12.1) | Physical, not yet done | |
| S3 | After wake, the menu bar and dashboard show the same state | Physical, not yet done | |

### 14.10 Settings persistence

| # | Check | Status | Result |
|---|-------|--------|--------|
| P1 | Change the threshold and the display mode, quit, relaunch: the values are kept | Manual, not yet done (automated: `AppPreferencesTests`, `TestHarness.relaunched`) | |
| P2 | An active session is not restored after relaunch | Automated, passing (`DashboardModelTests.testActiveSessionIsNotRestoredAfterRelaunch`) | |

Physical tests in this list (L1–L4, C1–C3, B1–B2, S1–S3) must be run on a real Mac before any release.

## 15. Milestone 5: performance measurements

Method: `Validation/performance/measure_cpu_memory.sh` (described in its README). Release builds, macOS 27.0.1, Apple M5 Pro, battery power, dashboard window open, no other NOVA process. Each CPU number is a `top` sample averaged over 2 seconds. RSS is from `ps`. The memory column is `top`'s footprint.

### 15.1 Before and after this milestone

| Measurement | Before (Milestone 4 build) | After (Milestone 5 build) |
|---|---|---|
| Idle CPU, three samples | 0.0%, 0.0%, 0.0% | 0.0%, 0.6%, 0.4% |
| Active session CPU, first samples | 0.0%, 0.9%, 1.6% | 0.0%, 1.8%, 2.2% |
| Active session CPU, samples at 30, 60, 90, 120 s | 0.0% each | 0.0% each |
| RSS at launch, idle | 86.1 MB | 103.9 MB |
| RSS at launch, session started at launch | 89.7 MB | 103.2 MB |
| Footprint, idle | about 20 MB | about 31 MB |
| Footprint, active, steady after 30 s | 35–36 MB | 35 MB |

**Reading these numbers honestly:**
- After the first 30 seconds, CPU is 0.0% in both builds during an active session. Neither build shows the 100% regression.
- The early samples in the changed build are higher than in the baseline, but both builds are under 2.5% and the sampling is coarse. This does not show the changed build is worse, and it does not show it is better. The changed build's idle samples were 0.4–0.6%, while the baseline showed 0.0% in every sample. Repeating the measurement over a longer idle window is still needed before drawing a conclusion.
- **Open: memory at launch is about 17 MB higher in the changed build.** The change does not obviously explain a 17 MB increase. The cause has not been identified. It must be investigated before release (for example with Instruments' Allocations template on a Release build). Steady-state footprint is about the same in both builds.

### 15.2 Update counts (temporary probe, removed afterwards)

A temporary counter in the Debug build recorded body evaluations for 60 seconds in each state:

| State | Dashboard body evaluations | Menu bar label body evaluations |
|---|---|---|
| Idle, 60 s | 3 | 2 |
| Session active, 60 s | 7 | 66 |

- Idle produces essentially no updates. Before this milestone, the dashboard's `TimelineView` re-ran its content every second even while idle.
- During a session, the menu bar label updates once per second, which is the designed refresh. Its count (66) matches that rate.
- The dashboard's once-per-second refresh runs inside the `TimelineView` content closure, not in `body`, so the body counter does not record it. That refresh is by design. It was not measured directly.

### 15.3 Changes made

- The dashboard's one-second timeline runs only while a session is active.
- Power is refreshed by events (power-source notification, wake), not polled. A revision counter invalidates the views.
- The start preflight runs only while idle.
- The numeric countdown transition is disabled under Reduce Motion.

### 15.4 Regression guard

The 100% regression came from a `TimelineView` in the menu bar label. The label now has no `TimelineView`, and the dashboard's timeline exists only during a session. No automated test measures CPU. A regression would show as non-zero idle CPU, or as idle view-update counts above zero, in the procedure in section 15.1 and section 15.2. Repeat both before each release.

## 16. Milestone 5: CI status

- The workflow was checked for YAML validity locally (it parses, with two jobs).
- Each command in the workflow was run locally with the same flags (package tests, app unit tests, Debug and Release builds, UI tests).
- **The workflow has not run on GitHub.** Nothing has been pushed, so **no CI result exists**. The runner image (`macos-latest`) and the Xcode version it provides are unknown until a run completes.
- Runner availability, the Swift version, and UI automation permission on the runner cannot be confirmed without a run.
- The UI tests are in a separate, informational job (`continue-on-error: true`), so their failure does not block merges. Their result must still be read.

Do not describe CI as working until a run has completed green.

### 16.1 UI test status at the end of Milestone 5 (not resolved)

- The UI test suite (`NOVAUITests`) **failed on the final code**. All five tests stop at their first step: the start button does not appear within 10 seconds of launch. The app itself launches, shows its window (checked by the window server), and idles at 0% CPU, so the app is not hung.
- Earlier in this milestone the same suite passed four of its tests. The cause of the change has not been identified. Reverting the most recent dashboard edit did not restore it. It may be a permission or accessibility state of the test runner on this Mac, which I cannot inspect or change from here.
- An earlier hypothesis, that the view failed to re-render the zero-duration explanation, was wrong: that test had always failed at its first step. A model-level observation test confirms that setup changes do invalidate the dashboard snapshot.
- **Until the UI suite passes again on this Mac, the dashboard, menu-bar label, and settings UI are verified only at the model level and by the earlier passing run.** Re-run after checking Xcode's and the test runner's permissions under System Settings › Privacy & Security (Accessibility and Automation).

## 17. Diagnosis: blank main window and failing UI tests (resolved)

**Root cause (one cause for both symptoms).** Every build made with `-derivedDataPath` in a scratch directory registers its `NOVA.app` with LaunchServices under the same bundle identifier, `com.jacksonbusiness.nova`. Over the milestones, about 22 copies were registered. Xcode's default DerivedData folder held a Milestone 4 build from 23:16 on 23 December, which still contained the old `RootView` placeholder ("Keep Awake controls will appear here."). Whichever copy LaunchServices resolved was the one that ran:
- When launched by Xcode or Finder, the stale copy showed the placeholder window.
- XCUITest launches the app by bundle identifier, so it ran the stale copy. That copy has no `primaryActionButton`, so all five UI tests failed at their first step.

**Evidence.**
- The running process's executable path was the stale DerivedData bundle.
- The stale binary contained the placeholder string and no `primaryActionButton`. The fresh build contained the reverse.
- After the scratch copies were unregistered and the stale folder was removed, the five UI tests passed (5 of 5), with no code change.
- The explicit-setup change and the observation test were both red herrings. The zero-duration test had always failed at its first step (the launch wait), not at the reason text.

**Fix.** Scratch copies were unregistered and their build folders deleted. All later builds use the default DerivedData location, so only one copy is registered. Rule added to `docs/DEVELOPMENT.md`.

**Not a test-runner permission problem.** The earlier hypothesis that the test runner lost accessibility permission was wrong.

## 18. Custom menu bar popover and dashboard (this milestone)

Verification method and limits:
- **Rendered views, inspected.** The real `DashboardView` and `MenuBarPopover` were hosted in an AppKit window by `RenderingTests`, which captured the window's pixels as PNGs (inactive and active, light and dark). `ImageRenderer` was not used, because it cannot draw AppKit-backed controls (segmented pickers, link buttons).
- **Not a screenshot of the running app.** Capturing the screen needs Screen Recording permission for the process running these commands, which was not granted (`screencapture` reported "could not create image from display"). The renders are of the same views, in a window of the same size, but they are not captures of the menu bar popover as the system presents it. Screenshots of the running app still need to be taken by hand or after granting the permission.
- **Controls appear grey in the captures** because the capture window is not key. A focused window shows the red Stop tint.

## 19. Manual checks for the menu bar, Dock, and quit (not automated)

Each item needs a person at the Mac. Record the result before relying on it.

| # | Check | Status |
|---|-------|--------|
| D1 | Clicking the menu bar cup opens the custom popover (not a command list) | Manual, not yet done |
| D2 | The popover closes when clicking elsewhere, and reopens with the same state | Manual, not yet done |
| D3 | Start from the popover; the dashboard shows the same session immediately | Manual, not yet done (shared model covered by `DashboardModelTests`) |
| D4 | Stop from the popover; the dashboard shows "Session ended" | Manual, not yet done |
| D5 | Countdown in the popover and the menu bar updates once per second while active, and stops when inactive | Manual, not yet done |
| D6 | "Open NOVA" brings the dashboard forward, including when the window is closed | Manual, not yet done |
| D7 | "Settings…" opens the settings window | Manual, not yet done |
| D8 | Clicking the Dock icon with the window closed presents the dashboard | Manual, not yet done |
| D9 | Closing the dashboard window does not quit NOVA; the menu bar item stays | Manual, not yet done |
| D10 | Quit (Cmd-Q, or "Quit" in the popover) while a session runs; `pmset -g assertions` shows no NOVA assertions afterwards | Manual, not yet done (termination path covered by `SessionControllerTests`) |
| D11 | Light and dark appearance of the popover and dashboard, checked in the running app | Manual, not yet done |
| D12 | VoiceOver reads the popover's status, the dial's remaining time, and the start/stop button | Manual, not yet done |

Why these are not automated: XCUITest could not reliably open the `MenuBarExtra` status item in the earlier milestone, and it cannot click the Dock icon. The popover's contents are covered by model and rendering tests, but its opening and closing need a person.

