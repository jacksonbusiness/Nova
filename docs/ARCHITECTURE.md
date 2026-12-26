# NOVA Architecture

**Status: Phase 3 features implemented and unit-tested (see sections 2.19 and 2.20 and [FEATURES.md](FEATURES.md)).** Notifications, low-battery warnings, the presets menu, the interactive timeline, and the Dock reopen path are built. Hardware behaviour is not verified, CI has not run, and the AI Guardian integration is partial. Earlier behaviour is in sections 2.14 to 2.16.

**Earlier status (historical):** Application foundation in place. The Xcode project, the `NOVAKit` package, the dependency container, and an empty main window exist. Package and app tests pass locally. Technical spikes have been run on one Mac (macOS 27.0.1); results and limits are in [TECHNICAL_VALIDATION.md](TECHNICAL_VALIDATION.md). Items in [section 4](#4-decisions-that-need-your-approval) still need your decision. No feature UI has been built.

## 1. Fixed requirements

- Native macOS app in Swift and SwiftUI
- Deployment target macOS 14 (Sonoma) or later
- Supported, public Apple APIs only. No private APIs, undocumented IOKit keys, or unsupported entitlements.
- Closed-lid keep-awake is an opt-in, experimental mode that uses the undocumented `pmset -a disablesleep` setting (section 2.22). Otherwise NOVA does not change closed-lid behaviour. See [PLATFORM_CONSTRAINTS.md](PLATFORM_CONSTRAINTS.md).
- Privacy first: no telemetry, no analytics SDKs, no network access.
- Bundle identifier: `com.jacksonbusiness.nova` (confirmed). Product name: NOVA. Copyright: Jackson Alamo, 2026.

## 2. Decisions and reasoning

### 2.1 Platform and language

| Decision | Choice | Reasoning |
|----------|--------|-----------|
| UI framework | SwiftUI, with AppKit only where SwiftUI lacks a public API | SwiftUI covers the menu bar (`MenuBarExtra`), Settings, and window needs on macOS 14. Dropping to AppKit for a single gap keeps the code small. |
| Deployment target | macOS 14.0 | Unlocks the `@Observable` macro and current SwiftUI behavior without compatibility shims. Also what the brief requires. **Caveat:** all validation so far ran on macOS 27. macOS 14 has not been tested. |
| Language | Swift 6 language mode for both the package and the app | Catches data races at compile time. The package builds in Swift 6 mode today. |
| Dependencies | None (Apple frameworks only) | Every third-party dependency is a possible network call, telemetry channel, or supply-chain risk. The required features are all covered by Apple frameworks. |

### 2.2 Keep Awake mechanism

The mechanism is `ProcessInfo.beginActivity(options:reason:)`:

- `.idleSystemSleepDisabled` keeps the system awake. The display may sleep.
- `.idleSystemSleepDisabled` plus `.idleDisplaySleepDisabled` also keeps the display on.

The returned token is ended with `endActivity(_:)`.

**Reasoning:**
- It is a documented Foundation API. It needs no IOKit import and no C-level memory handling.
- The reason string is visible to the system, so `pmset -g assertions` shows what NOVA is doing. This supports the "accurate power state" goal.
- Apple's documentation warns that activities which disable sleep should be ended promptly. NOVA's design does this (section 2.3).

**Verified (TESTED-LOCAL, macOS 27.0.1):**
- Each activity creates `PreventUserIdleSystemSleep` and, when requested, `PreventUserIdleDisplaySleep` assertions owned by the process.
- The system-only option creates only the system assertion.
- Both assertion types are released by `endActivity`, and by process exit, crash, SIGTERM, and SIGKILL.
- Works under the App Sandbox.

**Not verified:** whether the system-sleep assertion actually stops idle sleep for the full timer period. That needs observation (procedure 5.2 in TECHNICAL_VALIDATION.md). It is also unverified on macOS 14.

**Fallback:** `IOPMAssertionCreateWithName` (IOKit power management). Not needed so far.

### 2.3 Session model

Implemented in `NOVACore` (`SessionMachine`, `SessionTypes.swift`, `SessionMachine.swift`). It is a pure value type with no OS dependency.

**States:** `inactive`, `active(KeepAwakeSession)`, and `completed(CompletedSession)`. A completed session records its end time and an explicit end reason.

**Transitions:**

```
inactive   --start-->  active
completed  --start-->  active        (a new session carries nothing from the previous one)
active     --stop(reason)-->  completed(reason)
active     --evaluateExpiry / stop after end-->  completed(expired)
```

Every other request is refused or has no effect:
- A `start` while a session is active throws `SessionError.alreadyActive`, and the state is unchanged.
- A `stop` while no session is active returns `.unchanged`. Repeated stops are therefore idempotent.
- An expiry check before the end, or on a completed session, returns `.unchanged`.

**End reasons:** `userStopped`, `expired`, `batteryProtection`, and `quit`. Callers pass `StopReason` (`userStopped`, `batteryProtection`, or `quit`). `expired` is excluded from `StopReason` on purpose, so a caller cannot record expiry by mistake. The machine detects expiry from the scheduled end time.

**Time:**
- Every operation takes `now` as a parameter. The machine never reads a clock, so tests are exact and never sleep.
- A session's end is an absolute `Date` (`startedAt + duration`), not a countdown. Sleep and wake cannot extend or shorten it.
- If the scheduled end has passed when `stop` is called, or when expiry is checked late (for example after sleep), the session is recorded as `expired` at its scheduled end, not at the time of the check. This gives correct durations after sleep.
- `now` earlier than the session start throws `SessionError.timeBeforeStart`.

**Maximum duration:** enforced by the machine. `SessionLimits` is supplied when the machine is created. A longer duration, or an indefinite session when a maximum is set, is refused at `start`. The maximum value is an open decision (section 4, item 7). The machine does not hard-code one.

**Why there are no starting or stopping states:** the machine applies each transition atomically. The OS activity calls (`ProcessInfo.beginActivity` and `endActivity`) are synchronous and cannot fail, so there is no intermediate state to represent. If a later orchestration step can fail or be asynchronous, add the states then.

**Concurrency:** the machine is a `Sendable` value with no internal locks, no timers, and no callbacks. Safety depends on ownership: exactly one owner, confined to the main actor in the app, applies every event. The timer, the wake handler, the battery callback, and the user's stop request all go through that owner. The machine itself needs no synchronization, and none is added. Races between these sources are resolved by the machine's idempotence (section 2.3, tests in `SessionMachineTests`): whichever event arrives first ends the session, and later events do nothing.

**Battery protection** is a separate policy (section 2.5). It returns a decision (`BatteryProtection.shouldEndSession`), and the owner then calls `stop(because: .batteryProtection)`. The session machine never reads power state.

**Cleanup paths**, all of which reach the same `stop` or `evaluateExpiry`:
1. The user stops the session (menu bar or Settings).
2. The scheduled end is reached. A timer is scheduled for `scheduledEnd`, and expiry is re-checked on `NSWorkspace.didWakeNotification`, because timers do not fire during sleep.
3. The battery rule triggers (section 2.5).
4. The app quits. `applicationWillTerminate` calls `stop(because: .quit)`.

If the process crashes or is killed, macOS releases its power assertions (verified, section 2.2). Sessions are not persisted, so nothing resumes on relaunch.

**Changed from the earlier version of this section:** a new start used to end the previous session. It is now rejected with `alreadyActive`, which the explicit requirement for this milestone requires.

### 2.4 Display sleep behavior

Two modes, selected in Settings:

- **Keep display on**: the system-sleep and display-sleep options are both requested.
- **Allow display to sleep**: only the system-sleep option is requested, so the display sleeps on the user's normal Energy settings.

NOVA does **not** change the user's Energy settings or `pmset` values. Both modes map directly to supported activity options, and the mapping is verified (section 2.2). `DisplayMode` in `NOVACore` encodes this mapping.

### 2.5 Battery protection

Optional. Rule: **end the session only when the Mac is on battery power and the charge is at or below the threshold.** It never ends on AC power or with an unknown source.

- Implemented as `BatteryProtection` in `NOVACore`, a pure function with no OS dependency. Verified against live readings (TECHNICAL_VALIDATION.md, 3.6).
- **Evaluation points.** The rule is checked:
  1. On each power-source change, via the IOPS change callback.
  2. On session start, because the callback does not fire for a state that already exists. This is a design change from the previous version of this document.
  3. On wake, because the battery may have changed while the Mac was asleep.
- Threshold range: `5...50` percent, defaulting to a proposed value. The range and default need approval (section 4, item 5).

### 2.6 System power-state information

Read-only, using public APIs:

- **Power source and charge**: `IOPSCopyPowerSourcesInfo`, `IOPSGetProvidingPowerSourceType`, `IOPSGetPowerSourceDescription`. Implemented in `PowerSourceReader`. Verified against `pmset`.
- **Change notifications**: `IOPSNotificationCreateRunLoopSource`. Verified to fire, in a single idle observation.
- **Displays**: `NSScreen.screens` and `CGDisplayIsBuiltin` to count external displays. Not yet implemented or tested.
- **Session state**: the controller's own state, which is always accurate because NOVA owns it.
- **Sleep and wake**: `NSWorkspace` will-sleep and did-wake notifications.

**Explicitly not included:** the lid (clamshell) state. No public API reports it. The only way to read it is an undocumented IORegistry key, which the rules forbid. See [section 4](#4-decisions-that-need-your-approval), item 6.

### 2.7 Persistence

- `UserDefaults`, accessed through one `Preferences` type with typed, namespaced keys (for example `keepAwake.displayMode`).
- Stored values: display mode, last custom duration, presets, notification toggle, launch-at-login toggle, battery protection enabled flag and threshold.
- **No session persistence across launches.** A session never resumes automatically after quit or restart.

**Reasoning:** The data is a handful of values. Core Data or SwiftData would add a schema, migrations, and a store for no benefit.

### 2.8 Notifications

- `UNUserNotificationCenter` for session-end notifications. These are local only.
- Permission is requested only when the user turns on the notification setting.
- Notification text contains no personal data. It says that a session ended and why.
- **Not yet verified.** Requires an app bundle with the bundle identifier above.

### 2.9 Menu bar and windows

- `MenuBarExtra`, with `.menuBarExtraStyle(.window)` if a richer panel is needed, otherwise `.menu`.
- One `Settings` scene for preferences.
- Custom-duration input is a small inline control in the menu, not a separate window.
- Accessibility: VoiceOver labels on every control, and no information conveyed by color alone.
- Whether NOVA appears in the Dock is an open product choice (section 4, item 10).

### 2.10 Module structure

A local Swift package holds all logic. The app target only wires it to SwiftUI.

```
NOVA.xcodeproj                 Application project (Xcode 27.3, Swift 6, macOS 14 deployment target)
                               Targets: NOVA (app), NOVAAppTests (hosted unit tests)
                               Shared scheme: NOVA (builds app, runs app tests)
App/
  NOVAApp.swift                @main entry point. Creates the composition root once.
  AppEnvironment.swift         Composition root and dependency container (live wiring)
  RootView.swift               Empty main window. Presentation only.
  NOVA.entitlements            Sandbox entitlements (validated; no network entitlement)
AppTests/
  AppEnvironmentTests.swift    Injection and live-wiring checks
Packages/NOVAKit/
  Sources/NOVACore/            Pure Swift. No AppKit, IOKit, or UserNotifications imports.
    PowerState.swift           PowerSource and PowerState value types
    BatteryProtection.swift    Battery rule
    DisplayMode.swift          Display mode to activity-option mapping
    SessionTypes.swift         SessionDuration, KeepAwakeSession, CompletedSession, SessionEndReason, StopReason, SessionState
    SessionMachine.swift       SessionMachine (state machine), SessionLimits, SessionOutcome, SessionError
    PowerState.swift           PowerSource and PowerState value types
    ProductDefaults.swift      24-hour maximum, battery defaults (20%, on), launch at login (off)
  Sources/NOVASystem/          Adapters for OS APIs, and the session owner.
    ActivityProvider.swift     ActivityProviding (throws on begin) and ProcessInfo implementation
    PowerSourceReader.swift    IOPS power-source reader
    SessionClock.swift         SessionClock protocol; ContinuousClock + Date implementation
    WakeupScheduler.swift      WakeupScheduler protocol; Task-based implementation
    SessionController.swift    Single owner of the session and its activity (section 2.14)
    LifecycleObservers.swift   Wake and termination observer; IOKit power-source observer
  App/ (Milestone 4)
    AppEnvironment.swift       Composition root; one controller shared by all interfaces; UI-testing wiring
    NOVAApp.swift              Scenes: dashboard Window, MenuBarExtra, Settings
    Presentation/              Models and pure logic (no SwiftUI): DashboardModel, DashboardSnapshot,
                               SettingsModel, SessionSetup, AppPreferences, LoginItem, Copy
    Views/                     DashboardView, MenuBarContent (label and menu), SettingsView
  UITests/NOVAUITests.swift    XCUITest end-to-end checks
  Tests/NOVACoreTests/         XCTest, 55 tests. Passing (Milestone 4 run, clean build, zero warnings).
    SessionMachineTests.swift  33 tests: transitions, end reasons, limits, battery composition, races
    TestTimeline.swift         Deterministic readings (helper)
    SessionDurationTests.swift 7 tests: duration validation, product maximum
    KeepAwakeSessionTests.swift 6 tests: time arithmetic and boundaries
    BatteryProtectionTests, PowerStateTests (incl. DisplayMode)
  Tests/NOVASystemTests/       XCTest, 41 tests. Passing (Milestone 4 run, clean build, zero warnings).
    SessionControllerTests.swift 31 tests: start, rollback, stop, expiry, late expiry, wake, power, termination, stale wakeups, clock changes, invariants
    Fakes.swift                FakeActivity, FakeClock, FakeScheduler, FakePower
    LifecycleObserverTests.swift Registration and teardown only (callbacks verified manually)
```

The app target depends on `NOVACore` and `NOVASystem` through the local package reference (`Packages/NOVAKit`). Logic is not duplicated in the app.

The session controller, the change observer, and the feature UI are not yet written. They are the next milestone.

**Dependency direction:** `App` → `NOVASystem` → `NOVACore`. `NOVACore` depends on nothing in the repository. Views never call system APIs; they receive what they need from `AppEnvironment`.

**Reasoning:**
- Logic in `NOVACore` can be tested without launching the app or granting permissions.
- Each OS dependency sits behind a protocol, so session cleanup and timing can be tested with a fake clock and fake activity provider.
- Two modules is the smallest split that gives this. More modules would add ceremony without a benefit at this size.

### 2.11 Testing (XCTest)

- Unit tests for session transitions, deadline and wake recalculation (fake clock), cleanup on every end reason, preference round-trips, and duration formatting.
- Fakes for `ActivityProviding` verify that every `beginActivity` has a matching `endActivity`.
- Package tests: session model, session controller with injected fakes, battery rule, power-state clamping, display-mode mapping, activity begin/end, observer registration, and a power-reading range check. **Passing:** 90 of 90 (`swift test`: NOVACore 55, NOVASystem 35), with zero compiler warnings on a clean build.
- Mutation checks (temporary edits, reverted): removing the generation guard, and committing state before the activity begins. Both were caught by the tests.
- App tests (`NOVAAppTests`): models, settings, validation, formatting, preferences, and composition root. **Passing:** 60 of 60.
- UI tests (`NOVAUITests`): dashboard start and stop, zero-duration validation, Settings toggle. **Passing:** 3 of 3. The menu bar status item is not automated (section 2.16 and TECHNICAL_VALIDATION.md, section 13).
- UI tests are limited to a smoke test that the menu and Settings open. They are not part of the first milestone.
- Swift Testing is not used, to keep one framework.

### 2.12 Continuous integration (GitHub Actions)

Workflow: `.github/workflows/ci.yml`. It has two jobs, with different roles:

- **`build-and-test` (required).** Records the toolchain (`sw_vers`, `xcodebuild -version`, `swift --version`). Runs `swift test` for NOVAKit. Builds Debug and runs the app unit tests (`-only-testing:NOVAAppTests`). Builds Release. Every step must pass before merge.
- **`ui-tests` (informational, `continue-on-error: true`).** Runs the XCUITest suite. UI automation depends on runner permissions and window-server behaviour that GitHub-hosted runners do not guarantee, so this job does not gate merges. Read its result before relying on it.

Runner and toolchain: `macos-26` with Xcode 26.6 selected by the workflow's first step. The choice follows the runner-images readme for the macOS 26 image, which lists 26.6 as installed. It is not verified: the workflow has not run. Local builds use Xcode 27.3, so the first run may differ. The workflow fails with a message if the pinned Xcode is missing.

**Status: not yet run on GitHub.** Nothing has been pushed, so no CI result exists. The workflow's YAML was checked locally, and each command was run locally (TECHNICAL_VALIDATION.md, section 16). Do not treat CI as working until a run has completed green.

Permissions are read-only. No secrets are required. No artifacts are uploaded.

### 2.13 Privacy, networking, and sandbox

- The app has no network entitlement. `App/NOVA.entitlements` enables the App Sandbox and requests no network entitlements.
- **Verified:** under this entitlement set, a socket connect is denied with `EPERM`. Activities and power reads still work.
- No analytics, crash-reporting, or advertising SDKs.
- No automatic update checks in v1, because an updater needs network access. See [section 4](#4-decisions-that-need-your-approval), item 4.
- Hardened Runtime enabled.
- Signing and notarization depend on the distribution choice (section 4, item 1).

### 2.14 Session owner and lifecycle (Milestone 3)

Implemented in `NOVASystem` as `SessionController`, with `SystemLifecycleObserver` and `PowerSourceObserver`. The app's composition root (`AppEnvironment`) creates the single controller. Views never own session state or call system APIs.

**Ownership.** The controller is `@MainActor` and `@Observable`. It is the only holder of the `SessionMachine` and of the activity token. Every path that ends a session goes through one function, `releaseAfterEnd()`, which ends the activity exactly once and cancels every pending wakeup. The invariant `(activity held) == (machine active)` is checked by `isConsistent`, and the tests assert it after each operation.

**Start order** (`startSession`):
1. Reject if a session is active (`sessionAlreadyActive`).
2. Read the power state.
3. If battery protection would end a session immediately, refuse (`batteryProtectionBlocksStart`).
4. Create the session on a copy of the machine. The copy validates the duration and the product maximum (24 hours).
5. Begin the system activity with the display-mode flag.
6. Only if step 5 succeeds: commit the copy, store the token, and arm wakeups.

If step 5 throws, the copy is discarded. The state is unchanged, nothing is armed, and the caller gets `activityUnavailable`. This rollback is tested. It depends on the protocol change below.

**Activity protocol.** `ActivityProviding.beginActivity` is now `throws`. `ProcessInfoActivityProvider` never throws, so the production behavior is unchanged. The throwing contract exists because a future IOKit-based provider can fail. The brief required us to verify the actual protocol rather than assume failure was impossible, and the current protocol had no failure path.

**Expiry scheduling.** Two wakeups are armed while a session is active, both through the injected `WakeupScheduler`:
- One at the monotonic deadline (`scheduledEnd`). Production uses a main-actor `Task` that sleeps on `ContinuousClock`.
- A heartbeat every 60 seconds (`SessionController.heartbeatInterval`). The heartbeat is a backstop. It bounds how late an expiry or battery check can run if a wakeup or power notification is lost. It is not a product setting.

Every wakeup runs `reconcile()`, which evaluates expiry first, then the battery rule, then re-arms. Each session has a generation number. Start and end increment it, and a wakeup from an older generation is ignored entirely. Cancelled tasks may still fire, so the generation check is what guarantees stale wakeups cannot act. A test confirms that a stale wakeup re-arms nothing.

**Wake and power changes.**
- `handleSystemDidWake()` runs `reconcile()`. A deadline that passed during sleep ends the session at that deadline. A session still in progress keeps the same activity token, which is tested.
- `handlePowerSourceChanged()` runs `reconcile()`. The battery rule applies only on battery power, so switching to AC never ends a session.
- `updateBatteryProtection(_:)` runs `reconcile()`, so a settings change takes effect immediately.

**Termination.** `handleApplicationWillTerminate()` ends the session with reason `quit`. It is idempotent. A force-quit does not call it, but the OS releases the activity when the process exits (verified in TECHNICAL_VALIDATION.md, 3.3).

**Observers.**
- `SystemLifecycleObserver` registers for `NSWorkspace.didWakeNotification` and `NSApplication.willTerminateNotification`. It forwards both to the main actor.
- `PowerSourceObserver` uses the public IOKit run-loop notification (`IOPSNotificationCreateRunLoopSource`) on the main run loop. The notification is not guaranteed for every change, which is why the heartbeat exists.
- Both are started once at launch (`AppEnvironment.startObserving()`) and stopped explicitly (`stopObserving()`). Both hold the controller weakly, so they cannot keep it alive. The power observer holds an unretained pointer, so it must be stopped before it is released.

**Concurrency.** No locks and no threads. Timers, notifications, and power callbacks reach the controller only through main-actor closures. The controller's state is never touched from another thread.

### 2.15 Clock and sleep decisions (Milestone 3)

| Question | Decision | Reason |
|----------|----------|--------|
| Which clock decides deadlines? | `ContinuousClock` (monotonic). Wall-clock `Date` is recorded for history only. | A user or NTP change to the wall clock must not extend or shorten a session. |
| Does sleep count toward a session's duration? | **Yes.** A two-hour session ends two real-world hours after it started, including any time the Mac slept. | A session is a promise made in real time. Counting only awake time would let a session outlast what the user asked for. **This is a product decision, listed for your approval in section 4, item 12.** |
| Why not `SuspendingClock`? | It pauses during sleep, so it would keep a session running longer than requested. | As above. |
| Expiry recorded when detected late? | The scheduled deadline, not the detection time. | The session ended at its deadline, whatever time the timer ran. |
| Wall-clock changes while active? | No effect on the deadline. The history timestamp may look inconsistent, but the decision is correct. | Verified with fake clocks (forward and backward jumps). Not yet verified with a real system clock change. |
| Clock reads inside the model? | None. The model receives a `TimeReading` from the controller's clock. | Keeps the model deterministic and testable without sleeping. |

**Limitations of this design:**
- `ContinuousClock` continuing through sleep is taken from Apple's documentation, not verified on hardware. The physical test in TECHNICAL_VALIDATION.md, section 5.6, must confirm it.
- Whether a `ProcessInfo` activity survives a sleep cycle with the same token is unverified. The controller keeps the token and does not re-establish it. Test 5.6 covers this.
- A slow NTP rate adjustment can change `ContinuousClock` slightly. This is negligible for a session measured in minutes or hours.
- The heartbeat bounds delay only while the process is running. Nothing runs while the app is terminated, and that case is covered by the OS releasing the activity.

### 2.16 User interface (Milestone 4)

**One owner, three surfaces.** The dashboard window, the menu bar item, and the settings window all read and command the single `SessionController`, through one `DashboardModel` and one `SettingsModel` created in `AppEnvironment`. No interface keeps its own copy of session state. The menu bar can start a session that the dashboard then shows, and vice versa. A test covers this.

**Layers.**
- `App/Presentation/` holds the models and pure logic, with no SwiftUI: `DashboardModel` (commands, validation, persistence), `DashboardSnapshot` (what is shown, built from inputs only), `SettingsModel`, `SessionSetup` (validated input), `AppPreferences` (`UserDefaults`), `LoginItem` (`SMAppService`), and `Copy` (all user-facing text and formatting).
- `App/Views/` holds SwiftUI views only. They read a snapshot and call model methods, and they never call the controller's state transitions directly.
- `NOVACore` and `NOVASystem` are unchanged by the interface except for two read-only queries on the controller: `remainingTime()` and `startRefusal(displayMode:duration:)`. The start checks now live in one function (`prepareStart`), shared by `startSession` and `startRefusal`, so the preflight cannot drift from the real start.

**Input validation.** Every duration passes through `SessionSetup.validatedDuration()` before reaching the controller. It rejects zero (below one minute) and anything above 1,440 minutes (24 hours). The Start button is disabled, with the reason in words, when validation fails or when the controller would refuse. The controller still makes the final decision, so the UI check can never permit something the controller would refuse.

**Defaults chosen for the interface.** These are UI choices, not product rules, and are listed for review:
- Display mode: "Allow display to sleep" (less battery use, and less intrusive than keeping the screen on).
- Duration: one hour.
- Persisted: the display mode and duration. Never persisted: any session, activity, or "was active" flag. A test confirms that a session is not restored after relaunch.

**Settings.** Battery protection on or off (default on), threshold 5 to 50% (default 20%), and launch at login (default off). Battery changes reach the controller immediately, through `updateBatteryProtection`. Lowering the threshold below the current charge can end an active session at once, which is intended. Launch at login uses `SMAppService.mainApp` (public API, macOS 13 and later). The system is the source of truth, so the toggle shows what macOS reports, and a refused change is reported with its reason. If macOS needs the user's approval, the settings say so.

**Error states.** A refused command never changes state, and its reason is shown in a dismissible banner: a duplicate start, a battery block, an invalid duration, an activity that could not be established, or a setup problem. The menu bar shows the same message.

**Accessibility and appearance.** Every control has a label. Dynamic values have VoiceOver values, and the remaining time is spoken as words ("1 hour, 5 minutes"). The status uses a symbol and text, never colour alone. Controls use system styles and semantic colours, so light and dark appearance follow the system. Animations are gated on Reduce Motion. Keyboard: Return starts, Command-period stops, Command-comma opens settings, and Command-Q quits. Focus uses the standard system focus ring.

**Menu bar and performance.** The menu bar label shows the remaining time while a session runs. Its first version used `TimelineView`, and measurement showed the status item's layout looping continuously, at 100% of a CPU core from launch, even when idle. The label now refreshes from a state-driven once-per-second tick, and idle CPU is about 1%. The lesson, now recorded in TECHNICAL_VALIDATION.md section 13: avoid `TimelineView` in a `MenuBarExtra` label.

**Test hook.** UI tests set `NOVA_UI_TESTING=1`. That selects a fixed AC power state, a separate preferences domain (`com.jacksonbusiness.nova.uitests`, cleared at launch), and an in-memory launch-at-login item. A developer's real preferences and login items are never touched by UI tests. The variable is read only at launch.

### 2.17 Performance and update discipline (Milestone 5)

**Rules that keep the interface cheap.**
- No timer runs while the app is idle. The dashboard's one-second refresh runs only while a session is active, because only then does a displayed value (remaining time) change with time. The menu bar label follows the same rule with a state-driven tick.
- Power is not polled for display. It is read when a view renders, and views re-render when a power-source notification or a wake arrives (`DashboardModel.notePowerChanged`). Power is not observable state, so this revision counter is what invalidates the views.
- The start preflight (`startRefusal`) runs only while the dashboard is idle. It does not run on every tick during a session.
- Animation is gated on Reduce Motion, including the numeric text transition.

**Regression guard.** The original menu bar `TimelineView` drove a continuous layout loop (100% of a core, see section 2.16). Two safeguards now exist: the menu bar label uses no `TimelineView`, and the dashboard's timeline exists only while a session runs. TECHNICAL_VALIDATION.md, section 15, records the measurements. A future change that reintroduces an always-on timeline would show up as idle CPU above zero in the same procedure.

**Lifecycle and teardown.** The observers are started once at launch and live for the whole process. `SystemLifecycleObserver` and `PowerSourceObserver` both have explicit `stop()` methods. `AppEnvironment.stopObserving()` calls them, but nothing calls it on termination, because the process exits and the OS releases the observers and the power-source run-loop source with it. This is deliberate, and it is documented rather than hidden.

### 2.18 Menu bar popover and main window (correction)

The menu bar item is now a custom popover, not a command list. `MenuBarExtra` uses the `.window` style and presents `MenuBarPopover`. It shows the NOVA identity and status, a shared progress dial (a countdown when active, a readiness state when idle), the start or stop control, display mode and duration (locked while a session runs), battery and protection status, and buttons for Open NOVA, Settings, and Quit.

The popover and the main window both read the same `DashboardModel`, and therefore the same `SessionController`. Neither holds session state. The dial is shared (`SessionDial`). Its logic is in `SessionDialModel`, which is tested without a view.

Refresh uses `ActiveTicker`, a state-driven once-per-second tick that runs only during a session. It replaces `TimelineView`, which is avoided inside menu-bar contexts.

Verification and limits are in TECHNICAL_VALIDATION.md, sections 17 to 19.

### 2.19 Scheduled power, assertion coordination, and history (expansion)

**One owner of power assertions.** `AssertionCoordinator` (NOVASystem) is the only code that begins or ends a `ProcessInfo` activity. Sources register with a display mode: `.manualSession` (through the unchanged `SessionController`, via the `ManualSessionActivity` adapter) and `.schedule(id)` (one per active schedule). The coordinator holds at most one OS activity, equal to the union of all sources (display on if any source needs it). Upgrades begin the new activity before ending the old one. A failed begin leaves the current, stronger activity in place.

**Scheduling.** `ScheduleEvaluator` (NOVACore, pure) answers two questions for a given `Date` and `Calendar`: which enabled schedules are active, and when the next start or end is. Overnight windows start on a selected day and end the next morning. Wall-clock times resolve with `matchingPolicy: .nextTime`: a nonexistent 02:30 on a spring-forward day becomes 03:00, and an ambiguous time takes its first occurrence. Windows are real intervals, so a window that straddles a DST change has its real length (tested: 01:30 to 04:00 on 8 March 2026 is 1.5 real hours).

**Reconciliation, not timers.** `ScheduleManager` (NOVASystem) reconciles on launch, on every edit, on wake, on system clock and time-zone change notifications, and when its one pending wake-up fires. The wake-up is armed for the next transition, so nothing decides activity from a repeating timer's count. A window that ended during sleep is released on wake. Each schedule's start and release is recorded once.

**Time zones.** The evaluator uses `Calendar.autoupdatingCurrent`, so a time-zone change is picked up on the next reconciliation.

**Restarts.** The schedules and the master switch are persisted (JSON, in preferences). The evaluator is a pure function of the instant, so a relaunch inside a window re-acquires it, and the next transition is the same as before the restart (tested).

**Manual sessions and schedules together.** A manual session and a schedule can both be active. They share the one OS activity. Ending either releases only its own requirement; ending a schedule never releases a manual session (tested with a real `SessionController` and `ScheduleManager` sharing one coordinator).

**History.** `ActivityLog` (NOVASystem) is a bounded (500 entries), persisted, newest-first log. `SessionController.eventSink` reports starts and ends; the composition root writes the power history. Battery-protection endings are recorded separately. Manual-session assertion refusals are recorded as `assertionFailed` entries, the same as schedule refusals. Entries describe what happened and contain no personal data.

**Presets.** `PowerPreset` (NOVACore) describes an assertion mode and a duration. Applying one starts an ordinary manual session through the same battery checks and 24-hour limit. "Until stopped" is capped at 24 hours. This is a confirmed product decision: unlimited sessions are not offered.

**AI Guardian.** `GuardianDecisionEngine` (NOVACore, pure) maps a request, a provider, the enabled flag, the mode, and the scope to a decision. Rules, in order: disabled is inert; no available provider is "integration unavailable"; Nothing never decides; an unclassified request is never approved; a category the provider does not recognize is unsupported; Full Permission never approves hard-restricted categories (credential access, destructive, administrative); Balanced always sends sensitive categories to a person; a category outside the configured scope goes to a person. `AgentProvider` declares what a provider can recognize and do. **The Claude Code adapter is partial.** `ClaudeCodeHook` (NOVACore) parses the documented `PreToolUse` input, classifies the tool, and encodes the documented output (`allow` or `ask`, never `deny`). `ClaudeCodeProvider` reports itself unavailable, because no transport delivers requests to NOVA. The app therefore approves nothing. Codex and Cursor have no adapter.

**Shared state.** The dashboard, the popover, the schedule section, the presets, and the history all read the same model objects created in `AppEnvironment`. The assertion coordinator is created once, and it is the only path to OS activities.

**Activity protocol isolation.** `ActivityProviding` is now `@MainActor`. Every caller is main-actor confined, so the coordinator needs no locks.

## 3. Feature-to-API mapping

| Feature | Mechanism | Status | Reference |
|---------|-----------|--------|-----------|
| One-click Keep Awake | `ProcessInfo.beginActivity` | Verified locally | 2.2 |
| Custom-duration sessions | Absolute `endDate`, timer, wake re-check | Designed; not implemented | 2.3 |
| Menu bar controls | `MenuBarExtra` | Designed; not implemented | 2.9 |
| Display sleep behavior | Activity options | Verified locally | 2.4 |
| Battery protection | IOPS reader and `BatteryProtection` rule | Rule verified; real trigger pending | 2.5 |
| Accurate power-state info | IOPS, NSScreen, controller state, NSWorkspace | IOPS verified; displays and NSWorkspace pending | 2.6 |
| Session-end notifications | `UNUserNotificationCenter` | Not verified (needs app bundle) | 2.8 |
| External-display and closed-lid explanations | Static, reviewed copy | Copy source not yet verified | [PLATFORM_CONSTRAINTS.md](PLATFORM_CONSTRAINTS.md) |
| Cleanup on end, quit, or crash | Single `end(reason:)` path, plus OS release | Verified locally | 2.3 |

## 4. Decisions that need your approval

These cannot be resolved from the brief alone.

1. **Distribution channel.** Mac App Store (sandbox mandatory, review required) or Developer ID notarized download. The architecture works for either. The sandbox has been validated for both. The choice affects signing and release tooling.
2. ~~Copyright holder and license.~~ **Confirmed:** MIT, Jackson Alamo, 2026.
3. **Launch at login.** Implemented as an optional toggle (off by default) using `SMAppService.mainApp`. Confirmed in the Milestone 4 brief. The launch-at-login toggle has not yet been exercised on a real login.
4. **Automatic updates.** Proposed: none in v1, to keep the no-network rule.
5. **Battery protection.** Confirmed: enabled by default, threshold 20%, configurable from 5 to 50%.
6. **Lid state display.** Proposed: do not show the lid state, because no public API provides it. Confirm.
7. **Session limits.** Confirmed: maximum 24 hours. Indefinite sessions are not offered, because the 24-hour limit applies to every session.
8. ~~Bundle identifier.~~ **Confirmed:** `com.jacksonbusiness.nova`.
9. **Localization.** Proposed: English only in v1.
10. **Dock presence.** Currently: a normal app with a Dock icon (the project does not set `LSUIElement`). Proposed: menu-bar-only (no Dock icon). Confirm before the menu bar is built.
11. **CI runner image and Xcode version.** Proposed: pin both once full Xcode is installed and a CI run has been checked.
12. **Sleep counts toward session duration.** Confirmed. A session of N hours ends N real hours after it started, including time the Mac is asleep (section 2.15).

## 5. Decisions I will make unless you object

- Swift 6 language mode for the package and the app.
- The latest Xcode that supports the macOS 14 SDK, pinned in CI.
- `ProcessInfo` activities as the primary keep-awake mechanism. Verified (section 2.2).
- Two-module local package (`NOVACore`, `NOVASystem`), as in 2.10.
- `UserDefaults` for preferences.
- XCTest only. No UI tests in the first milestone.
- Battery rule evaluated on power change, session start, and wake (2.5).

### 2.20 Notifications, battery warnings, presets, timeline, and reopen (Phase 3)

**Notifications.** `NotificationPolicy` (NOVACore, pure) defines nine categories, each with a default and a minimum repeat interval. `NotificationGate` posts only when the category is enabled, the system authorizes notifications, and the interval has passed. A denial records nothing, so a later permission does not inherit a suppressed event. `NotificationManager` (NOVASystem, `@Observable`, `@MainActor`) applies the gate and delivers through `NotificationCenterClient`. `SystemNotificationCenter` is the UserNotifications implementation. Its `ForegroundPresenter` delegate shows banners while NOVA is in front. Permission is requested only when a category is turned on from Settings, and only while the status is not yet determined.

Events reach the notifications through `NotificationRouter` (app layer): `SessionController` events for manual sessions, the power log's schedule and assertion entries for schedules, a manual start refusal (`DashboardModel.onAssertionFailure`), battery checks, and the end-of-session timer. The router owns no session state.

**Battery warnings.** `BatteryWarningPolicy` (NOVACore, pure) warns once per low period at or below the threshold, only on battery with a reading. Connecting power ends the period. Repeating is optional, every 15 minutes. It never changes a session. `NotificationRouter` checks battery state every 60 seconds, because the power-source notification does not fire on every percentage drop. Battery protection (ending sessions) remains a separate rule in `BatteryProtection`.

**Presets menu in the popover.** The popover calls `DashboardModel.applyPreset`, the same path as the main window. `activePresetName` is set only when a preset start succeeds, and cleared by a manual start or a stop.

**Timeline editing.** `WeeklyTimelineView` uses one `WeekGrid` for drawing and hit-testing, so a tap and the bar it lands on agree. A tap on a bar opens that schedule in the existing editor. A tap on an empty hour opens a new draft (`ScheduleDraft(day:hour:)`). Nothing is saved until the user presses Save, which keeps accidental taps harmless. Overlaps are drawn in a second colour. Drag-and-drop is not built.

**Dock reopen.** `AppDelegate` (app layer) implements `applicationShouldHandleReopen`, which calls the main window's `openWindow` action. That action is captured by `MainWindow` itself, not by the menu bar. `applicationShouldTerminateAfterLastWindowClosed` returns false, so closing the window leaves the menu bar item and any session running. The earlier menu bar workaround for launch-time presentation has been removed. The root cause of the launch-time absence is not identified (FEATURES.md).

**Settings.** Notification switches, the low-battery warning threshold and repeat option, and the permission status are in Settings. They are stored in `AppPreferences` as JSON. The system remains the source of truth for permission.

### 2.22 Lid-closed keep-awake (experimental, owner decision)

**Mechanism.** `pmset -a disablesleep 1` keeps the Mac awake with the lid closed, and `0` restores sleep. The setting is undocumented by `pmset(1)`, and it appears in `pmset -g` as `SleepDisabled`. `LidClosedSystem` (NOVASystem) reads it with `pmset -g`, which needs no privilege, and sets it with `sudo -n /usr/bin/pmset -a disablesleep N`, which the rule allows.

**Privilege.** `LidAdminScript.install` builds a fixed script that writes `/etc/sudoers.d/nova-lid`, checks it with `visudo -cf` before installing it, installs it root-owned with mode 0440, and checks the whole configuration with `visudo -c`, removing the file if that fails. The script is embedded as base64 and run through `osascript ... with administrator privileges`, so macOS shows its own prompt and NOVA never receives the password. The only variable is the user name, which `LidClosed.isValidUserName` checks first. `LidAdminScript.remove` resets the setting to 0 and deletes the rule.

**Rules.** `LidClosed` (NOVACore, pure) holds the exact sudo arguments, the parser, the sudoers text, the stop rules (battery at or below the limit, or on battery with no reading; serious or critical thermal state), and the watchdog decision.

**Safety.** `LidClosedModel` (app layer) is the only place that turns the mode on or off. It turns off at the battery limit or on heat (checked every 15 s), on quit (synchronously, in the will-terminate path), and it restores a stale value at launch. A heartbeat file is written while the mode is on. A LaunchAgent (`--lid-watchdog`, every 60 s) restores sleep when the heartbeat is more than 90 s old, which covers a crash. Turning it on checks the permission first and opens the setup sheet when it is missing. Setup and removal run off the main actor, so the window stays responsive during the prompt.

**Sandbox.** The App Sandbox is off, because the sudo rule cannot be used from a sandbox. The entitlements file is empty, apart from a comment. NOVA still has no network entitlement.

**Tests.** Pure rules, parsing, and generated text (NOVACore); the system layer with a fake runner, including `sh -n` and `visudo -cf` on the generated text (NOVASystem); the model with a scripted runner that decodes the admin script (app). None of them runs a real command as root.

**Time limit and notices.** `LidClosed.stopReason` checks heat, then battery, then the time limit. The time limit uses a monotonic clock, so time asleep counts. `LidClosed.RestoreReason` names every restore, and `noticeText(for:)` writes its notice. The model reports each restore through a callback passed in at creation. That callback is set before the first check, so a stale value found at launch is still announced. A watchdog reset writes a pending reason code, which the app delivers at its next launch.

**Not verified.** The admin prompt and the rule on a real Mac; whether `disablesleep` keeps a closed Mac awake; the watchdog under launchd; live notification delivery; the crash notice; behaviour across macOS updates.

## 6. Next steps

1. Push the branch and confirm the CI workflow runs green on GitHub (both jobs).
2. Run the physical procedures in TECHNICAL_VALIDATION.md, section 5, including the new sleep and deadline test (5.6). Record the actual results before relying on them.
3. Done (Milestone 2): the session model and its tests in `NOVACore`.
4. Done (Milestone 3): the main-actor session owner (`SessionController`), its lifecycle observers, and its tests with injected fakes. Physical behavior is still unverified.
5. Build the dashboard and menu bar on top of `SessionController`. Views read its state and send commands; they hold no session logic.
6. Verify on macOS 14, the deployment target.

## 7. Out of scope for v1

- Closed-lid or clamshell sleep control of any kind
- Changing system Energy settings or `pmset` values
- Scheduling, automation, or Shortcuts integration
- Network features, sync, or accounts
- Monitoring other apps' power assertions

## 8. Findings from validation

Details are in [TECHNICAL_VALIDATION.md](TECHNICAL_VALIDATION.md). Changes they caused:

1. **The `ProcessInfo` activity mechanism is confirmed** for both display modes. No change from section 2.2.
2. **Crash cleanup is handled by the OS.** Verified for exit, crash, SIGTERM, and SIGKILL. NOVA still ends activities on every normal path, so its own state stays accurate. No watchdog process is needed.
3. **The sandbox does not block any required operation.** Network is blocked by the absence of an entitlement, which is verified.
4. **Battery rule evaluation points changed.** The rule is now also checked on session start and on wake, not only on power-change callbacks (2.5).
5. **Battery change callbacks are not yet confirmed to fire on a real AC↔battery transition.** The physical test (TECHNICAL_VALIDATION.md, 5.1) decides whether the wake and session-start checks are the only reliable paths. Design already covers that case.
6. **Session end reasons gained `batteryProtection`.**
7. **Sandboxed command-line probes need an embedded bundle identifier.** Not an app defect. Noted so probe failures are not misread.
8. **Package location** is `Packages/NOVAKit`. `.gitignore` had a `Packages/` rule that would have hidden it; that rule was removed.
9. **The session controller is the only owner of the activity.** The generation guard, the single release path, and the rollback on activity failure are each tested. A mutation check confirmed that removing the generation guard, or committing state before the activity succeeds, makes tests fail.
10. **`ActivityProviding.beginActivity` now throws.** The production implementation does not throw. The change keeps the rollback contract honest for future providers.
11. **Deadlines use a monotonic clock**, not `Date`. This changed the Milestone 2 model, and its tests were rewritten. See section 2.15.
12. **A minimum-length bug was found and fixed.** `Duration` stores attoseconds, so `Double.leastNonzeroMagnitude` became a zero-length session. `SessionDuration.limited` now rejects such values.
13. **A menu bar `TimelineView` caused a 100% CPU loop** at launch. Fixed by a state-driven tick. Recorded in TECHNICAL_VALIDATION.md, section 13.
14. **The dashboard is driven by one owner**, so the menu bar and window cannot disagree. A test covers the start from each surface.
