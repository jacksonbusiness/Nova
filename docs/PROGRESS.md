# Progress

This file records what has been built, what has been verified, and what has not. It is a plain record, not a plan. For the feature-by-feature status, see [FEATURES.md](FEATURES.md). For the release history, see [CHANGELOG.md](../CHANGELOG.md).

Status words mean:

- **Verified:** checked by a test or a command run on this Mac, and the result is recorded.
- **Built:** the code exists and compiles, but it has not been run in the way it will be used.
- **Not verified:** needs a physical test, a real admin prompt, a live CI run, or a real notification, and none has been done.

## Repository and CI

- The repository is `jacksonbusiness/Nova` on GitHub. It is **public**.
- The baseline commit `0d810a1` ("Initial NOVA baseline") is on `main` and was pushed. The CI workflow ran on it, run `51898192284`. Both jobs passed: the required build-and-test job, and the informational UI job. The workflow pins `macos-26` and Xcode 26.6. The local builds used Xcode 27.3.
- Local commits on `main` after the baseline (lid-closed mode and its documentation) are **not pushed**.
- A feature branch `wip/guardian-claude-hook` holds the AI Guardian work. It is also not pushed.

## Lid-closed keep-awake (experimental)

**Built and on `main`.** The commits are `e9eda96` (the feature), `7407244` (its documentation), and the commits that follow for the time limit and restore notices.

**What it does.** The user can keep the Mac awake with the lid closed. It sets `pmset -a disablesleep` to 1 and back to 0. `pmset` does not document that setting, so it may stop working in a macOS update.

**Setup and removal.**

- The first time the user turns the switch on, a setup screen says what will change. It names the one sudo rule, and states that the password goes to macOS, not NOVA.
- Continuing shows macOS's own administrator prompt, through `osascript ... with administrator privileges`.
- The admin script installs `/etc/sudoers.d/nova-lid`. It checks the file with `visudo -cf` before installing, installs it root-owned with mode 0440, and checks the whole configuration with `visudo -c`, removing the file if that check fails.
- The rule allows exactly two commands for the installing user, with no password: `pmset -a disablesleep 1` and `pmset -a disablesleep 0`.
- Remove Permission turns sleep back on, deletes the rule, and removes the watchdog. It also asks for the administrator password.

**Safety rules.**

- Time limit: 8 hours by default. The user can choose 1, 2, 4, 8, or 12 hours, or no limit. The clock is monotonic, so time asleep counts.
- Battery: turns off at or below the user's limit (default 20%, range 5–50%) while on battery. A missing battery reading on battery also turns it off.
- Heat: turns off on a serious or critical thermal state.
- Quit: restores sleep synchronously before NOVA exits.
- Crash: a LaunchAgent watchdog runs every 60 seconds. If the heartbeat file is more than 90 seconds old, it restores sleep.
- Launch: a value left on by an earlier run is restored at launch.

**Notifications.** Each restore names its reason: time limit, low battery, heat, quit, crash, or turned off by the user. Live restores post immediately. After a watchdog reset, the notice is stored and shown when NOVA next opens.

**Moving the app.** The watchdog points at the app's location. If NOVA is moved, turn the switch off, remove the permission, and set it up again from the new location.

**Verified on this Mac:**

- The package builds with zero warnings. All package tests and app unit tests pass, and so do the UI tests, in the final verification recorded in the commit messages and the final report.
- The generated admin script passes `sh -n`, and the generated rule passes `visudo -cf`.
- `sudo -n -l` reports "not allowed" when no rule is installed, so the permission check works without prompting.
- `pmset -g` reads the sleep setting without privileges.
- The app binary's watchdog mode (`NOVA --lid-watchdog`) exits with status 0 in about 60 ms, opens no window, and does not change sleep when sleep is normal.
- The tests use fake and scripted runners. None of them runs `pmset`, `sudo`, or `osascript` for real.

**Not verified:**

- The admin prompt and the installed rule, on a real Mac, with the real password.
- That `disablesleep` keeps a closed Mac awake, on any hardware, on power or on battery.
- The automatic restore for the time limit, battery, heat, and quit, run live.
- The watchdog running under launchd, and restoring sleep after a real crash.
- Delivery of a notification in a live session, and of the crash notice after the next launch.
- Behaviour across macOS updates.

### Field failure and diagnosis (26 December 2026)

A real test on the developer's Mac: `while true; do date; sleep 10; done` with the lid closed. The log had gaps of about 1.5 and 2 minutes.

**Root cause: lid-closed protection was never active.** The one-time setup had not been run, so `/etc/sudoers.d/nova-lid` did not exist and `pmset -a disablesleep` was never set. Without it, closing the lid sleeps the Mac. The keep-awake session holds ordinary idle-sleep assertions, and those do not stop clamshell sleep.

Evidence, read without changing any setting:

- `/etc/sudoers.d/nova-lid` absent; `sudo -n -l /usr/bin/pmset -a disablesleep 1` asks for a password.
- `pmset -g` reported `SleepDisabled 0`.
- The watchdog LaunchAgent was not loaded, and no heartbeat or pending-notice file existed.
- `pmset -g log` at 09:10:07 and 09:15:21 shows `Entering Sleep state due to 'Clamshell Sleep'`, and each gap ends with a wake from the lid. Other sleeps in the window were maintenance sleeps.
- The running NOVA process was the Debug build from the current `main` code.

**Why it looked on.** Nothing in the interface said plainly that protection was off. A running keep-awake session looked like protection.

**Fixed in code (not yet checked on hardware).**

- A single protection state (`not set up`, `ready but off`, `active`, `unverified`). It reads `active` only when macOS confirms that sleep is disabled.
- Starting a keep-awake session while protection is not set up stops at a dialog: set it up, start without it, or cancel. Presets go through the same check. Tests and UI tests are not affected.
- The protection status shows in the Overview, next to the switch, and in the menu bar popover.
- The status is polled from macOS every 10 seconds while the window is open.

**Not explained.** The "display may sleep" run that seemed fine. The power log does not show what was different in that run. It needs to be checked again after setup.

**What remains.** Setup itself needs the administrator password, which NOVA does not see. Until setup is done, closing the lid will sleep the Mac. The steps are in USER_GUIDE.md.

### Field test after setup (26 December 2026)

Setup was completed by the developer. The test was `while true; do date; sleep 10; done` with the lid closed, in lid-closed mode.

- **09:25–09:37, plugged in:** no gaps. The loop ran at 10-second intervals throughout.
- **09:37–09:40, on battery ("not plugged in"):** no gaps.

Checked afterwards on the same Mac: the power log shows no sleep entries in the 09:24–09:40 window, and `pmset -g` reads `SleepDisabled 1` with the sudo rule in place.

**What this shows:** with setup complete and lid-closed mode on, closing the lid did not sleep the Mac, on power and on battery, for the durations above. **What it does not show:** the time limit, the battery limit, heat, quit, or crash restores, which have not been run on hardware. Nor does it cover lid-closed use over a longer period, or the mode on other Macs.

## AI Guardian: Claude Code hook (on `wip/guardian-claude-hook`)

**Built.** Commit `896e495` on the WIP branch. It contains:

- a `PreToolUse` command hook that runs NOVA's own binary in a hook mode and talks to the running app over a local, owner-only Unix socket;
- an opt-in installer that adds one entry to a Claude Code settings file the user chooses, after showing the entry;
- a decision bridge that answers `allow` or `ask` only, never `deny`, and records each decision in the activity history without the command text;
- unit tests, including real-socket transport tests and a check that the bridge never answers `deny`.

Checked on this Mac: the real app binary, run in hook mode with the app running, returned `allow` for a read and `ask` for a shell command and for a destructive command. With the app stopped, it printed nothing and exited 0.

**Not verified.** A live Claude Code session calling the hook.

**Blocked on the WIP branch.** The launch UI test fails on that branch: XCUITest cannot activate the app ("Running Background"). The same test passes on `main`. The cause is in the WIP branch's changes. I ruled out the new file-access entitlement and the hook-mode check at launch. I did not identify the cause.

**Not started.**

- OpenAI Codex. A documented `PermissionRequest` hook exists, and it returns only `allow` or `deny`, with no `ask`. The full page has not been read, so its exact input format is unknown.
- Cursor. Its `beforeShellExecution` hook is documented with `ask`, but community reports say `ask` is not enforced. The Cursor documentation also disagrees with itself about failure behaviour. Nothing is built.

## Next steps

1. Run the admin setup on this Mac, then check the rule with `sudo -n -l /usr/bin/pmset -a disablesleep 1`.
2. Test lid-closed mode with the lid closed, on power and on battery. Record what happens.
3. Fix the WIP branch's UI regression, or decide whether to drop it.
4. Read the full Codex hooks page from the official site, then decide.
5. Decide on pushing the local commits on `main`.
