import Foundation
import NOVACore

/// Failure to establish a system activity.
public enum ActivityError: Error, Equatable, Sendable {
    case unavailable
}

/// Starts and ends system activities that ask macOS not to idle-sleep.
///
/// `beginActivity` throws because a provider may fail to establish the assertion. The production
/// `ProcessInfo` provider never throws, but a future IOKit-based provider can. The session controller
/// relies on this contract to roll back cleanly.
@MainActor
public protocol ActivityProviding {
    func beginActivity(preventDisplaySleep: Bool, reason: String) throws -> NSObjectProtocol
    func endActivity(_ token: NSObjectProtocol)
}

/// The production provider, backed by `ProcessInfo` activities.
///
/// Verified on macOS 27.0.1 (see docs/TECHNICAL_VALIDATION.md): each activity creates
/// `PreventUserIdleSystemSleep` and, when requested, `PreventUserIdleDisplaySleep` assertions owned
/// by this process. They are released by `endActivity`, or by process exit.
@MainActor
public struct ProcessInfoActivityProvider: ActivityProviding {
    public init() {}

    public func beginActivity(preventDisplaySleep: Bool, reason: String) throws -> NSObjectProtocol {
        var options: ProcessInfo.ActivityOptions = [.idleSystemSleepDisabled]
        if preventDisplaySleep {
            options.insert(.idleDisplaySleepDisabled)
        }
        return ProcessInfo.processInfo.beginActivity(options: options, reason: reason)
    }

    public func endActivity(_ token: NSObjectProtocol) {
        ProcessInfo.processInfo.endActivity(token)
    }
}
