import XCTest
@testable import NOVACore

/// Time arithmetic for a session. All readings are deterministic.
final class KeepAwakeSessionTests: XCTestCase {
    private let timeline = TestTimeline()

    private func session(seconds: Double) throws -> KeepAwakeSession {
        KeepAwakeSession(start: timeline.at(0), displayMode: .keepDisplayOn,
                         duration: try .limited(seconds: seconds))
    }

    func testScheduledEndIsStartPlusDuration() throws {
        let s = try session(seconds: 3600)
        XCTAssertEqual(s.scheduledEnd, timeline.at(3600).monotonic)
        XCTAssertEqual(s.scheduledWallEnd, timeline.at(3600).wall)
    }

    func testIndefiniteSessionHasNoDeadline() {
        let s = KeepAwakeSession(start: timeline.at(0), displayMode: .allowDisplaySleep, duration: .indefinite)
        XCTAssertNil(s.scheduledEnd)
        XCTAssertNil(s.scheduledWallEnd)
        XCTAssertNil(s.remaining(at: timeline.at(1_000_000).monotonic))
        XCTAssertFalse(s.hasReachedScheduledEnd(at: timeline.at(1_000_000).monotonic))
    }

    func testElapsedMeasuresFromStart() throws {
        let s = try session(seconds: 600)
        XCTAssertEqual(s.elapsed(at: timeline.at(0).monotonic), .zero)
        XCTAssertEqual(s.elapsed(at: timeline.at(90).monotonic), .seconds(90))
    }

    func testRemainingCountsDownAndClampsAtZero() throws {
        let s = try session(seconds: 600)
        XCTAssertEqual(s.remaining(at: timeline.at(0).monotonic), .seconds(600))
        XCTAssertEqual(s.remaining(at: timeline.at(150).monotonic), .seconds(450))
        XCTAssertEqual(s.remaining(at: timeline.at(600).monotonic), .zero)
        XCTAssertEqual(s.remaining(at: timeline.at(9_999).monotonic), .zero)
    }

    func testDeadlineBoundary() throws {
        let s = try session(seconds: 600)
        XCTAssertFalse(s.hasReachedScheduledEnd(at: timeline.at(599.999).monotonic))
        XCTAssertTrue(s.hasReachedScheduledEnd(at: timeline.at(600).monotonic))
        XCTAssertTrue(s.hasReachedScheduledEnd(at: timeline.at(601).monotonic))
    }

    func testFractionalDurationIsExact() throws {
        let s = try session(seconds: 0.5)
        XCTAssertEqual(s.scheduledEnd, timeline.at(0.5).monotonic)
        XCTAssertFalse(s.hasReachedScheduledEnd(at: timeline.at(0.25).monotonic))
        XCTAssertTrue(s.hasReachedScheduledEnd(at: timeline.at(0.5).monotonic))
    }

    func testWallClockDoesNotChangeTheDeadline() throws {
        // A wall reading far in the future must not affect the monotonic deadline.
        let s = try session(seconds: 600)
        let shiftedWall = TimeReading(monotonic: timeline.at(300).monotonic,
                                      wall: timeline.at(0).wall.addingTimeInterval(-86_400))
        XCTAssertFalse(s.hasReachedScheduledEnd(at: shiftedWall.monotonic))
        XCTAssertEqual(s.remaining(at: shiftedWall.monotonic), .seconds(300))
    }
}
