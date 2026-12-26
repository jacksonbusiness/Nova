import XCTest
@testable import NOVASystem

/// Registration and teardown only. The callbacks depend on real wake, termination, and power events,
/// which are verified manually (docs/TECHNICAL_VALIDATION.md, section 5).
@MainActor
final class LifecycleObserverTests: XCTestCase {
    func testSystemLifecycleObserverRegistersAndRemovesCleanly() {
        let observer = SystemLifecycleObserver(onWake: {}, onWillTerminate: {})
        XCTAssertFalse(observer.isObserving)
        observer.start()
        XCTAssertTrue(observer.isObserving)
        observer.start()                       // second start must not double-register
        observer.stop()
        XCTAssertFalse(observer.isObserving)
        observer.stop()                        // second stop is harmless
    }

    func testPowerSourceObserverStartsAndStopsIdempotently() {
        let observer = PowerSourceObserver(onChange: {})
        XCTAssertFalse(observer.isRunning)
        observer.start()
        XCTAssertTrue(observer.isRunning)
        observer.start()                       // second start must not add a second source
        observer.stop()
        XCTAssertFalse(observer.isRunning)
        observer.stop()
    }
}
