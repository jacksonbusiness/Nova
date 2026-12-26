import SwiftUI
import NOVACore
import NOVASystem

/// Settings window. Changes apply immediately, and each is persisted by `SettingsModel`.
struct SettingsView: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle("Stop the session when the battery is low", isOn: $model.batteryProtectionEnabled)
                    .accessibilityIdentifier("batteryProtectionToggle")

                VStack(alignment: .leading, spacing: 6) {
                    Slider(value: thresholdBinding,
                           in: Double(SettingsModel.thresholdRange.lowerBound)...Double(SettingsModel.thresholdRange.upperBound),
                           step: 1) {
                        Text("Battery threshold")
                    } minimumValueLabel: {
                        Text("5%").font(.caption).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("50%").font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityValue("\(model.batteryThresholdPercent) percent")
                    .accessibilityIdentifier("thresholdSlider")

                    Text("Threshold: \(model.batteryThresholdPercent)%")
                        .monospacedDigit()
                        .font(.callout)
                }
                .disabled(!model.batteryProtectionEnabled)

                Text("Applies only on battery power. A session stops when the charge is at or below this level. Connecting power never stops a session.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Battery Protection")
            }

            Section {
                if let message = model.notificationAuthorization.settingsMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("notificationStatus")
                }
                ForEach(NotificationCategory.allCases, id: \.self) { category in
                    Toggle(category.settingsTitle, isOn: notificationBinding(category))
                        .accessibilityIdentifier("notification.\(category.rawValue)")
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text("NOVA sends a notification only for the events you turn on, and never more than once for the same event in a short period. Banners, sounds, and Notification Center appearance are controlled in macOS.")
                    .font(.caption)
            }

            Section {
                Toggle("Warn when the battery is low", isOn: notificationBinding(.lowBattery))
                    .accessibilityIdentifier("batteryWarningToggle")

                VStack(alignment: .leading, spacing: 6) {
                    Slider(value: warningThresholdBinding,
                           in: Double(BatteryWarningSettings.allowedThresholds.lowerBound)...Double(BatteryWarningSettings.allowedThresholds.upperBound),
                           step: 1) {
                        Text("Warning threshold")
                    } minimumValueLabel: {
                        Text("5%").font(.caption).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("50%").font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityValue("\(model.batteryWarningThresholdPercent) percent")
                    .accessibilityIdentifier("batteryWarningSlider")

                    Text("Warning at \(model.batteryWarningThresholdPercent)%")
                        .monospacedDigit()
                        .font(.callout)
                }

                Toggle("Repeat the warning while the battery stays low", isOn: $model.batteryWarningRepeats)
                    .accessibilityIdentifier("batteryWarningRepeatToggle")

                Text("A warning only tells you about the battery. It never ends a session. Warnings stop when the Mac is connected to power. Stopping a session at a low battery is a separate setting, Battery Protection above.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Low-Battery Warnings")
            }

            Section {
                Toggle("Open NOVA at login", isOn: launchBinding)
                    .accessibilityIdentifier("launchAtLoginToggle")
                if let message = model.launchAtLoginMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("Startup")
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onAppear { model.refreshNotificationAuthorization() }
    }

    private var thresholdBinding: Binding<Double> {
        Binding(
            get: { Double(model.batteryThresholdPercent) },
            set: { model.batteryThresholdPercent = Int($0.rounded()) }
        )
    }

    private var warningThresholdBinding: Binding<Double> {
        Binding(
            get: { Double(model.batteryWarningThresholdPercent) },
            set: { model.batteryWarningThresholdPercent = Int($0.rounded()) }
        )
    }

    private func notificationBinding(_ category: NotificationCategory) -> Binding<Bool> {
        Binding(
            get: { model.notificationPreferences.isEnabled(category) },
            set: { model.setNotification(category, $0) }
        )
    }

    private var launchBinding: Binding<Bool> {
        Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) })
    }
}
