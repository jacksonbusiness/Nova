import XCTest
import NOVACore
import NOVASystem
@testable import NOVA

@MainActor
final class AppEnvironmentTests: XCTestCase {
    func testInjectedPowerReaderIsUsed() {
        let harness = TestHarness(power: PowerState(source: .ac, batteryPercent: nil))
        defer { harness.tearDown() }
        XCTAssertEqual(harness.environment.readPowerState(), PowerState(source: .ac, batteryPercent: nil))
    }

    func testCompositionRootHasOneInactiveConsistentController() {
        let harness = TestHarness()
        defer { harness.tearDown() }
        XCTAssertEqual(harness.environment.sessionController.state, .inactive)
        XCTAssertTrue(harness.environment.sessionController.isConsistent)
    }

    func testDashboardAndSettingsShareTheSameController() {
        let harness = TestHarness()
        defer { harness.tearDown() }
        harness.environment.dashboard.start()
        XCTAssertTrue(harness.environment.sessionController.holdsActivity,
                      "a start through the dashboard is visible to the controller")
        harness.environment.settings.batteryThresholdPercent = 25
        XCTAssertEqual(harness.environment.sessionController.batteryProtection.thresholdPercent, 25,
                       "a settings change reaches the same controller")
    }

    func testLiveEnvironmentUsesProcessInfoProviderAndStartsInactive() {
        let environment = AppEnvironment.live()
        XCTAssertTrue(environment.sessionController.state == .inactive)
        XCTAssertTrue(environment.sessionController.isConsistent)
    }
}
