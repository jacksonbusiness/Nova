# Security Model

NOVA is a power-management utility. Its security posture is about not exceeding what it asks macOS for, and about never granting permissions on anyone's behalf.

## Principles

- **Least privilege, changed by an owner decision.** The App Sandbox is off, because lid-closed mode needs a sudo rule that the sandbox forbids. NOVA still has no network entitlement and makes no network connections. Its only elevated action is the one sudo rule below, which can run only `pmset -a disablesleep 1` and `0`.
- **One owner of power assertions.** `AssertionCoordinator` is the only code that begins or ends a power activity. Every manual session and schedule registers with it, so none can leak an assertion or release another's.
- **Safe failure.** If macOS refuses an assertion, the request is reported as failed, recorded in history, and sent as a notification if you turned that on. Nothing is held. A failed release keeps the stronger activity, never the weaker one.
- **Cleanup.** Ending a source releases its requirement exactly once. Quitting ends the manual session. The OS releases a process's assertions when it exits, which was verified for normal exit, crash, SIGTERM, and SIGKILL (TECHNICAL_VALIDATION.md, section 3).
- **Closing a window is not quitting.** The application delegate keeps the app running when its last window closes, so the menu bar item and any active session stay.

## Notifications

- Permission is requested only after the user turns a notification category on. A denial is respected: NOVA does not ask again on its own.
- Notification text contains no request content, prompt, file path, or secret. It names an event, and where relevant a schedule name, a percentage, or a time.
- Notifications are local. They are not sent off the Mac.

## AI Guardian threat model

Agent requests and any provider output are untrusted input.

- **Off by default.** No monitoring, no decisions, no changes to agent settings while off.
- **No silent approval.** An unclassified request is never approved automatically. A request whose provider cannot be reached is reported as unavailable, never as approved. A request that the provider cannot forward to a person is reported as unsupported.
- **Hard floor.** Credential access, destructive operations, and administrative changes always require a person, in every mode.
- **Balanced by default.** When enabled, Balanced is the default mode. Balanced sends network access, external changes, credential access, destructive, and administrative requests to a person, whatever the scope.
- **Nothing mode** never decides and never changes an agent's permission workflow.
- **Never deny.** NOVA never returns a denial. Its Claude Code output is either `allow` for an in-scope, approved request, `ask` for a request that needs a person, or no output at all.
- **Hook input is sensitive.** Claude Code's hook input includes shell command text and file paths. The adapter reads it in memory only to classify it, and stores nothing from it.
- **Documented interfaces only.** The Claude Code adapter follows the hook contract in Claude Code's hooks reference. It uses no private API, process injection, undocumented dialog manipulation, accessibility control of other apps, or changes to another application's permissions.
- **Not yet built, so not exercised.** No transport delivers requests from Claude Code to NOVA, and no other provider exists. The provider reports itself unavailable, so no live decision is made. Any transport must be reviewed against this section before it ships.

## Reporting a vulnerability

See SECURITY.md in the repository root.

## Lid-closed mode (experimental)

- **One rule, two commands.** `/etc/sudoers.d/nova-lid` is root-owned, mode 0440, and checked with `visudo` before and after it is installed. It allows only `/usr/bin/pmset -a disablesleep 1` and `0` for the installing user, with no password. The user name is checked against a strict pattern before the rule is built.
- **Password.** Installing and removing the rule go through macOS's administrator prompt. NOVA never receives the password and never stores it.
- **Admin script.** The script run as root is fixed text, embedded as base64. Its only variable is the validated user name, and it runs no other command as administrator.
- **Failure restores sleep.** Turning the mode off, the time limit, quitting, the battery limit, serious heat, and a stale heartbeat all set sleep back to normal, and each one is named in a notification. A LaunchAgent (`com.jacksonbusiness.nova.lidwatchdog`) runs every 60 seconds and restores sleep when the heartbeat is more than 90 seconds old. Launch also restores a value left by an earlier run.
- **Undocumented setting.** `pmset -a disablesleep` is not documented by Apple. The feature may stop working in a macOS update, and the app says so.
- **Pending notice.** When the watchdog restores sleep, it writes a short reason code to `~/Library/Application Support/NOVA/lid-pending-notice`. The app reads it once at launch and deletes it. The file holds no user data.
- **Removal.** Remove Permission deletes the rule, restores sleep, and removes the LaunchAgent. The docs give the Terminal commands to do the same by hand.

