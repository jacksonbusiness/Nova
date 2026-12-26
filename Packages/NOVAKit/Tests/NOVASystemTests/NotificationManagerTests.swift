import XCTest
import NOVACore
@testable import NOVASystem

@MainActor
final class FakeNotificationCenter: NotificationCenterClient {
    var status: NotificationAuthorization
    var grantOnRequest: Bool
    var failDelivery = false
    private(set) var requestCount = 0
    private(set) var delivered: [(identifier: String, title: String)] = []

    init(status: NotificationAuthorization, grantOnRequest: Bool = true) {
        self.status = status
        self.grantOnRequest = grantOnRequest
    }

    func authorization() async -> NotificationAuthorization { status }

    func requestAuthorization() async throws -> Bool {
        requestCount += 1
        status = grantOnRequest ? .authorized : .denied
        return grantOnRequest
    }

    func deliver(identifier: String, title: String, body: String) async throws {
        if failDelivery { throw FakeError.failed }
        delivered.append((identifier, title))
    }

    enum FakeError: Error { case failed }
}

@MainActor
final class NotificationManagerTests: XCTestCase {
    private var now = Date(timeIntervalSince1970: 2_000_000)

    private func makeManager(
        center: FakeNotificationCenter,
        preferences: NotificationPreferences = NotificationPreferences()
    ) -> NotificationManager {
        NotificationManager(
            center: center,
            preferences: preferences,
            clock: { [self] in self.now },
            persist: { _ in }
        )
    }

    private func content(_ category: NotificationCategory, id: String = "id") -> NotificationContent {
        NotificationContent(category: category, title: "Title", body: "Body", identifier: id)
    }

    func testPostsWhenAuthorizedAndEnabled() async {
        let center = FakeNotificationCenter(status: .authorized)
        let manager = makeManager(center: center)
        await manager.refreshAuthorization()
        let delivered = await manager.post(content(.lowBattery))
        XCTAssertTrue(delivered)
        XCTAssertEqual(center.delivered.first?.title, "Title")
    }

    func testDeniedAuthorizationPostsNothingAndDoesNotRequestAgain() async {
        let center = FakeNotificationCenter(status: .denied)
        let manager = makeManager(center: center)
        await manager.refreshAuthorization()
        let delivered = await manager.post(content(.lowBattery))
        XCTAssertFalse(delivered)
        XCTAssertTrue(center.delivered.isEmpty)
        XCTAssertEqual(center.requestCount, 0, "a denied permission must not be re-requested silently")
    }

    func testEnablingACategoryRequestsPermissionOnlyWhenNotDetermined() async {
        let center = FakeNotificationCenter(status: .notDetermined)
        let manager = makeManager(center: center, preferences: NotificationPreferences())
        await manager.refreshAuthorization()
        await manager.setEnabled(.sessionEnded, true)
        XCTAssertEqual(center.requestCount, 1)
        XCTAssertTrue(manager.preferences.isEnabled(.sessionEnded))
    }

    func testEnablingWhileDeniedDoesNotPrompt() async {
        let center = FakeNotificationCenter(status: .denied)
        let manager = makeManager(center: center)
        await manager.refreshAuthorization()
        await manager.setEnabled(.sessionEnded, true)
        XCTAssertEqual(center.requestCount, 0)
        XCTAssertEqual(manager.authorization, .denied)
    }

    func testDisabledCategoryIsNotDelivered() async {
        let center = FakeNotificationCenter(status: .authorized)
        let manager = makeManager(center: center)
        await manager.refreshAuthorization()
        let delivered = await manager.post(content(.sessionEnded))
        XCTAssertFalse(delivered)
    }

    func testDuplicateWithinIntervalIsNotDeliveredTwice() async {
        let center = FakeNotificationCenter(status: .authorized)
        let manager = makeManager(center: center)
        await manager.refreshAuthorization()
        let first = await manager.post(content(.lowBattery))
        let second = await manager.post(content(.lowBattery))
        XCTAssertTrue(first)
        XCTAssertFalse(second)
        XCTAssertEqual(center.delivered.count, 1)
    }

    func testDeliveryFailureIsReportedNotSilent() async {
        let center = FakeNotificationCenter(status: .authorized)
        center.failDelivery = true
        let manager = makeManager(center: center)
        await manager.refreshAuthorization()
        let delivered = await manager.post(content(.lowBattery))
        XCTAssertFalse(delivered)
        XCTAssertNotNil(manager.lastDeliveryError)
    }

    func testPostUsesTheContentIdentifierSoRepeatsReplace() async {
        let center = FakeNotificationCenter(status: .authorized)
        let manager = makeManager(center: center)
        await manager.refreshAuthorization()
        _ = await manager.post(content(.lowBattery, id: "battery.low"))
        XCTAssertEqual(center.delivered.first?.identifier, "battery.low")
    }
}
