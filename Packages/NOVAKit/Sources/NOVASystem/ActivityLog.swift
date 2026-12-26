import Foundation
import Observation

/// A bounded, newest-first log that can be persisted. Used for both power activity and AI Guardian activity.
///
/// Persistence is injected, so tests keep the log in memory. The log holds at most `capacity` entries, and it can be
/// cleared completely by the user.
@MainActor
@Observable
public final class ActivityLog<Entry: Codable & Identifiable & Sendable> {
    public private(set) var entries: [Entry]
    public let capacity: Int
    private let persist: @MainActor ([Entry]) -> Void

    public init(initial: [Entry], capacity: Int, persist: @escaping @MainActor ([Entry]) -> Void) {
        self.capacity = capacity
        self.entries = Array(initial.prefix(capacity))
        self.persist = persist
    }

    public func append(_ entry: Entry) {
        entries.insert(entry, at: 0)
        if entries.count > capacity {
            entries.removeLast(entries.count - capacity)
        }
        persist(entries)
    }

    public func clear() {
        entries = []
        persist(entries)
    }
}
