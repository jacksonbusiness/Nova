import AppKit
import SwiftUI
import NOVACore
import NOVASystem

/// The menu bar item: the cup, and the remaining time while a session runs.
struct MenuBarLabel: View {
    let model: DashboardModel

    var body: some View {
        ActiveTicker(isActive: model.isSessionActive) { _ in
            let snapshot = model.snapshot()
            if snapshot.isActive, let remaining = snapshot.remaining {
                Label(DurationFormat.clock(remaining), systemImage: "cup.and.saucer.fill")
                    .accessibilityLabel("NOVA, keeping awake")
                    .accessibilityValue(DurationFormat.spoken(remaining) + " remaining")
            } else {
                Image(systemName: "cup.and.saucer")
                    .accessibilityLabel("NOVA, not active")
            }
        }
    }
}

/// The custom popover shown from the menu bar item (`MenuBarExtra` with `.window` style).
///
/// It presents the same `DashboardModel` as the main window, so both show the same state and send
/// commands to the same `SessionController`. It holds no session state of its own.
struct MenuBarPopover: View {
    let model: DashboardModel
    let schedules: ScheduleManager
    let presets: PresetModel
    let lid: LidClosedModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ActiveTicker(isActive: model.isSessionActive) { _ in
            let snapshot = model.snapshot()
            VStack(alignment: .leading, spacing: 16) {
                header(snapshot)

                lidStatus

                SessionDial(snapshot: snapshot, diameter: 150)
                    .frame(maxWidth: .infinity)

                PopoverPrimaryButton(model: model, snapshot: snapshot)

                PopoverPresets(model: model, presets: presets, snapshot: snapshot)

                if let message = model.lastError {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("popoverError")
                }

                PopoverSetup(model: model, isLocked: snapshot.isActive)

                scheduleLine

                Divider()

                PopoverPower(snapshot: snapshot)

                Divider()

                footer
            }
            .padding(18)
            .frame(width: 300)
        }
    }

    private func header(_ snapshot: DashboardSnapshot) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("NOVA")
                .font(.headline.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Text(snapshot.isActive ? "Keeping awake" : "Ready")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(snapshot.isActive ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.quaternary), in: Capsule())
                .foregroundStyle(snapshot.isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .accessibilityIdentifier("popoverStatus")
        }
    }

    /// Whether closing the lid keeps the Mac awake, in one plain line. Points to the window when a start is waiting.
    @ViewBuilder
    private var lidStatus: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(lid.protection.message)
                .font(.caption.weight(.semibold))
                .foregroundStyle(lid.protection.isProtecting ? AnyShapeStyle(.green) : AnyShapeStyle(.orange))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("popoverLidStatus")
            if model.lidDecisionPending {
                Text("Start is waiting. Open NOVA to set up lid-closed protection or start without it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The active schedule, or the next change. Shown only when schedules exist.
    @ViewBuilder
    private var scheduleLine: some View {
        if !schedules.schedules.isEmpty {
            let text: String = {
                if !schedules.isMasterEnabled { return "Schedules are off." }
                if let next = schedules.nextTransition {
                    let when = next.date.formatted(date: .abbreviated, time: .shortened)
                    return next.isActivating ? "Next schedule starts \(when)." : "Next schedule ends \(when)."
                }
                return "No enabled schedules."
            }()
            Text(schedules.activeScheduleIDs.isEmpty ? text : "Schedule active. \(text)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("popoverSchedule")
        }
    }

    private var footer: some View {
        HStack {
            Button("Open NOVA") {
                openWindow(id: "main")
                NSApplication.shared.activate()
            }
            .accessibilityIdentifier("popoverOpenNOVA")
            Spacer()
            SettingsLink {
                Text("Settings…")
            }
            .accessibilityIdentifier("popoverSettings")
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
            .accessibilityIdentifier("popoverQuit")
        }
        .buttonStyle(.link)
        .font(.callout)
    }
}

/// Quick access to the presets. Uses the same `DashboardModel.applyPreset` as the main window, so the same
/// session controller, duration checks, and assertion coordinator apply.
struct PopoverPresets: View {
    let model: DashboardModel
    let presets: PresetModel
    let snapshot: DashboardSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if snapshot.isActive, let name = model.activePresetName {
                let remaining = snapshot.remaining.map { DurationFormat.clock($0) } ?? "until stopped"
                Text("Preset: \(name) · \(remaining) left")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("popoverActivePreset")
            }
            Menu {
                ForEach(presets.all) { preset in
                    Button("\(preset.name) · \(preset.durationDescription)") {
                        model.applyPreset(preset)
                    }
                    .accessibilityIdentifier("popoverPreset.\(preset.name)")
                }
            } label: {
                Label("Start a preset", systemImage: "slider.horizontal.3")
            }
            .menuStyle(.borderlessButton)
            .disabled(snapshot.isActive)
            .accessibilityIdentifier("popoverPresets")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PopoverPrimaryButton: View {
    let model: DashboardModel
    let snapshot: DashboardSnapshot

    var body: some View {
        VStack(spacing: 6) {
            if snapshot.isActive {
                Button {
                    model.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
                .keyboardShortcut(".", modifiers: .command)
                .accessibilityIdentifier("popoverPrimaryAction")
                .accessibilityHint("Ends the session now.")
            } else {
                Button {
                    model.start()
                } label: {
                    Label("Start", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(snapshot.startBlockedReason != nil)
                .accessibilityIdentifier("popoverPrimaryAction")
                .accessibilityHint(snapshot.startBlockedReason ?? "Starts a session with the options below.")

                if let reason = snapshot.startBlockedReason {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("popoverBlockedReason")
                }
            }
        }
    }
}

struct PopoverSetup: View {
    let model: DashboardModel
    let isLocked: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Display", selection: Binding(
                get: { model.setup.displayMode },
                set: { model.setDisplayMode($0) }
            )) {
                Text("Display on").tag(DisplayMode.keepDisplayOn)
                Text("Display may sleep").tag(DisplayMode.allowDisplaySleep)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("popoverDisplayMode")

            Picker("Duration", selection: Binding(
                get: { model.setup.minutes },
                set: { model.setDurationMinutes($0) }
            )) {
                ForEach(model.durationChoices, id: \.self) { minutes in
                    Text(Copy.durationLabel(minutes: minutes)).tag(minutes)
                }
            }
            .accessibilityIdentifier("popoverDuration")
        }
        .disabled(isLocked)
        .opacity(isLocked ? 0.6 : 1)
    }
}

struct PopoverPower: View {
    let snapshot: DashboardSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(Copy.power(snapshot.power), systemImage: Copy.batterySymbol(for: snapshot.power))
                .accessibilityIdentifier("popoverPower")
            Label("Battery protection: \(Copy.protection(snapshot.protection))",
                  systemImage: snapshot.protection.isEnabled ? "checkmark.shield" : "shield.slash")
                .accessibilityIdentifier("popoverProtection")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}
