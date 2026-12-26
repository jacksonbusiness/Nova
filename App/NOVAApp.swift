import AppKit
import SwiftUI

/// Application entry point. Creates the composition root once, starts lifecycle observation, and
/// declares the three interfaces: the dashboard window, the menu bar, and settings. All three share
/// the same `DashboardModel` and `SettingsModel`, and therefore the same `SessionController`.
@main
struct NOVAApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let environment: AppEnvironment

    init() {
        let environment = AppEnvironment.live()
        environment.startObserving()
        self.environment = environment
    }

    var body: some Scene {
        Window("NOVA", id: "main") {
            MainWindow(environment: environment)
        }
        .defaultSize(width: 880, height: 640)
        .windowResizability(.contentMinSize)

        // `.window` presents a custom SwiftUI popover from the status item, instead of a command menu.
        MenuBarExtra {
            MenuBarPopover(model: environment.dashboard, schedules: environment.scheduleManager, presets: environment.presets)
        } label: {
            MenuBarLabel(model: environment.dashboard)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: environment.settings)
        }
    }
}
