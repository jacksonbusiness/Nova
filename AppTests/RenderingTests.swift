import AppKit
import SwiftUI
import XCTest
import NOVACore
@testable import NOVA

/// Renders the real dashboard and popover views to PNG files, so their appearance can be inspected.
/// This writes files to the test host's container. It asserts only that each render produced an image.
@MainActor
final class RenderingTests: XCTestCase {
    /// Hosts the view in a real AppKit window and captures that window's own pixels. This draws AppKit-backed
    /// controls (segmented pickers, link buttons) correctly, unlike `ImageRenderer`, and it needs no screen-recording permission.
    private func write<V: View>(_ view: V, named name: String, dark: Bool, size: CGSize, to directory: URL) throws {
        // A real MenuBarExtra or Window supplies a system background. The harness supplies the same one.
        let host = NSHostingView(rootView: view
            .frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, dark ? .dark : .light))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.setFrameTopLeftPoint(NSPoint(x: 40, y: 900))
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: bounds))
        host.cacheDisplay(in: bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try png.write(to: directory.appendingPathComponent("\(name).png"))
        window.orderOut(nil)
    }

    func testRenderFeatureSections() throws {
        let harness = TestHarness()
        defer { harness.tearDown() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NOVARenders")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let environment = harness.environment
        let work = PowerSchedule(name: "Work hours", details: "Office days", rule: try ScheduleRule(
            days: .weekdays, start: TimeOfDay(hour: 8, minute: 0)!, end: TimeOfDay(hour: 23, minute: 0)!))
        let weekend = PowerSchedule(name: "Weekend nights", rule: try ScheduleRule(
            days: [.saturday, .sunday], start: TimeOfDay(hour: 22, minute: 0)!, end: TimeOfDay(hour: 1, minute: 0)!),
            displayMode: .keepDisplayOn)
        environment.scheduleManager.upsert(work)
        environment.scheduleManager.upsert(weekend)
        for dark in [false, true] {
            let tag = dark ? "dark" : "light"
            try write(SchedulingView(manager: environment.scheduleManager), named: "scheduling-\(tag)", dark: dark,
                      size: CGSize(width: 880, height: 640), to: directory)
            try write(PresetsView(presets: environment.presets, dashboard: environment.dashboard), named: "presets-\(tag)",
                      dark: dark, size: CGSize(width: 880, height: 640), to: directory)
            try write(ActivityView(log: environment.powerLog, guardianLog: environment.guardian.log), named: "activity-\(tag)",
                      dark: dark, size: CGSize(width: 880, height: 640), to: directory)
            try write(AIGuardianView(model: environment.guardian), named: "guardian-\(tag)", dark: dark,
                      size: CGSize(width: 880, height: 640), to: directory)
        }
    }

    func testRenderDashboardAndPopover() throws {
        let harness = TestHarness()
        defer { harness.tearDown() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NOVARenders")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("RENDER-DIRECTORY \(directory.path)")

        let idle = harness.environment.dashboard
        harness.environment.dashboard.setDisplayMode(.keepDisplayOn)
        for dark in [false, true] {
            let tag = dark ? "dark" : "light"
            try write(DashboardView(model: idle), named: "dashboard-idle-\(tag)", dark: dark, size: CGSize(width: 480, height: 700), to: directory)
            try write(MenuBarPopover(model: idle, schedules: harness.environment.scheduleManager, presets: harness.environment.presets, lid: harness.environment.lidClosed), named: "popover-idle-\(tag)", dark: dark, size: CGSize(width: 300, height: 560), to: directory)
        }

        XCTAssertTrue(idle.start())
        harness.clock.advance(seconds: 600)   // 10 of 60 minutes elapsed below, so the ring is partly drained
        for dark in [false, true] {
            let tag = dark ? "dark" : "light"
            try write(DashboardView(model: idle), named: "dashboard-active-\(tag)", dark: dark, size: CGSize(width: 480, height: 700), to: directory)
            try write(MenuBarPopover(model: idle, schedules: harness.environment.scheduleManager, presets: harness.environment.presets, lid: harness.environment.lidClosed), named: "popover-active-\(tag)", dark: dark, size: CGSize(width: 300, height: 560), to: directory)
        }
    }
}
