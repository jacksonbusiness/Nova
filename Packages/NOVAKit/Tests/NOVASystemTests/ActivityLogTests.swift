import XCTest
import NOVACore
@testable import NOVASystem

@MainActor
final class ActivityLogTests: XCTestCase {
    private func entry(_ n: Int) -> PowerActivityEntry {
        PowerActivityEntry(date: Date(timeIntervalSinceReferenceDate: TimeInterval(n)), kind: .sessionStarted, message: "Entry \(n)")
    }

    func testNewestEntryIsFirst() {
        let log = ActivityLog<PowerActivityEntry>(initial: [], capacity: 10, persist: { _ in })
        log.append(entry(1))
        log.append(entry(2))
        XCTAssertEqual(log.entries.map(\.message), ["Entry 2", "Entry 1"])
    }

    func testCapacityDropsTheOldestEntries() {
        let log = ActivityLog<PowerActivityEntry>(initial: [], capacity: 3, persist: { _ in })
        for n in 1...5 { log.append(entry(n)) }
        XCTAssertEqual(log.entries.map(\.message), ["Entry 5", "Entry 4", "Entry 3"])
    }

    func testEveryChangeIsPersisted() {
        var saved: [[PowerActivityEntry]] = []
        let log = ActivityLog<PowerActivityEntry>(initial: [], capacity: 10, persist: { saved.append($0) })
        log.append(entry(1))
        log.clear()
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.last, [])
    }

    func testClearRemovesEverything() {
        let log = ActivityLog<PowerActivityEntry>(initial: [entry(1), entry(2)], capacity: 10, persist: { _ in })
        log.clear()
        XCTAssertTrue(log.entries.isEmpty)
    }

    func testInitialEntriesAreTruncatedToCapacity() {
        let log = ActivityLog<PowerActivityEntry>(initial: (1...8).map(entry), capacity: 5, persist: { _ in })
        XCTAssertEqual(log.entries.count, 5)
    }
}
