import SwiftUI
import NOVACore
import NOVASystem

/// The Activity section: a local, bounded history. Power and AI Guardian entries are kept apart and can be viewed together.
struct ActivityView: View {
    let log: ActivityLog<PowerActivityEntry>
    let guardianLog: ActivityLog<GuardianActivityEntry>
    @State private var filter: Filter = .all
    @State private var confirmClear = false

    enum Filter: String, CaseIterable, Identifiable {
        case all, power, guardian
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "All"
            case .power: "Power"
            case .guardian: "AI Guardian"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Activity").font(.title2.weight(.semibold))
                Spacer()
                Picker("Show", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
                .labelsHidden()
                Button("Clear History", role: .destructive) { confirmClear = true }
                    .accessibilityIdentifier("clearHistory")
            }
            Text("Stored only on this Mac. Entries contain no request content, prompts, or secrets.")
                .font(.caption).foregroundStyle(.secondary)

            if filter != .guardian {
                List(log.entries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.message).font(.callout)
                        Text(entry.date.formatted(date: .abbreviated, time: .standard))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                .listStyle(.inset)
            }

            if filter == .guardian || filter == .all {
                if filter == .all {
                    Text("AI Guardian").font(.headline)
                }
                if guardianLog.entries.isEmpty {
                    Text("No AI Guardian decisions. AI Guardian is off by default, and no agent integration is connected.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    List(guardianLog.entries) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(entry.agentName) · \(entry.category?.label ?? "unclassified")").font(.callout.weight(.medium))
                            Text(entry.explanation).font(.caption)
                            Text("\(entry.date.formatted(date: .abbreviated, time: .standard)) · \(entry.mode.rawValue)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .confirmationDialog("Clear all history?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear History", role: .destructive) {
                log.clear()
                guardianLog.clear()
            }
        } message: {
            Text("This removes the power and AI Guardian history stored on this Mac.")
        }
    }
}
