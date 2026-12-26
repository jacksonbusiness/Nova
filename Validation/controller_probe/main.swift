import AppKit
import Foundation
import NOVACore
import NOVASystem

// Real-world probe for SessionController. It uses the real clock, the real ProcessInfo activity,
// the real Task-based scheduler, and the real observers. It is not a unit test.
//
// Usage: controller_probe <sessionSeconds> <keepDisplayOn|allowDisplaySleep> [--stop-after S] [--quit-after S]
// Output is one timestamped line per observed event. Exit status 0 means the session ended.

func stamp() -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    return f.string(from: Date())
}

func log(_ message: String) {
    print("\(stamp())  \(message)")
    fflush(stdout)
}

func describe(_ state: SessionState) -> String {
    switch state {
    case .inactive:
        return "inactive"
    case .active(let s):
        let remaining = s.remaining(at: ContinuousClock().now).map { "\($0)" } ?? "indefinite"
        return "active (remaining \(remaining))"
    case .completed(let c):
        return "completed reason=\(c.endReason) endedAt(wall)=\(c.endedAt.wall)"
    }
}

let args = CommandLine.arguments
guard args.count >= 3, let seconds = Double(args[1]) else {
    print("usage: controller_probe <sessionSeconds> <keepDisplayOn|allowDisplaySleep> [--stop-after S] [--quit-after S] [--battery-threshold N]")
    exit(2)
}
let mode: DisplayMode = args[2] == "allowDisplaySleep" ? .allowDisplaySleep : .keepDisplayOn
var stopAfter: Double?
var quitAfter: Double?
var batteryThreshold: Int?
var index = 3
while index < args.count - 1 {
    switch args[index] {
    case "--stop-after": stopAfter = Double(args[index + 1])
    case "--quit-after": quitAfter = Double(args[index + 1])
    case "--battery-threshold": batteryThreshold = Int(args[index + 1])
    default: break
    }
    index += 2
}

@MainActor
final class Probe {
    let controller: SessionController
    private var lifecycle: SystemLifecycleObserver?
    private var powerObserver: PowerSourceObserver?
    private var lastState = ""
    private var lastPower = ""
    private var wakeToken: NSObjectProtocol?

    init(batteryThreshold: Int?) {
        let rule = batteryThreshold.map { BatteryProtection(isEnabled: true, thresholdPercent: $0) }
            ?? ProductDefaults.batteryProtection
        controller = SessionController(
            batteryProtection: rule,
            activity: ProcessInfoActivityProvider(),
            clock: SystemSessionClock(),
            scheduler: TaskWakeupScheduler(),
            readPowerState: { PowerSourceReader.currentState() }
        )
    }

    func startObservers(controller: SessionController) {
        let observer = SystemLifecycleObserver(
            onWake: { [weak controller] in
                log("WAKE notification received")
                controller?.handleSystemDidWake()
            },
            onWillTerminate: { [weak controller] in
                log("TERMINATE notification received")
                controller?.handleApplicationWillTerminate()
            })
        observer.start()
        lifecycle = observer

        let power = PowerSourceObserver(onChange: { [weak controller] in
            log("POWER-SOURCE notification received")
            controller?.handlePowerSourceChanged()
        })
        power.start()
        powerObserver = power
    }

    func poll() {
        let state = describe(controller.state)
        if state != lastState {
            log("STATE \(state)  holdsActivity=\(controller.holdsActivity) consistent=\(controller.isConsistent)")
            lastState = state
        }
        let p = PowerSourceReader.currentState()
        let powerText = "\(p.source) \(p.batteryPercent.map { "\($0)%" } ?? "no battery")"
        if powerText != lastPower {
            log("POWER \(powerText)")
            lastPower = powerText
        }
    }

    func observeWake() {
        wakeToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                log("WAKE (probe observer)")
            }
    }

    func shutdown() {
        lifecycle?.stop()
        powerObserver?.stop()
    }
}

let probe = MainActor.assumeIsolated { Probe(batteryThreshold: batteryThreshold) }
MainActor.assumeIsolated {
    probe.startObservers(controller: probe.controller)
    probe.observeWake()
    do {
        let duration: SessionDuration = try .limited(seconds: seconds)
        try probe.controller.startSession(displayMode: mode, duration: duration)
        log("STARTED seconds=\(seconds) mode=\(mode.rawValue)")
    } catch {
        log("START FAILED: \(error)")
        exit(1)
    }
    let started = Date()
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { timer in
        MainActor.assumeIsolated {
            probe.poll()
            let elapsed = Date().timeIntervalSince(started)
            if let s = stopAfter, elapsed >= s {
                stopAfter = nil
                log("PROBE requesting stop")
                probe.controller.stopSession()
            }
            if let q = quitAfter, elapsed >= q {
                quitAfter = nil
                log("PROBE simulating application termination")
                probe.controller.handleApplicationWillTerminate()
            }
            if case .completed = probe.controller.state {
                log("DONE, activity released=\(!probe.controller.holdsActivity)")
                probe.shutdown()
                timer.invalidate()
                exit(0)
            }
            if elapsed > seconds + 30 {
                log("TIMEOUT: session did not end")
                exit(3)
            }
        }
    }
}
RunLoop.main.run()
