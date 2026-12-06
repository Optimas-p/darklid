import Foundation

/// Battery threshold (percent): on battery power at or below this level, the mode is turned off.
let lowBatteryThreshold = 15

/// Reason why lid-closed mode cannot be kept on.
enum BlockReason: Equatable {
    case thermal
    case lowBattery(percent: Int)

    var message: String {
        switch self {
        case .thermal:
            return "Mac is overheating"
        case .lowBattery(let percent):
            return "Low battery: \(percent)%"
        }
    }
}

/// Protection decision. The thermal state is checked first.
/// No charge data (`nil`) or running on AC power: the battery does not block.
func protectionBlock(thermal: ProcessInfo.ThermalState, onBattery: Bool, batteryPercent: Int?) -> BlockReason? {
    if thermal == .serious || thermal == .critical {
        return .thermal
    }
    if onBattery, let percent = batteryPercent, percent <= lowBatteryThreshold {
        return .lowBattery(percent: percent)
    }
    return nil
}
