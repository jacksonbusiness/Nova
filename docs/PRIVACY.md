# Privacy

NOVA is designed to hold as little data as it can, and to keep what it holds on your Mac.

## What NOVA stores (on your Mac only)

- **Settings:** display mode, duration, battery protection and its threshold, low-battery warning settings, notification choices, launch at login, schedules, custom presets, the AI Guardian switch and mode. Stored in the app's preferences.
- **Power activity history:** short messages such as "Started a 2-hour session" or "Activated Work hours". Bounded to 500 entries. Clear it at any time in Activity.
- **AI Guardian history:** the agent's name, the request category, the mode, the outcome, and a short explanation. It never stores request content, prompts, file contents, credentials, or secrets. Empty today, because no agent is connected.

## Notifications

NOVA's notifications are local. They are handed to macOS, which shows them and may keep them in Notification Center. NOVA does not send them anywhere else. Notification text names the event and, where relevant, a schedule name, a battery percentage, or a time remaining. It never includes AI request content. Anyone who can see your screen or lock screen may see a notification, depending on your macOS notification settings.

## AI Guardian requests

The Claude Code adapter reads the tool name and, for shell commands and file tools, the command text or file path, in memory, to classify the request. It stores nothing from a request: only the category and outcome reach the history, as described above. Today no transport delivers requests to NOVA, so no request is read.

## What NOVA never does

- It sends no data over the network, and it has no network entitlement.
- It has no analytics, telemetry, crash reporting SDK, or advertising identifiers.
- It collects no credentials.
- It does not read other applications' data.
- It does not read your location. Schedules use the local time zone only.

## AI Guardian

Disabled by default. Turning it on is always a deliberate action. While it is off, NOVA monitors no AI agent and changes no agent setting.

## Deleting data

Clear the history in Activity. Delete schedules and custom presets in their sections. Turn notifications off in Settings. Removing the app removes its preferences; macOS removes notifications when the app is deleted.

## Lid-closed mode

- NOVA writes local files: a heartbeat timestamp in `~/Library/Application Support/NOVA/lid-heartbeat` while the mode is on, a pending-notice reason code in `lid-pending-notice` after a watchdog reset (deleted after the next launch), and a LaunchAgent file in `~/Library/LaunchAgents/` after you set it up. They are removed when you remove the permission, except the pending notice, which the next launch deletes.
- The sudo rule in `/etc/sudoers.d/nova-lid` records only your user name and the two commands it allows.
- The mode reads the battery level, the thermal state, and the `pmset -g` setting on your Mac. None of it leaves the Mac.
- NOVA has no network entitlement, and the app is no longer sandboxed. Nothing in the app sends data off the Mac.

