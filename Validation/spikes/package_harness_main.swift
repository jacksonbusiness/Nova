import Foundation
import NOVACore
import NOVASystem

var failures = 0
func check(_ cond: Bool, _ name: String) { print((cond ? "PASS " : "FAIL ") + name); if !cond { failures += 1 } }

// BatteryProtection logic (mirrors BatteryProtectionTests)
let r20 = BatteryProtection(isEnabled: true, thresholdPercent: 20)
check(r20.shouldEndSession(for: PowerState(source: .battery, batteryPercent: 20)), "ends on battery at threshold")
check(r20.shouldEndSession(for: PowerState(source: .battery, batteryPercent: 5)), "ends on battery below threshold")
check(!r20.shouldEndSession(for: PowerState(source: .battery, batteryPercent: 21)), "does not end above threshold")
check(!BatteryProtection(isEnabled: true, thresholdPercent: 50).shouldEndSession(for: PowerState(source: .ac, batteryPercent: 1)), "never ends on AC")
check(!BatteryProtection(isEnabled: true, thresholdPercent: 50).shouldEndSession(for: PowerState(source: .unknown, batteryPercent: 1)), "never ends on unknown source")
check(!BatteryProtection(isEnabled: true, thresholdPercent: 50).shouldEndSession(for: PowerState(source: .battery, batteryPercent: nil)), "never ends without reading")
check(!BatteryProtection(isEnabled: false, thresholdPercent: 50).shouldEndSession(for: PowerState(source: .battery, batteryPercent: 1)), "disabled never ends")
check(BatteryProtection(isEnabled: true, thresholdPercent: 0).thresholdPercent == 5, "threshold clamps low to 5")
check(BatteryProtection(isEnabled: true, thresholdPercent: 99).thresholdPercent == 50, "threshold clamps high to 50")
check(PowerState(source: .battery, batteryPercent: 140).batteryPercent == 100, "percent clamps to 100")
check(PowerState(source: .battery, batteryPercent: -3).batteryPercent == 0, "percent clamps to 0")
check(DisplayMode.keepDisplayOn.preventsDisplaySleep && !DisplayMode.allowDisplaySleep.preventsDisplaySleep, "display mode mapping")

// ProcessInfoActivityProvider: real begin/end
let provider = ProcessInfoActivityProvider()
for flag in [true, false] {
    let token = provider.beginActivity(preventDisplaySleep: flag, reason: "NOVA harness")
    provider.endActivity(token)
    check(true, "begin/end preventDisplaySleep=\(flag) completed")
}

// PowerSourceReader: live invariants
let s = PowerSourceReader.currentState()
print("live state: \(s)")
if let p = s.batteryPercent { check((0...100).contains(p), "live percent in range") }
if s.source == .battery { check(s.batteryPercent != nil, "on battery implies a reading") }
check(s.source != .unknown, "live source is determined on this Mac")

print(failures == 0 ? "ALL HARNESS CHECKS PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
