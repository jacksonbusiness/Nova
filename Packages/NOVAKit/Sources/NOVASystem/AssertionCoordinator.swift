import Foundation
import NOVACore

/// The only owner of NOVA's system power activities.
///
/// Every source that wants the Mac kept awake (a manual session, or each active schedule) registers here
/// with the display mode it needs. The coordinator holds at most one OS activity at a time, and that
/// activity is the union of all sources: if any source needs the display on, the activity keeps it on.
///
/// Changing the union begins the new activity before ending the old one. If beginning fails, the old
/// activity is kept, so the Mac is never left with less protection than a source has asked for.
///
/// Releasing one source never releases another source's requirement.
@MainActor
public final class AssertionCoordinator {
    public enum Source: Hashable, Sendable {
        case manualSession
        case schedule(UUID)
    }

    private var holders: [Source: DisplayMode] = [:]
    private var osToken: NSObjectProtocol?
    private var osMode: DisplayMode?
    /// Set when a release could not change the OS activity (the stronger one was kept). Retried on the next change.
    public private(set) var needsReconcile = false
    private let activity: any ActivityProviding

    public init(activity: any ActivityProviding) {
        self.activity = activity
    }

    /// The sources currently holding an assertion, and the mode each one requested.
    public var activeSources: [Source: DisplayMode] { holders }

    /// The mode of the single OS activity NOVA holds, or `nil` when it holds none.
    public var effectiveMode: DisplayMode? {
        guard !holders.isEmpty else { return nil }
        return holders.values.contains(.keepDisplayOn) ? .keepDisplayOn : .allowDisplaySleep
    }

    /// Whether the OS activity matches the sources. `false` only while a failed release is pending.
    public var isConsistent: Bool {
        !needsReconcile && (osToken != nil) == (effectiveMode != nil) && osMode == effectiveMode
    }

    /// Registers `source` with `mode`. Calling it again with the same source updates its mode.
    /// - Throws: `ActivityError` if the OS activity needed for the new union could not be begun. The source is then not registered.
    public func acquire(_ source: Source, mode: DisplayMode) throws {
        let previous = holders[source]
        holders[source] = mode
        do {
            try reconcile()
            needsReconcile = false
        } catch {
            holders[source] = previous
            if previous == nil { holders.removeValue(forKey: source) }
            throw error
        }
    }

    /// Removes `source`. Other sources are unaffected. Never throws: if the OS activity cannot be lowered, the
    /// stronger activity is kept and the release is retried on the next change.
    public func release(_ source: Source) {
        guard holders.removeValue(forKey: source) != nil else { return }
        do {
            try reconcile()
            needsReconcile = false
        } catch {
            needsReconcile = true
        }
    }

    private func reconcile() throws {
        let desired = effectiveMode
        guard desired != osMode else { return }
        if let desired {
            // Begin before ending, so a failed begin leaves the current, stronger activity in place.
            let token = try activity.beginActivity(preventDisplaySleep: desired.preventsDisplaySleep,
                                                   reason: "NOVA power assertion")
            if let old = osToken { activity.endActivity(old) }
            osToken = token
            osMode = desired
        } else {
            if let old = osToken { activity.endActivity(old) }
            osToken = nil
            osMode = nil
        }
    }
}

/// Adapts the coordinator to `ActivityProviding`, so the manual session controller registers its activity as the
/// `.manualSession` source. The session controller itself is unchanged.
@MainActor
public final class ManualSessionActivity: ActivityProviding {
    private let coordinator: AssertionCoordinator

    public init(coordinator: AssertionCoordinator) {
        self.coordinator = coordinator
    }

    public func beginActivity(preventDisplaySleep: Bool, reason: String) throws -> NSObjectProtocol {
        try coordinator.acquire(.manualSession, mode: preventDisplaySleep ? .keepDisplayOn : .allowDisplaySleep)
        return AssertionToken()
    }

    /// There is at most one manual session, so ending it releases the manual source.
    public func endActivity(_ token: NSObjectProtocol) {
        coordinator.release(.manualSession)
    }
}

private final class AssertionToken: NSObject {}
