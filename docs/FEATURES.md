# NOVA Features: Implemented, Partial, and Not Implemented

This file is the honest status of every feature in the expansion brief. "Implemented" means code exists, is tested, and was checked as described in TESTING.md. Anything else is listed as partial or not implemented.

| Feature | Status | Notes |
|---|---|---|
| Manual keep-awake session with countdown | Implemented | Monotonic deadline; 24-hour maximum. |
| Session presets: 30 min, 1 h, 2 h, 4 h, 8 h | Implemented | As built-in presets: Work (4 h), Downloading (8 h), Presenting (2 h, display on), Development (2 h). |
| "Until manually stopped" | Implemented | Confirmed decision: until stopped means up to 24 hours. Unlimited sessions are not offered. |
| Schedules: create, edit, delete, enable, master switch | Implemented | Stored locally. |
| Schedules: daily, weekday, weekend, individual days, custom days | Implemented | Via day selection and the Weekdays, Weekends, and Every day shortcuts. |
| Overnight schedules | Implemented | A window that starts on a selected day and ends the next morning. |
| Overlapping and multiple schedules | Implemented | One shared assertion; no duplicates. |
| Daylight saving time and time-zone changes | Implemented | Evaluated in local time; tested with fixed dates. |
| Manual clock changes and wake | Implemented | Re-evaluated on each change and wake. |
| Next activation and release shown | Implemented | Scheduling section and popover. |
| Weekly timeline | Partial | Tap a bar to edit that schedule; tap an empty hour to create one there. Overlaps are drawn in orange. No drag-and-drop. The list and editor are the accessible alternative. |
| Assertion coordinator (manual and scheduled together) | Implemented | One OS activity; the union of all sources. |
| Prevent idle system sleep / prevent display sleep | Implemented | Via `ProcessInfo` activity options. |
| Battery protection and charger detection | Implemented (existing) | Threshold 5–50%, default 20%, on by default; ends a session only on battery. |
| Low-battery warnings (separate from protection) | Implemented, not hardware-verified | Default 20%, configurable 5–50%, optional repeat every 15 minutes. Silent on AC power. Never ends a session. Unit-tested; not yet checked on a real battery. |
| Local power activity history | Implemented | Bounded to 500 entries; clearable; no personal data. |
| AI Guardian history | Implemented | Empty until an integration exists. |
| Native notifications | Implemented, not device-verified | UserNotifications with per-category settings, a denied-permission state, duplicate and spam limits. Wired to scheduled, manual, battery, and assertion-failure events. Guardian categories are not wired yet (no request source). Delivery on a real Mac was not checked. |
| Menu bar companion | Partial | Popover shows status, countdown, start and stop, presets menu, active preset with remaining time, schedule line, and the main actions. The popover could not be captured in a screenshot yet. |
| AI Guardian: off by default, explicit enable | Implemented | |
| AI Guardian: three permission modes | Implemented as policy | Full Permission, Balanced, and Nothing decide through a tested engine. No agent feeds requests into it yet. |
| AI Guardian: risk categories, classifier input | Implemented as policy | Categories and rules exist. A Claude Code classifier exists for its tools; other sources have none. |
| AI Guardian: Claude Code integration | Partial | Parses the documented PreToolUse input, classifies tools, maps decisions to allow or ask, and never denies. Tested with mock payloads. No transport delivers requests to NOVA yet, so the provider reports unavailable and nothing is decided on a real request. |
| AI Guardian: OpenAI Codex integration | Not implemented | A documented PermissionRequest hook exists. See research notes below. Nothing is built. |
| AI Guardian: Cursor integration | Not implemented | A documented beforeShellExecution hook exists, with fail-open defaults. See research notes below. Nothing is built. |
| Lid-closed keep-awake | Implemented, experimental, not verified on hardware | Opt-in. Setup not run on the developer's Mac until a field test on 26 December 2026 showed sleep on lid close; a start guard and a plain protection status were added. See PROGRESS.md. One admin-approved sudo rule (two exact commands). Uses `pmset -a disablesleep`, which Apple does not document. Time limit (8 h default, changeable, or none), battery limit, heat, quit, and a watchdog after a crash; each restore posts a notification with its reason. The admin prompt, a real closed-lid test, and the watchdog under launchd have not been run on hardware. See PLATFORM_CONSTRAINTS.md section 8. |
| Powering on a shut-down Mac | Not supported | An application cannot do this. |
| Auto-updates, telemetry, analytics, networking | Not present | By design. |

## Research notes: AI agent approval interfaces (documentation only)

These come from search summaries that point to official pages. The full pages were not fetched, so re-check each one before building.

**Claude Code (`PreToolUse`).** Source: code.claude.com/docs/en/hooks. A command hook reads JSON on stdin and returns `hookSpecificOutput.permissionDecision` as allow, deny, ask, or defer. NOVA's adapter is built against this format. It is not connected to any transport.

**OpenAI Codex (`PermissionRequest`).** Source: developers.openai.com/codex/hooks. The hook runs when Codex is about to ask for approval. It can return allow or deny in `hookSpecificOutput` with `hookEventName` set to `PermissionRequest`. If no hook decides, the normal approval prompt appears. If hooks disagree, any deny wins. Plain stdout is ignored. Background hooks cannot control the operation, so a permission hook must run synchronously. Community notes say `PreToolUse` does not support `ask` in Codex, which I did not confirm in the official page. Codex's approval flags and `/permissions` command are documented in the CLI reference. Not built.

**Cursor (`beforeShellExecution`).** Source: cursor.com/docs/hooks. The hook returns `permission` set to allow, deny, or ask, with messages for the user and the agent. Exit code 2 blocks the action. Crashes and timeouts allow it by default unless `failClosed` is set. Invalid JSON blocks a permission hook. The matcher is tested against the full command text. Two Cursor pages describe the hook differently, so the current one needs confirming. A forum thread says a hook cannot see whether the user approved an approval card. Not built.

**Implications for NOVA.** Codex offers allow and deny, and NOVA only needs allow and ask, so an allow-only Codex path is plausible once a transport exists. Cursor's fail-open default means a NOVA hook that crashes or times out would silently allow the action, so any Cursor integration must set `failClosed` and must be tested for that. Neither integration is built, and each needs a documented, tested transport first.
