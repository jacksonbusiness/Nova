import SwiftUI
import NOVACore
import NOVASystem

/// The Presets section. Starting a preset is an ordinary manual session: same battery checks, same limits.
struct PresetsView: View {
    let presets: PresetModel
    let dashboard: DashboardModel
    @State private var editing = PowerPreset(name: "", summary: "", displayMode: .allowDisplaySleep, durationMinutes: 60)
    @State private var showEditor = false
    @State private var isNew = true
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Presets").font(.title2.weight(.semibold))
                    Text("Start a session with a saved setting. Presets follow the same battery and duration rules as any session.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    isNew = true
                    editing = PowerPreset(name: "", summary: "", displayMode: .allowDisplaySleep, durationMinutes: 60)
                    problem = nil
                    showEditor = true
                } label: {
                    Label("New Preset", systemImage: "plus")
                }
                .accessibilityIdentifier("newPresetButton")
            }

            if let message = dashboard.lastError {
                Text(message).font(.callout).foregroundStyle(.orange)
                    .accessibilityIdentifier("presetError")
            }

            List(presets.all) { preset in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(preset.name).font(.body.weight(.semibold))
                            if preset.isBuiltIn {
                                Text("Built-in").font(.caption2.weight(.medium))
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(.quaternary, in: Capsule())
                            }
                        }
                        Text(preset.summary).font(.caption).foregroundStyle(.secondary)
                        Text("\(preset.durationDescription) · \(preset.displayMode == .keepDisplayOn ? "Display on" : "Display may sleep")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !preset.isBuiltIn {
                        Button("Edit") {
                            isNew = false
                            editing = preset
                            problem = nil
                            showEditor = true
                        }
                        Button(role: .destructive) {
                            presets.delete(id: preset.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Delete \(preset.name)")
                    }
                    Button("Start") {
                        dashboard.applyPreset(preset)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("start-\(preset.name)")
                }
                .padding(.vertical, 4)
            }
            .listStyle(.inset)
        }
        .padding(24)
        .sheet(isPresented: $showEditor) {
            PresetEditor(preset: editing, isNew: isNew, problem: problem) { draft in
                do {
                    try presets.save(draft)
                    showEditor = false
                } catch PresetError.nameRequired {
                    problem = "Give the preset a name."
                } catch PresetError.durationOutOfRange {
                    problem = "Choose a duration between 1 minute and 24 hours, or Until stopped."
                } catch {
                    problem = "The preset could not be saved."
                }
            } onCancel: {
                showEditor = false
            }
        }
    }
}

private struct PresetEditor: View {
    @State var preset: PowerPreset
    let isNew: Bool
    let problem: String?
    let onSave: (PowerPreset) -> Void
    let onCancel: () -> Void
    @State private var untilStopped: Bool

    init(preset: PowerPreset, isNew: Bool, problem: String?, onSave: @escaping (PowerPreset) -> Void, onCancel: @escaping () -> Void) {
        _preset = State(initialValue: preset)
        _untilStopped = State(initialValue: preset.durationMinutes == nil)
        self.isNew = isNew
        self.problem = problem
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "New Preset" : "Edit Preset").font(.title3.weight(.semibold))
            Form {
                TextField("Name", text: $preset.name)
                    .accessibilityIdentifier("presetName")
                TextField("Summary (optional)", text: $preset.summary)
                Picker("Display", selection: $preset.displayMode) {
                    Text("Keep display on").tag(DisplayMode.keepDisplayOn)
                    Text("Allow display to sleep").tag(DisplayMode.allowDisplaySleep)
                }
                .pickerStyle(.radioGroup)
                Toggle("Until stopped (up to 24 hours)", isOn: $untilStopped)
                if !untilStopped {
                    Picker("Duration", selection: Binding(
                        get: { preset.durationMinutes ?? 60 },
                        set: { preset.durationMinutes = $0 })) {
                        ForEach(DashboardModel.durationPresetMinutes, id: \.self) { minutes in
                            Text(Copy.durationLabel(minutes: minutes)).tag(minutes)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            if let problem {
                Text(problem).font(.callout).foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
                Button("Save") {
                    var draft = preset
                    draft.durationMinutes = untilStopped ? nil : (preset.durationMinutes ?? 60)
                    onSave(draft)
                }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("savePreset")
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
