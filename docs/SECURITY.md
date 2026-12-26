# Security Model

NOVA is a power-management utility. Its security posture is about not exceeding what it asks macOS for, and about never granting permissions on anyone's behalf.

## Principles

- **Least privilege.** The App Sandbox is on. The only power API used is the public `ProcessInfo` activity API. NOVA requests no entitlement beyond the sandbox and needs no file or network access.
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
