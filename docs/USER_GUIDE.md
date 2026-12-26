# NOVA User Guide

NOVA keeps your Mac awake when you ask it to, and only then.

## Keeping the Mac awake now

Open NOVA from the menu bar cup, or from its window. Choose whether the display may sleep, pick a duration (up to 24 hours), and press **Start Keeping Awake**. Press **Stop** to end it early.

Closing the main window does not quit NOVA. The menu bar item and any running session stay. Click the Dock icon, or open NOVA again, to bring the window back.

## Presets

Presets start a session with a fixed mode and duration. There are four built-in presets: **Work** (4 hours), **Downloading** (8 hours), **Presenting** (2 hours, display stays on), and **Development** (2 hours). You can create your own.

- In the main window, open **Presets** and press **Start**.
- In the menu bar popover, choose **Start a preset**. While a preset runs, the popover shows its name and the time left.

Presets follow the same battery protection and 24-hour limit as any session.

## Schedules

Open **Scheduling**. Create a schedule with a name, the days it runs, its start and end times, and whether the display may sleep. Overnight windows are supported: a Saturday 22:00 to 01:00 schedule runs until 01:00 on Sunday. Turn schedules off with the switch at the top to stop enforcing all of them.

The weekly timeline shows when each schedule is active, and when two schedules overlap the shared time is drawn in orange.

- **Tap a bar** to open that schedule in the editor.
- **Tap an empty hour** to start a new schedule at that hour on that day. It lasts one hour until you change it. Nothing is saved until you name it and press Save.
- The timeline does not support drag-and-drop. Use the editor to change start and end times and days. The schedule list gives the same information as text.

NOVA keeps the Mac awake only inside a schedule's window. It does not wake a sleeping Mac, and it cannot keep a closed laptop awake (see the limits below).

## Battery protection and battery warnings

These are two separate settings in Settings.

- **Battery protection** ends a session when the battery reaches the threshold you choose (5–50%, default 20%). It applies only on battery, and only when you turn it on. Connecting power never ends a session.
- **Low-battery warning** sends a notification when the battery reaches its warning threshold (5–50%, default 20%) while on battery. It never ends a session. You can repeat it every 15 minutes while the battery stays low. Warnings stop when the Mac is connected to power.

## Notifications

NOVA sends macOS notifications only for events you turn on in Settings. Each category has its own switch:

- a scheduled session starts or ends;
- a manual session is about to end, or has ended;
- the battery is low, or battery protection stops a session;
- NOVA cannot keep the Mac awake;
- AI Guardian needs your approval, or an AI integration is unavailable.

The first time you turn a notification on, macOS asks for permission. If you refuse, NOVA cannot send notifications, and Settings explains where to allow them: System Settings › Notifications. NOVA never repeats the same notification within a short time. Banners, sounds, and how they appear are controlled in macOS.

## Activity

**Activity** shows what NOVA did: sessions started and ended, schedules activated and released, battery protection events, and any time macOS refused a request to keep the Mac awake. Clear it at any time.

## AI Guardian

Off by default. Turn it on only if you want NOVA to consider AI agent permission requests. When you turn it on, it uses Balanced mode and read-only scope.

NOVA contains a Claude Code adapter for the documented hook format. **No agent is connected yet**, so AI Guardian approves nothing today. It never denies a request, and it never approves a request it cannot classify.

## Limits you should know

- **Closed lid:** by default macOS sleeps the Mac when the lid closes, and NOVA does not change that. Lid-closed mode (below) is an experimental option that asks macOS to stay awake with the lid closed. It is not guaranteed, and it relies on a setting Apple does not document.
- **Shut-down Mac:** NOVA cannot start a Mac that is off.
- **Sleep and assertions:** an assertion asks macOS not to sleep. It does not override a user's Sleep command, critically low battery, or thermal protection.
- **Notification delivery:** NOVA's notifications depend on macOS permission and your Notification settings. NOVA cannot tell whether a banner was actually shown.

## Lid-closed mode (experimental)

Use it only with the Mac ventilated and, ideally, on power. A closed laptop in a bag can overheat.

1. Turn on **Keep awake with the lid closed** in the Overview. If you start a keep-awake session before setting this up, NOVA stops and asks: set up lid-closed protection, start without it, or cancel. Starting without it keeps the Mac awake with the lid open only. Closing the lid will let it sleep.
2. Check the status line in the Overview. It reads **Lid-closed protection is ON** only when macOS reports that sleep is disabled.
3. The first time, NOVA shows a setup screen that says what it will change. Press **Continue to macOS Prompt**. macOS then asks for your login password. Type it and press OK. NOVA never sees the password.
4. After setup, the switch needs no password.

**Time limit.** The default is 8 hours. You can choose 1, 2, 4, 8, or 12 hours, or **No limit**. When the limit is reached, sleep comes back on even if the lid is still closed. The time asleep counts toward the limit.

**Sleep comes back on automatically** when:

- the time limit is reached;
- the battery reaches the limit you set (default 20%, adjustable 5–50%), while on battery;
- the Mac gets hot;
- you turn the switch off;
- NOVA quits.

Each time, NOVA posts a notification that says why sleep came back on, if you have the Lid-closed notification turned on in Settings.

**If NOVA crashes**, a watchdog restores sleep within about two minutes. The watchdog cannot show the notification itself, so NOVA shows it the next time it opens.

**Remove permission.** Press **Remove Permission** in the same section. macOS asks for your password. This turns sleep back on, deletes NOVA's sudo rule, and removes the watchdog. Or do it by hand in Terminal:

```
sudo rm /etc/sudoers.d/nova-lid
sudo pmset -a disablesleep 0
```

**If you move NOVA** to another folder, run setup again. The watchdog points at the app's location, so it stops working when the app moves. Turn the switch off first, or remove the permission, and then set it up again from the new location.

**Undocumented setting.** Lid-closed mode uses `pmset -a disablesleep`, which Apple does not document. Apple can change or remove it in a macOS update, and then the feature stops working.
