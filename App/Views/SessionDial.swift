import SwiftUI
import NOVACore

/// What the dial shows, derived from a snapshot. Pure, so it is testable without a view.
struct SessionDialModel: Equatable {
    let isActive: Bool
    /// Share of the session still to run, from 1 (just started) to 0 (finished). Ready shows a full, quiet ring.
    let remainingFraction: Double
    let clock: String
    let spoken: String

    init(snapshot: DashboardSnapshot) {
        isActive = snapshot.isActive
        if let elapsed = snapshot.elapsedFraction {
            remainingFraction = min(max(1 - elapsed, 0), 1)
        } else {
            remainingFraction = 1
        }
        if let remaining = snapshot.remaining, snapshot.isActive {
            clock = DurationFormat.clock(remaining)
            spoken = DurationFormat.spoken(remaining)
        } else {
            clock = ""
            spoken = ""
        }
    }
}

/// The central dial: a countdown ring when a session runs, and a calm "Ready" state when it does not.
/// It never shows a countdown while idle, because idle is not counting down to anything.
struct SessionDial: View {
    let snapshot: DashboardSnapshot
    var diameter: CGFloat = 180
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dial = SessionDialModel(snapshot: snapshot)
        let line = diameter * 0.065
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: line)
            if dial.isActive {
                Circle()
                    .trim(from: 0, to: dial.remainingFraction)
                    .stroke(.tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .linear(duration: 0.9), value: dial.remainingFraction)
            }
            VStack(spacing: diameter * 0.02) {
                if dial.isActive {
                    Text(dial.clock)
                        .font(.system(size: diameter * 0.19, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                    Text("remaining")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "cup.and.saucer")
                        .font(.system(size: diameter * 0.2))
                        .foregroundStyle(.secondary)
                    Text("Ready")
                        .font(.headline)
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(dial.isActive ? "Time remaining" : "Ready")
        .accessibilityValue(dial.isActive ? dial.spoken : "Not keeping this Mac awake")
        .accessibilityIdentifier(dial.isActive ? "remainingTime" : "sessionDial")
    }
}
