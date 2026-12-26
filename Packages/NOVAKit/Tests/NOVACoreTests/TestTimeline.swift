import Foundation
@testable import NOVACore

/// Builds deterministic readings from one base point. Offsets are exact seconds, and no clock is read
/// after construction, so tests never depend on real time.
struct TestTimeline {
    let monotonicBase: ContinuousClock.Instant
    let wallBase: Date

    init(monotonicBase: ContinuousClock.Instant = ContinuousClock().now,
         wallBase: Date = Date(timeIntervalSinceReferenceDate: 50_000)) {
        self.monotonicBase = monotonicBase
        self.wallBase = wallBase
    }

    func at(_ seconds: Double) -> TimeReading {
        TimeReading(monotonic: monotonicBase.advanced(by: .seconds(seconds)),
                    wall: wallBase.addingTimeInterval(seconds))
    }
}
