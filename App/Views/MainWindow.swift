import SwiftUI
import NOVACore
import NOVASystem

/// The main window: a sidebar with the NOVA sections. Each section reads shared models; none owns state.
struct MainWindow: View {
    let environment: AppEnvironment
    @State private var selection: Section? = .overview
    @Environment(\.openWindow) private var openWindow

    enum Section: String, CaseIterable, Identifiable {
        case overview, scheduling, presets, activity, aiGuardian
        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview: "Overview"
            case .scheduling: "Scheduling"
            case .presets: "Presets"
            case .activity: "Activity"
            case .aiGuardian: "AI Guardian"
            }
        }

        var symbol: String {
            switch self {
            case .overview: "cup.and.saucer"
            case .scheduling: "calendar"
            case .presets: "slider.horizontal.3"
            case .activity: "list.bullet.rectangle"
            case .aiGuardian: "shield.lefthalf.filled"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.symbol)
                    .tag(section)
                    .accessibilityIdentifier("section-\(section.rawValue)")
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            switch selection ?? .overview {
            case .overview:
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        DashboardView(model: environment.dashboard)
                        LidClosedView(model: environment.lidClosed)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 24)
                    }
                }
            case .scheduling:
                SchedulingView(manager: environment.scheduleManager)
            case .presets:
                PresetsView(presets: environment.presets, dashboard: environment.dashboard)
            case .activity:
                ActivityView(log: environment.powerLog, guardianLog: environment.guardian.log)
            case .aiGuardian:
                AIGuardianView(model: environment.guardian)
            }
        }
        .frame(minWidth: 760, minHeight: 560)
        // Lets the application delegate reopen this window after the user closes it (Dock click, reopen request).
        .onAppear { MainWindowOpener.shared.open = { openWindow(id: "main") } }
    }
}
