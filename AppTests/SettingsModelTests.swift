import XCTest
import NOVACore
import NOVASystem
@testable import NOVA

@MainActor
final class SettingsModelTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = TestHarness()
    }

    override func tearDown() async throws {
        harness.tearDown()
    }

    private var settings: SettingsModel { harness.environment.settings }
    private var controller: SessionController { harness.environment.sessionController }

    func testFreshSettingsShowDefaults() {
        XCTAssertTrue(settings.batteryProtectionEnabled)
        XCTAssertEqual(settings.batteryThresholdPercent, 20)
        XCTAssertFalse(settings.launchAtLogin)
        XCTAssertNil(settings.launchAtLoginMessage)
    }

    func testThresholdRangeIsFiveToFifty() {
        XCTAssertEqual(SettingsModel.thresholdRange, 5...50)
    }

    func testBatteryToggleReachesControllerAndPersists() {
        settings.batteryProtectionEnabled = false
        XCTAssertFalse(controller.batteryProtection.isEnabled)
        XCTAssertFalse(AppPreferences(defaults: harness.defaults).batteryProtection.isEnabled)
    }

    func testThresholdChangeReachesControllerAndPersists() {
        settings.batteryThresholdPercent = 35
        XCTAssertEqual(controller.batteryProtection.thresholdPercent, 35)
        XCTAssertEqual(AppPreferences(defaults: harness.defaults).batteryProtection.thresholdPercent, 35)
    }

    func testChangingThresholdAboveCurrentChargeEndsActiveSession() throws {
        harness.power.state = PowerState(source: .battery, batteryPercent: 30)
        harness.environment.dashboard.start()           // allowed: 30 is above the default 20
        XCTAssertTrue(controller.state.isActiveForTests)

        settings.batteryThresholdPercent = 50            // now 30 is at or below the threshold
        if case .completed(let completed) = controller.state {
            XCTAssertEqual(completed.endReason, .batteryProtection)
        } else {
            XCTFail("expected the session to end immediately, got \(controller.state)")
        }
    }

    func testDisablingProtectionStopsItRefusingStarts() {
        harness.power.state = PowerState(source: .battery, batteryPercent: 10)
        settings.batteryProtectionEnabled = false
        XCTAssertTrue(harness.environment.dashboard.start())
    }

    func testLaunchAtLoginOnSucceedsAndReflectsSystemState() {
        settings.setLaunchAtLogin(true)
        XCTAssertTrue(settings.launchAtLogin)
        XCTAssertNil(settings.launchAtLoginMessage)
    }

    func testLaunchAtLoginFailureRevertsToSystemStateWithMessage() {
        harness.loginItem.failNextChange = true
        settings.setLaunchAtLogin(true)
        XCTAssertFalse(settings.launchAtLogin, "the toggle must show what the system actually reports")
        XCTAssertNotNil(settings.launchAtLoginMessage)
    }

    func testApprovalNeededIsExplainedWithoutClaimingItIsOn() {
        let loginItem = FakeLoginItem()
        loginItem.needsApproval = true
        let model = SettingsModel(controller: controller, preferences: harness.preferences, loginItem: loginItem,
                                  notifications: harness.environment.notifications)
        XCTAssertNotNil(model.launchAtLoginMessage, "the user is told approval is needed")
    }
}

private extension SessionState {
    var isActiveForTests: Bool {
        if case .active = self { return true }
        return false
    }
}
