import ServiceManagement

/// Launch-at-login registration. The system is the source of truth; NOVA does not store its own copy.
@MainActor
protocol LoginItemControlling: AnyObject {
    var isEnabled: Bool { get }
    var needsApproval: Bool { get }
    func setEnabled(_ enabled: Bool) throws
}

/// Production implementation using `SMAppService.mainApp` (public, macOS 13 and later).
@MainActor
final class MainAppLoginItem: LoginItemControlling {
    var isEnabled: Bool {
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval: true
        case .notRegistered, .notFound: false
        @unknown default: false
        }
    }

    var needsApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
