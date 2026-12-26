import Foundation
import IOKit.ps
import NOVACore

/// Reads the current power source and internal battery charge using public IOKit power-source APIs.
///
/// Verified on macOS 27.0.1 against `pmset -g batt` (see docs/TECHNICAL_VALIDATION.md).
public enum PowerSourceReader {
    public static func currentState() -> PowerState {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return PowerState(source: .unknown, batteryPercent: nil)
        }

        let source: PowerSource
        switch IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String? {
        case kIOPSACPowerValue: source = .ac
        case kIOPSBatteryPowerValue: source = .battery
        default: source = .unknown
        }

        var percent: Int?
        let supplies = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for supply in supplies {
            guard let description = IOPSGetPowerSourceDescription(blob, supply)?
                .takeUnretainedValue() as? [String: Any],
                description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let current = description[kIOPSCurrentCapacityKey] as? Int,
                let maximum = description[kIOPSMaxCapacityKey] as? Int,
                maximum > 0
            else { continue }
            percent = Int((Double(current) / Double(maximum) * 100).rounded())
        }

        return PowerState(source: source, batteryPercent: percent)
    }
}
