# Platform Constraints

This document records what NOVA can and cannot do on macOS 14 and later, and how each planned feature maps to supported APIs. Contributors and reviewers should check new features against it.

## 1. Hard rules

1. **Supported APIs only.** Use public Apple frameworks and documented system behavior. No private frameworks, private selectors, undocumented IOKit or IORegistry keys, kernel extensions, or techniques that depend on undocumented behavior.
2. **No closed-lid sleep override.** NOVA does not override, bypass, disable, or modify closed-lid (clamshell) sleep. Do not write code, docs, UI text, or marketing copy that claims or implies otherwise.
3. **No misleading claims.** Every feature description must match what the app does on supported macOS versions. Describe requests to the system, not guarantees about the outcome.
4. **No system settings changes.** NOVA does not write Energy settings, `pmset` values, or other system preferences.
5. **Deployment target: macOS 14 or later.**

## 2. What macOS guarantees and does not guarantee

A keep-awake activity asks macOS not to idle-sleep. macOS can still sleep the Mac in these cases, and the app must say so where relevant:

- The user closes the lid, unless macOS's own conditions for keeping a closed Mac awake are met (see section 4).
- The user chooses Sleep from the Apple menu, or sleep is triggered by a shortcut or another app.
- The battery reaches a critically low level.
- Thermal or hardware protection requires it.
- The Mac is forced to sleep by the system for another reason.

NOVA must not describe a session as "guaranteed" or "always" awake.

## 3. Feature feasibility

Each feature is marked as one of:

- **Achievable**: a documented public API covers it.
- **Achievable, verified locally**: a documented public API covers it, and the behavior was tested on the development Mac (macOS 27.0.1). Some items still need a physical test or a macOS 14 check, as noted.
- **Achievable, not yet verified**: a documented public API covers it, but no test has been run yet.
- **Not achievable**: no supported API exists. The feature is not built. Explanation text may be shown instead.

Evidence and limits are in [TECHNICAL_VALIDATION.md](TECHNICAL_VALIDATION.md).

| Feature | Status | Supported API / approach | Notes |
|---------|--------|--------------------------|-------|
| One-click Keep Awake | Achievable, verified locally | `ProcessInfo.beginActivity(options:reason:)` with `.idleSystemSleepDisabled` | Creates and releases the system-sleep assertion (verified). Not yet verified: that the Mac actually stays awake through an idle timer (physical test 5.2). macOS 14 not tested. |
| Custom-duration sessions | Model verified by unit tests; timer not yet built | Absolute `Date` end time in `SessionMachine` (NOVACore), a scheduled timer, and a re-check on `NSWorkspace.didWakeNotification` | The machine enforces the maximum and records expiry at the scheduled end, including after sleep. Scheduling the real timer and wake observer is not yet implemented or tested on hardware. |
| Keep display on, or allow display sleep | Achievable, verified locally | Both flags for keep-display-on; system-only flag for allow-display-sleep | Verified: the display flag creates a display assertion, and the system-only mode creates only the system assertion. Display behavior on screen is not yet observed (test 5.5). |
| Battery protection | Achievable, rule verified | IOPS reader plus `BatteryProtection` rule, evaluated on power change, session start, and wake | Rule verified against live readings. Real threshold trigger needs discharge (test 5.3). |
| Menu bar controls | Achievable, builds and launches; interaction partly tested | `MenuBarExtra` (macOS 13+), with a state-driven label refresh | Idle CPU was 100% with a `TimelineView` label; fixed (see TECHNICAL_VALIDATION.md, section 13). Menu commands are covered by model tests and by a UI test where the status item is exposed. |
| Accurate power-state information | Achievable, partly verified | IOPS power-source APIs (verified), `NSScreen` and `CGDisplayIsBuiltin` for displays (not yet tested), NSWorkspace sleep and wake notifications (not yet tested), NOVA's own session state | Reports only what NOVA can read. |
| Session-end and other notifications | Implemented; delivery not verified on a real Mac | `UNUserNotificationCenter` with local notifications, and a `UNUserNotificationCenterDelegate` so banners show while NOVA is in the foreground | Requires an app bundle and user permission, requested when a category is turned on. A denial is respected. macOS decides whether a banner, sound, or list entry appears. |
| Reliable cleanup on end, quit, or crash | Achievable, verified locally | One release path (`SessionController.releaseAfterEnd`), called on user stop, deadline, battery rule, and `applicationWillTerminate` | Verified for normal end, exit, crash, SIGTERM, and SIGKILL: the OS releases the assertions in every case. The controller path is verified with a real-system probe for expiry, stop, and simulated quit. |
| Launch at login | Achievable (public API), not yet verified on a real login | `SMAppService.mainApp.register()` and `unregister()` (macOS 13+) | Off by default. The system may require the user's approval in Login Items. NOVA reports the system's state, and stores none of its own. |
| Expiry while the Mac sleeps | Achievable, not verified on hardware | Monotonic deadline (`ContinuousClock`, which continues during sleep), a wakeup at the deadline, and a re-check on wake | Unit-tested with fake clocks. The physical test in TECHNICAL_VALIDATION.md, 12.1, must confirm the clock behavior. |
| Wake and power-source reactions | Achievable, partly verified | `NSWorkspace.didWakeNotification`; IOKit run-loop power-source notification; heartbeat every 60 s as a backstop | The power notification was observed firing during a real run. Wake and charger changes have not yet been exercised (12.2, 12.3). |
| External-display requirement explanation | Achievable (text only), source not verified | Static, reviewed copy | Describes macOS's behavior; does not detect or control it. Copy must be checked against Apple's current support article. |
| Closed-lid requirement explanation | Achievable (text only), source not verified | Static, reviewed copy | See section 4. Does not detect or control the lid. |
| Showing current lid (clamshell) state | **Not achievable** | No public API reports lid state. The IORegistry key is undocumented and is forbidden. | Not built. Requires your approval to omit (see the architecture document). |
| Keeping a closed Mac awake | **Not achievable** | Not supported by any public API | Not built, and must not be promised. |
| Changing Energy settings or `pmset` | **Not achievable within rules** | Not offered as a supported public API for this purpose | Out of scope. |

## 4. Closed-lid requirement explanation

The app may explain the conditions Apple publishes for using a Mac with its display closed. These conditions are described in Apple's support documentation. Before any copy ships, the wording must be checked against the current Apple support article, and must:

- state that NOVA cannot keep a Mac awake when the lid is closed;
- describe the external-display, power, and peripheral conditions Apple documents, without restating them as NOVA's own feature;
- avoid implying that a session will survive lid closure.

## 5. Feature review checklist

For any platform-facing change:

- [ ] Every system API used is public and documented by Apple.
- [ ] No private frameworks, selectors, IOKit or IORegistry keys, or undocumented behavior are relied upon.
- [ ] Any power, sleep, display, or lid-related behavior is described only as a request to the system.
- [ ] Any feature marked "not yet verified" has a recorded test result in TECHNICAL_VALIDATION.md before it is marked done.
- [ ] No system settings are read or written, except where a supported API needs a read for accurate status.
- [ ] User-facing text does not promise behavior macOS does not guarantee (section 2).
- [ ] Entitlements and permissions are documented and requested only when needed.

## 6. Reporting a concern

If you believe a planned feature would violate these rules, raise it in an issue before writing code.

## 7. Expansion features (scheduling, presets, history, AI Guardian)

| Capability | Platform basis | Limits |
|---|---|---|
| Keep the Mac awake during a schedule window | `ProcessInfo` activity, through the assertion coordinator | Applies only while the Mac is running and awake. A closed laptop still sleeps unless macOS's own conditions hold. |
| Keep the display on | `ProcessInfo` activity with the display option | macOS may still turn the display off for its own reasons. |
| Schedule times | Local calendar and time zone; clock and time-zone change notifications | Clock changes apply on the next reconciliation. |
| Wake a sleeping or shut-down Mac | **Not supported** | An application cannot wake or power on a Mac. NOVA does not claim otherwise. |
| Override closed-lid sleep | **Not supported** | Closed-lid behaviour is controlled by macOS. |
| Override critically low battery, thermal protection, or a user's Sleep command | **Not supported** | Assertions do not override these. |
| Dock click and reopen | Achievable (public AppKit API), partly verified | `NSApplicationDelegate.applicationShouldHandleReopen(_:hasVisibleWindows:)` reopens the main window; `applicationShouldTerminateAfterLastWindowClosed` returns false | Verified by scripting a reopen request against the running app. Not verified inside XCUITest. |
| Low-battery warnings | Achievable (IOPS, already used), rule unit-tested | Power-source reading and a periodic check, plus the existing power-change notification | Reads battery state only. Not verified against a real discharge. |
| Claude Code permission hook | Achievable for the documented hook format; no transport yet | A command hook reads `PreToolUse` JSON on stdin and prints `hookSpecificOutput.permissionDecision` (allow, deny, ask, defer), per Claude Code's hooks reference | NOVA's adapter parses and encodes this format and never sends `deny`. No delivery path from the hook to NOVA exists yet, so nothing is decided live. |
| Codex and Cursor permission hooks | Not yet researched | See section 8 | Not built. |
| AI agent permission decisions (other agents) | No supported interface has been verified for them | Each provider must be integrated through an explicitly documented mechanism before NOVA claims it. No private APIs, process injection, or dialog manipulation. | None built. |

## 8. AI agent integrations: documentation status

- **Claude Code:** a documented `PreToolUse` hook (Claude Code hooks reference, code.claude.com/docs/en/hooks). NOVA implements the request and response format and classification. The transport is not built.
- **OpenAI Codex and Cursor:** see the research note in FEATURES.md. Nothing is implemented for either.
