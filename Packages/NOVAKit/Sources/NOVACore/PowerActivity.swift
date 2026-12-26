import Foundation

/// What the schedule engine persists: every schedule, and whether the master switch is on.
public struct ScheduleSnapshot: Codable, Equatable, Sendable {
    public var schedules: [PowerSchedule]
    public var isMasterEnabled: Bool

    public init(schedules: [PowerSchedule] = [], isMasterEnabled: Bool = true) {
        self.schedules = schedules
        self.isMasterEnabled = isMasterEnabled
    }
}

/// One entry in the local power activity history. Contains no personal data beyond names the user chose.
public struct PowerActivityEntry: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case sessionStarted
        case sessionEnded
        case scheduleActivated
        case scheduleReleased
        case assertionFailed
        case batteryProtectionEnded
    }

    public let id: UUID
    public let date: Date
    public let kind: Kind
    public let message: String

    public init(id: UUID = UUID(), date: Date, kind: Kind, message: String) {
        self.id = id
        self.date = date
        self.kind = kind
        self.message = message
    }
}
