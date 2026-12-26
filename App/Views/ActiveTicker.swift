import SwiftUI

/// Re-renders its content once per second, but only while a session is active.
///
/// Idle: no timer runs and the content updates only on events. Active: a state-driven tick, which
/// is also what keeps the menu bar label and popover current. `TimelineView` is deliberately not
/// used here: inside a `MenuBarExtra` it drove a continuous layout loop (see TECHNICAL_VALIDATION.md, 13).
struct ActiveTicker<Content: View>: View {
    let isActive: Bool
    @ViewBuilder let content: (Int) -> Content
    @State private var tick = 0

    var body: some View {
        content(tick)
            .task(id: isActive) {
                guard isActive else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    tick &+= 1
                }
            }
    }
}
