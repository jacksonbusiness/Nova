import SwiftUI
import NOVACore
import NOVASystem

/// The AI Guardian section. Disabled by default. It states plainly what is and is not implemented.
struct AIGuardianView: View {
    let model: AIGuardianModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("AI Guardian").font(.title2.weight(.semibold))
                    Text("An optional module that decides, within limits you set, how AI coding agents may use their permission prompts. It is separate from power management, and NOVA works fully without it.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Toggle("Enable AI Guardian", isOn: Binding(get: { model.isEnabled }, set: { model.setEnabled($0) }))
                    .toggleStyle(.switch)
                    .accessibilityIdentifier("guardianToggle")
                Text(model.monitoringState)
                    .font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("guardianMonitoring")

                GroupBox("Permission mode") {
                    Picker("Mode", selection: Binding(get: { model.mode }, set: { model.setMode($0) })) {
                        Text("Full Permission. Approve eligible requests inside your scope. Hard-restricted categories always need a person.").tag(GuardianPolicyMode.fullPermission)
                        Text("Balanced. Approve only explicitly allowed low-risk requests. A person decides the rest.").tag(GuardianPolicyMode.balanced)
                        Text("Nothing. NOVA never decides. The agent's own permission workflow is left alone.").tag(GuardianPolicyMode.nothing)
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                    .accessibilityIdentifier("guardianMode")
                    .disabled(!model.isEnabled)
                    Text("Current scope: read-only requests only, in either mode. Unclear requests always go to a person when a person can be asked.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                GroupBox("Integrations") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(AIGuardianModel.plannedIntegrations, id: \.name) { integration in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(integration.name).font(.callout.weight(.medium))
                                Text(integration.status).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text("No agent is connected, so AI Guardian approves nothing and denies nothing. A request with no integration is reported as unavailable, never as approved.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                GroupBox("Privacy") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Off by default. Turning it on is always your choice.")
                        Text("Decisions are recorded locally, with the agent, category, mode, and outcome. Request content, prompts, file contents, and secrets are never stored.")
                        Text("AI Guardian makes no network requests and needs no account.")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
