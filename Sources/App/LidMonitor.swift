import Foundation
import IOKit

/// Lid (clamshell) state from the power management root domain. Readable by any user, no privileges needed.
enum LidMonitor {
    /// `true` = closed, `false` = open, `nil` = unknown (no lid, or the property is unavailable).
    static func isClosed() -> Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        guard let value = IORegistryEntryCreateCFProperty(
            service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        return (value as? Bool) ?? (value as? NSNumber)?.boolValue
    }
}
