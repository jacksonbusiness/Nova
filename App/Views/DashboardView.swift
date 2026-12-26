import SwiftUI
import NOVACore

/// The main NOVA window. Presentation only: reads a `DashboardSnapshot` and sends commands to `DashboardModel`.
struct DashboardView: View {
    @Bindable var model: DashboardModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ActiveTicker(isActive: model.isSessionActive) { _ in
            let snapshot = model.snapshot()
            VStack(alignment: .leading, spacing: 22) {
                BrandHeader(snapshot: snapshot)

                HStack {
                    Spacer()
                    SessionDial(snapshot: snapshot, diameter: 200)
                    Spacer()
                }

                StatusText(snapshot: snapshot)

                if let message = model.lastError {
                    ErrorBanner(message: message) { model.dismissError() }
                }

                PrimaryActionView(model: model, snapshot: snapshot)

                SetupSection(model: model, isLocked: snapshot.isActive)

                PowerSummary(snapshot: snapshot)

                HStack {
                    Spacer()
                    SettingsLink {
                        Label("Settings…", systemImage: "gearshape")
                    }
                    .accessibilityIdentifier("dashboardSettings")
                }
            }
            .padding(24)
            .frame(minWidth: 420, maxWidth: .infinity, alignment: .topLeading)
            .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: snapshot.phase)
        }
    }
}

struct BrandHeader: View {
    let snapshot: DashboardSnapshot

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("NOVA")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Text("Keep this Mac awake, on purpose")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(snapshot.isActive ? "Keeping awake" : "Ready")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(snapshot.isActive ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.quaternary), in: Capsule())
                .foregroundStyle(snapshot.isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .accessibilityIdentifier("headerStatus")
        }
    }
}

/// The status sentence under the dial. Its identifier is what UI tests read for the phase.
struct StatusText: View {
    let snapshot: DashboardSnapshot

    var body: some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.title3.weight(.semibold))
                .accessibilityIdentifier("statusTitle")
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch snapshot.phase {
        case .ready: "Ready"
        case .active: "Keeping your Mac awake"
        case .ended: "Session ended"
        }
    }

    private var subtitle: String {
        switch snapshot.phase {
        case .ready:
            "NOVA is not keeping this Mac awake."
        case .active:
            snapshot.displayMode == .keepDisplayOn
                ? "The Mac and its display stay on."
                : "The Mac stays awake. The display turns off on your usual schedule."
        case .ended(let reason):
            Copy.endReason(reason, thresholdPercent: snapshot.protection.thresholdPercent)
        }
    }
}

struct ErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(message)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss message")
            .help("Dismiss message")
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("errorBanner")
    }
}

struct SetupSection: View {
    @Bindable var model: DashboardModel
    let isLocked: Bool

    private static let minuteOptions = stride(from: 0, to: 60, by: 5).map { $0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Keep awake")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("Display", selection: displayModeBinding) {
                    Text("Keep display on").tag(DisplayMode.keepDisplayOn)
                    Text("Allow display to sleep").tag(DisplayMode.allowDisplaySleep)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .accessibilityIdentifier("displayModePicker")
                Text(displayModeDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Duration")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Picker("Hours", selection: hoursBinding) {
                        ForEach(0...24, id: \.self) { hour in
                            Text("\(hour) \(hour == 1 ? "hour" : "hours")").tag(hour)
                        }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("hoursPicker")

                    Picker("Minutes", selection: minuteBinding) {
                        ForEach(Self.minuteOptions, id: \.self) { minute in
                            Text("\(minute) min").tag(minute)
                        }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("minutesPicker")
                }
                Text("Up to 24 hours. Time asleep counts toward the duration.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(isLocked)
        .opacity(isLocked ? 0.6 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityHint(isLocked ? "Available again when the session ends." : "")
    }

    private var displayModeDescription: String {
        model.setup.displayMode == .keepDisplayOn
            ? "Keeps the Mac and its screen on. Uses more battery."
            : "Keeps the Mac awake. The screen turns off on your usual schedule."
    }

    private var displayModeBinding: Binding<DisplayMode> {
        Binding(get: { model.setup.displayMode }, set: { model.setDisplayMode($0) })
    }

    private var hoursBinding: Binding<Int> {
        Binding(get: { model.setup.hours }, set: { model.setHours($0) })
    }

    private var minuteBinding: Binding<Int> {
        Binding(get: { model.setup.minuteComponent }, set: { model.setMinuteComponent($0) })
    }
}

struct PrimaryActionView: View {
    let model: DashboardModel
    let snapshot: DashboardSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if snapshot.isActive {
                Button {
                    model.stop()
                } label: {
                    Label("Stop Keeping Awake", systemImage: "stop.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
                .keyboardShortcut(".", modifiers: .command)
                .accessibilityIdentifier("primaryActionButton")
                .accessibilityHint("Ends the session now and lets the Mac sleep normally.")
            } else {
                Button {
                    model.start()
                } label: {
                    Label("Start Keeping Awake", systemImage: "play.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(snapshot.startBlockedReason != nil)
                .accessibilityIdentifier("primaryActionButton")
                .accessibilityHint(snapshot.startBlockedReason ?? "Starts a session with the options above.")

                if let reason = snapshot.startBlockedReason {
                    Text(reason)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("startBlockedReason")
                }
            }
        }
    }
}

struct PowerSummary: View {
    let snapshot: DashboardSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(Copy.power(snapshot.power))
            } icon: {
                Image(systemName: Copy.batterySymbol(for: snapshot.power))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Power")
            .accessibilityValue(Copy.power(snapshot.power))
            .accessibilityIdentifier("powerSummary")

            Label {
                Text("Battery protection: \(Copy.protection(snapshot.protection))")
            } icon: {
                Image(systemName: snapshot.protection.isEnabled ? "checkmark.shield" : "shield.slash")
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("protectionSummary")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}
