import Foundation
import IOKit.ps

/// Power source: whether running on battery, and the charge level in percent.
/// No data (a Mac without a battery, an IOKit error) gives `onBattery = false`, `percent = nil`: battery protection does not trigger.
struct PowerSourceMonitor {
    static func current() -> (onBattery: Bool, percent: Int?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return (false, nil)
        }

        var onBattery = false
        if let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? {
            onBattery = (providing == kIOPSBatteryPowerValue)
        }

        guard let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return (onBattery, nil)
        }

        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?
                .takeUnretainedValue() as? [String: Any] else { continue }
            if let type = description[kIOPSTypeKey] as? String, type != kIOPSInternalBatteryType { continue }
            guard let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int,
                  maximum > 0 else { continue }
            let percent = max(0, min(100, current * 100 / maximum))
            return (onBattery, percent)
        }
        return (onBattery, nil)
    }
}
