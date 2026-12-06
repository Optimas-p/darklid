import Foundation

let supportEmail = "wo5.appsdevelop@gmail.com"
let projectURLString = "https://github.com/Optimas-p/off-screen-switcher"

/// Everything the diagnostics report needs. It holds no user name, host name, serial number or paths.
struct DiagnosticsInput {
    let appVersion: String
    let macOSVersion: String
    let macModel: String
    let state: SleepState
    /// `nil` means the power source is unknown.
    let onBattery: Bool?
    let batteryPercent: Int?
    let thermal: ProcessInfo.ThermalState
    let lastNotice: String?
    let lastAutoOff: String?
    let checkedAt: String
}

/// "Battery, 64%", "Power Adapter, 100%", "Power Adapter" (no charge data) or "Unknown" (unknown power source).
func powerDescription(onBattery: Bool?, percent: Int?) -> String {
    guard let onBattery = onBattery else { return "Unknown" }
    let source = onBattery ? "Battery" : "Power Adapter"
    if let percent = percent {
        return "\(source), \(percent)%"
    }
    return source
}

func thermalDescription(_ thermal: ProcessInfo.ThermalState) -> String {
    switch thermal {
    case .nominal: return "Normal"
    case .fair: return "Elevated"
    case .serious: return "High"
    case .critical: return "Critical"
    @unknown default: return "Unknown"
    }
}

func stateDescription(_ state: SleepState) -> String {
    switch state {
    case .on: return "On (SleepDisabled = 1)"
    case .off: return "Off (SleepDisabled = 0)"
    case .unknown: return "Unknown (could not read pmset)"
    }
}

func diagnosticsReport(_ d: DiagnosticsInput) -> String {
    [
        "App: Off Screen Switcher \(d.appVersion)",
        "macOS: \(d.macOSVersion)",
        "Mac: \(d.macModel)",
        "Lid-closed mode: \(stateDescription(d.state))",
        "Power: \(powerDescription(onBattery: d.onBattery, percent: d.batteryPercent))",
        "Temperature: \(thermalDescription(d.thermal))",
        "Last notice: \(d.lastNotice ?? "none")",
        "Last auto-off: \(d.lastAutoOff ?? "none")",
        "Checked at: \(d.checkedAt)"
    ].joined(separator: "\n")
}

/// Text of a problem report (email or GitHub issue): room for the description, then the diagnostics.
func problemReportBody(_ report: String) -> String {
    "Describe the problem:\n\n\n\n---\nDiagnostics (please keep):\n\(report)"
}

// MARK: - URLs

/// Only unreserved characters stay as they are; everything else, including space, newline, "&", "#", "?", "+" and "=",
/// is percent-encoded (non-ASCII as UTF-8).
private let queryValueAllowed = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

private func encodedQuery(_ items: [(name: String, value: String)]) -> String {
    items.map { item in
        let value = item.value.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? ""
        return "\(item.name)=\(value)"
    }.joined(separator: "&")
}

func mailtoURL(subject: String, body: String) -> URL? {
    var components = URLComponents()
    components.scheme = "mailto"
    components.path = supportEmail
    components.percentEncodedQuery = encodedQuery([("subject", subject), ("body", body)])
    return components.url
}

func githubIssueURL(title: String, body: String) -> URL? {
    guard var components = URLComponents(string: projectURLString) else { return nil }
    components.path += "/issues/new"
    components.percentEncodedQuery = encodedQuery([("title", title), ("body", body)])
    return components.url
}
