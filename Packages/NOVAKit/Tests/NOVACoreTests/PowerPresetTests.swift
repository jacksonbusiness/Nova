import XCTest
@testable import NOVACore

final class PowerPresetTests: XCTestCase {
    func testBuiltInPresetsHaveUniqueStableIdentifiers() {
        let ids = PowerPreset.builtIns.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(PowerPreset.builtIns.map(\.name), ["Work", "Downloading", "Presenting", "Development"])
    }

    func testBuiltInDurationsAreWithinTheProductMaximum() {
        for preset in PowerPreset.builtIns {
            XCTAssertNotNil(preset.durationMinutes)
            XCTAssertLessThanOrEqual(preset.durationMinutes ?? 0, 24 * 60, preset.name)
        }
    }

    func testPresentingKeepsTheDisplayOn() {
        XCTAssertEqual(PowerPreset.builtIns.first { $0.name == "Presenting" }?.displayMode, .keepDisplayOn)
    }

    func testPresetsRoundTripThroughCodable() throws {
        let custom = PowerPreset(name: "Custom", summary: "Mine", displayMode: .keepDisplayOn, durationMinutes: nil)
        let data = try JSONEncoder().encode([custom] + PowerPreset.builtIns)
        XCTAssertEqual(try JSONDecoder().decode([PowerPreset].self, from: data), [custom] + PowerPreset.builtIns)
    }

    func testSchedulesRoundTripThroughCodable() throws {
        let schedule = PowerSchedule(name: "Late", details: "Weekend nights",
                                     rule: try ScheduleRule(days: [.saturday, .sunday],
                                                            start: TimeOfDay(hour: 22, minute: 0)!,
                                                            end: TimeOfDay(hour: 1, minute: 0)!),
                                     displayMode: .keepDisplayOn)
        let data = try JSONEncoder().encode([schedule])
        XCTAssertEqual(try JSONDecoder().decode([PowerSchedule].self, from: data), [schedule])
    }
}
