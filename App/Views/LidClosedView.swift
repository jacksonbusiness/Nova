import SwiftUI
import NOVACore

/// Lid-closed keep-awake. Shows what macOS reports, what NOVA is doing, and the one-time setup before the switch works.
struct LidClosedView: View {
    @Bindable var model: LidClosedModel
    @State private var confirmRemove = false

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Lid-closed mode").font(.headline)
                    Text("Keeps this Mac running when you close the lid, for example while it runs a download. Experimental.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(model.protection.message)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(model.protection.isProtecting ? AnyShapeStyle(.green) : AnyShapeStyle(.orange))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("lidProtectionStatus")

                Toggle("Keep awake with the lid closed", isOn: Binding(
                    get: { model.isActive },
                    set: { on in
                        if on { model.requestOn() } else { model.turnOff() }
                    }))
                    .toggleStyle(.switch)
                    .disabled(model.isBusy)
                    .accessibilityIdentifier("lidClosedToggle")

                statusLine

                VStack(alignment: .leading, spacing: 4) {
                    Slider(value: Binding(
                        get: { Double(model.batteryThreshold) },
                        set: { model.batteryThreshold = Int($0.rounded()) }),
                        in: Double(LidClosed.batteryThresholdRange.lowerBound)...Double(LidClosed.batteryThresholdRange.upperBound),
                        step: 1) {
                        Text("Battery limit")
                    }
                    .accessibilityIdentifier("lidBatteryLimit")
                    Text("Sleep comes back on at \(model.batteryThreshold)% on battery. It also comes back on when the Mac gets hot.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Picker("Time limit", selection: Binding(
                        get: { model.timeLimitMinutes },
                        set: { model.timeLimitMinutes = $0 })) {
                        ForEach(LidClosed.timeLimitChoicesMinutes, id: \.self) { minutes in
                            Text(minutes == 0 ? "No limit" : LidClosed.durationPhrase(minutes)).tag(minutes)
                        }
                    }
                    .accessibilityIdentifier("lidTimeLimit")
                    Text(model.timeLimitMinutes == 0
                         ? "No time limit. Only the battery limit, heat, the switch, or quitting turn sleep back on."
                         : "Sleep comes back on after \(LidClosed.durationPhrase(model.timeLimitMinutes)), even if the lid is still closed.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                if let message = model.message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("lidClosedMessage")
                }

                HStack {
                    if model.permissionInstalled {
                        Button("Remove Permission…", role: .destructive) { confirmRemove = true }
                            .disabled(model.isBusy)
                            .accessibilityIdentifier("lidRemovePermission")
                    }
                    if model.isBusy {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .padding(4)
        }
        .task {
            // Keeps the status honest while the window is open: macOS's own reading is polled, not assumed.
            while !Task.isCancelled {
                model.refresh()
                try? await Task.sleep(for: .seconds(10))
            }
        }
        .confirmationDialog("Remove lid-closed permission?", isPresented: $confirmRemove) {
            Button("Remove Permission", role: .destructive) {
                Task { await model.removePermission() }
            }
        } message: {
            Text("Sleep is turned back on, and NOVA's sudo rule and watchdog are deleted. macOS will ask for your administrator password.")
        }
    }

    /// Two readings, kept apart: what macOS reports, and what NOVA is doing.
    private var statusLine: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch model.systemSleepDisabled {
            case .some(true):
                Text("macOS reports sleep is OFF (disabled).").font(.callout.weight(.medium))
                    .accessibilityIdentifier("lidSystemStatus")
            case .some(false):
                Text("macOS reports sleep is ON (normal).").font(.callout)
                    .accessibilityIdentifier("lidSystemStatus")
            case .none:
                Text("macOS did not report the sleep setting.").font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("lidSystemStatus")
            }
            Text(model.permissionInstalled ? "Permission is set up. The switch needs no password." : "One-time setup needed. macOS will ask for your password.")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("lidPermissionStatus")
        }
    }
}

/// The screen shown before the macOS prompt. It says what will change, who receives the password, and how to undo it.
struct LidSetupSheet: View {
    @Bindable var model: LidClosedModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Set up lid-closed mode").font(.title3.weight(.semibold))

            VStack(alignment: .leading, spacing: 8) {
                Text("What changes")
                    .font(.headline)
                Text("NOVA installs one file, /etc/sudoers.d/nova-lid. It lets NOVA run exactly two commands without asking for a password:")
                Text("sudo /usr/bin/pmset -a disablesleep 1   and   sudo /usr/bin/pmset -a disablesleep 0")
                    .font(.system(.callout, design: .monospaced))
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                Text("Turning lid-closed mode on sets the first one; off sets the second. NOVA never runs any other command as administrator.")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Your password")
                    .font(.headline)
                Text("macOS shows its own password prompt next. NOVA receives only whether you approved it. It never sees your password.")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Things to know")
                    .font(.headline)
                Text("pmset disablesleep is a setting macOS does not document. Apple can change or remove it in a future update.")
                Text("Keep the Mac ventilated. Closed in a bag it can overheat, so NOVA also turns sleep back on when the Mac gets hot.")
                Text("If NOVA quits or crashes, sleep is turned back on. A watchdog checks once a minute, so it can take up to about two minutes.")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("How to undo it")
                    .font(.headline)
                Text("Use Remove Permission in this section. Or in Terminal: sudo rm /etc/sudoers.d/nova-lid and sudo pmset -a disablesleep 0.")
                    .textSelection(.enabled)
            }

            HStack {
                Spacer()
                Button("Cancel") { model.isSetupPresented = false }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("lidSetupCancel")
                Button("Continue to macOS Prompt") {
                    Task { await model.performSetup() }
                }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("lidSetupContinue")
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}
