import AppKit
import SwiftUI

/// Holds the SwiftUI `openWindow` action for the main window, so AppKit callbacks can reopen it.
/// The action is captured by the main window's own view, not by the menu bar.
@MainActor
final class MainWindowOpener {
    static let shared = MainWindowOpener()
    var open: (() -> Void)?
    private init() {}
}

/// Handles the Dock icon and reopen requests. When the user clicks the Dock icon or opens NOVA again
/// while the main window is closed, the window comes back. The menu bar item keeps working either way,
/// because closing a window does not end the app.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MainActor.assumeIsolated { MainWindowOpener.shared.open?() }
        }
        return true
    }

    // Closing the main window must not quit the app: the menu bar item and any active session stay.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
