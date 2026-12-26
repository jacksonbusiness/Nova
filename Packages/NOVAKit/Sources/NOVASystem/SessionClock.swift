import Foundation
import NOVACore

/// Source of time readings. Injected so tests control time.
public protocol SessionClock {
    var reading: TimeReading { get }
}

/// Production clock: `ContinuousClock` (monotonic, advances during sleep) plus `Date` for history.
public struct SystemSessionClock: SessionClock {
    public init() {}

    public var reading: TimeReading {
        TimeReading(monotonic: ContinuousClock().now, wall: Date())
    }
}
