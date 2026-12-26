import Foundation
import IOKit.ps

// Usage: power_probe snapshot | power_probe watch <seconds>
struct PowerSnapshot: CustomStringConvertible {
    let providing: String
    let batteryPresent: Bool
    let percent: Int?
    let isCharging: Bool?
    let timeToEmpty: Int?
    var description: String {
        "providing=\(providing) batteryPresent=\(batteryPresent) percent=\(percent.map(String.init) ?? "nil") charging=\(isCharging.map(String.init) ?? "nil") timeToEmptyMin=\(timeToEmpty.map(String.init) ?? "nil")"
    }
}

func readSnapshot() -> PowerSnapshot? {
    guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return nil }
    let providing = (IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String?) ?? "unknown"
    let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] ?? []
    var present = false, percent: Int? = nil, charging: Bool? = nil, tte: Int? = nil
    for ps in sources {
        guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else { continue }
        if (desc[kIOPSTypeKey] as? String) != kIOPSInternalBatteryType { continue }
        present = (desc[kIOPSIsPresentKey] as? Bool) ?? false
        if let cur = desc[kIOPSCurrentCapacityKey] as? Int, let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 {
            percent = Int((Double(cur) / Double(max) * 100).rounded())
        }
        charging = desc[kIOPSIsChargingKey] as? Bool
        tte = desc[kIOPSTimeToEmptyKey] as? Int
    }
    return PowerSnapshot(providing: providing, batteryPresent: present, percent: percent, isCharging: charging, timeToEmpty: tte)
}

let args = CommandLine.arguments
if args.count > 1 && args[1] == "watch" {
    let seconds = args.count > 2 ? Double(args[2]) ?? 30 : 30
    print("WATCH start: \(readSnapshot().map(\.description) ?? "nil")"); fflush(stdout)
    // Callback is a C function pointer; it must not capture context.
    let callback: IOPowerSourceCallbackType = { _ in
        let s = readSnapshot().map { $0.description } ?? "nil"
        print("CHANGE \(Date()): \(s)"); fflush(stdout)
    }
    guard let source = IOPSNotificationCreateRunLoopSource(callback, nil)?.takeRetainedValue() else {
        print("FAILED to create run loop source"); exit(1)
    }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    print("WATCH end")
} else {
    print("SNAPSHOT \(readSnapshot().map(\.description) ?? "nil")")
}
