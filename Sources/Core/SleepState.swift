import Foundation

/// Actual `disablesleep` state as read from the system.
/// `.unknown` means the value could not be read or parsed; it is never treated as "off".
enum SleepState: Equatable {
    case on
    case off
    case unknown
}

/// Parses `pmset -g` output: a line like `SleepDisabled  1` or `SleepDisabled  0`.
/// Anything else (no such line, another value, empty output) yields `.unknown`.
func parseSleepDisabled(_ pmsetOutput: String) -> SleepState {
    for line in pmsetOutput.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
        let tokens = line
            .split(whereSeparator: { $0 == " " || $0 == "\t" })
            .map(String.init)
        guard tokens.first == "SleepDisabled" else { continue }
        guard tokens.count >= 2 else { return .unknown }
        switch tokens[1] {
        case "1": return .on
        case "0": return .off
        default: return .unknown
        }
    }
    return .unknown
}
