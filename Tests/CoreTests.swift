import Foundation

var failures = 0

func check(_ cond: Bool, _ name: String) {
    if cond {
        print("ok   \(name)")
    } else {
        print("FAIL \(name)")
        failures += 1
    }
}

// MARK: parseSleepDisabled

check(parseSleepDisabled(" SleepDisabled\t\t1\n") == .on, "parse_on")

let realSample = "System-wide power settings:\n SleepDisabled\t\t0\nCurrently in use:\n standby              1\n sleep                1 (sleep prevented by powerd)\n"
check(parseSleepDisabled(realSample) == .off, "parse_off")

check(parseSleepDisabled("Currently in use:\n sleep 1\n") == .unknown, "parse_missingLine_isUnknown")
check(parseSleepDisabled(" SleepDisabled\t\tyes") == .unknown, "parse_garbageValue_isUnknown")
check(parseSleepDisabled("") == .unknown, "parse_empty_isUnknown")
check(parseSleepDisabled(" sleep 1\n disablesleep 1") == .unknown, "parse_doesNotMatchOtherKeys")

// MARK: protectionBlock

check(protectionBlock(thermal: .serious, onBattery: false, batteryPercent: nil) == .thermal,
      "protection_thermalSerious_blocks")
check(protectionBlock(thermal: .critical, onBattery: false, batteryPercent: nil) == .thermal,
      "protection_thermalCritical_blocks")
check(protectionBlock(thermal: .fair, onBattery: false, batteryPercent: nil) == nil,
      "protection_thermalFair_allows")
check(protectionBlock(thermal: .nominal, onBattery: false, batteryPercent: nil) == nil,
      "protection_thermalNominal_allows")
check(protectionBlock(thermal: .nominal, onBattery: true, batteryPercent: 15) == .lowBattery(percent: 15),
      "protection_battery15_blocks")
check(protectionBlock(thermal: .nominal, onBattery: true, batteryPercent: 16) == nil,
      "protection_battery16_allows")
check(protectionBlock(thermal: .nominal, onBattery: false, batteryPercent: 5) == nil,
      "protection_acPowerLowCharge_allows")
check(protectionBlock(thermal: .nominal, onBattery: true, batteryPercent: nil) == nil,
      "protection_nilPercent_allows")
check(protectionBlock(thermal: .serious, onBattery: true, batteryPercent: 10) == .thermal,
      "protection_thermalCheckedFirst")

// MARK: messages

check(BlockReason.thermal.message == "Mac is overheating", "message_thermal")
check(BlockReason.lowBattery(percent: 12).message == "Low battery: 12%", "message_lowBattery")

// MARK: descriptions

check(powerDescription(onBattery: true, percent: 64) == "Battery, 64%", "power_battery")
check(powerDescription(onBattery: false, percent: 100) == "Power Adapter, 100%", "power_adapter")
check(powerDescription(onBattery: false, percent: nil) == "Power Adapter", "power_adapterNoPercent")
check(powerDescription(onBattery: nil, percent: nil) == "Unknown", "power_unknown")

check(thermalDescription(.nominal) == "Normal", "thermal_nominal")
check(thermalDescription(.fair) == "Elevated", "thermal_fair")
check(thermalDescription(.serious) == "High", "thermal_serious")
check(thermalDescription(.critical) == "Critical", "thermal_critical")

check(stateDescription(.on) == "On (SleepDisabled = 1)", "stateDescription_on")
check(stateDescription(.off) == "Off (SleepDisabled = 0)", "stateDescription_off")
check(stateDescription(.unknown) == "Unknown (could not read pmset)", "stateDescription_unknown")

// MARK: diagnosticsReport

let sampleInput = DiagnosticsInput(
    appVersion: "1.0", macOSVersion: "Version 15.3 (Build 24D60)", macModel: "Mac15,12",
    state: .on, onBattery: true, batteryPercent: 64, thermal: .fair,
    lastNotice: nil, lastAutoOff: "Low battery: 15%, 14:05", checkedAt: "14:07:31")
let sampleReport = diagnosticsReport(sampleInput)
let expectedLines = [
    "App: Off Screen Switcher 1.0",
    "macOS: Version 15.3 (Build 24D60)",
    "Mac: Mac15,12",
    "Lid-closed mode: On (SleepDisabled = 1)",
    "Power: Battery, 64%",
    "Temperature: Elevated",
    "Last notice: none",
    "Last auto-off: Low battery: 15%, 14:05",
    "Checked at: 14:07:31"
]
check(sampleReport.components(separatedBy: "\n") == expectedLines, "report_lines")
check(!sampleReport.contains(NSUserName()), "report_noUserName")
check(!sampleReport.contains("/" + "Users" + "/"), "report_noUserPaths")

let unknownReport = diagnosticsReport(DiagnosticsInput(
    appVersion: "?", macOSVersion: "x", macModel: "y", state: .unknown, onBattery: nil, batteryPercent: nil,
    thermal: .nominal, lastNotice: "Could not switch: no permission", lastAutoOff: nil, checkedAt: "00:00:00"))
check(unknownReport.contains("Lid-closed mode: Unknown (could not read pmset)"), "report_unknownState")
check(unknownReport.contains("Power: Unknown"), "report_unknownPower")
check(unknownReport.contains("Last notice: Could not switch: no permission"), "report_lastNotice")
check(unknownReport.contains("Last auto-off: none"), "report_noAutoOff")

check(problemReportBody("R1\nR2") == "Describe the problem:\n\n\n\n---\nDiagnostics (please keep):\nR1\nR2",
      "problemReportBody_layout")

// MARK: URLs

func queryValues(_ url: URL?) -> [String: String] {
    guard let url = url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [:] }
    var values: [String: String] = [:]
    for item in components.queryItems ?? [] {
        values[item.name] = item.value ?? ""
    }
    return values
}

let trickyBody = "a & b # c + d = e?\nline2"
let mailSubject = "Off Screen Switcher 1.0 problem report"
let mail = mailtoURL(subject: mailSubject, body: trickyBody)
check(mail != nil, "mailto_built")
check(mail?.scheme == "mailto", "mailto_scheme")
check(mail?.absoluteString.hasPrefix("mailto:\(supportEmail)?") ?? false, "mailto_address")
let mailValues = queryValues(mail)
check(mailValues["body"] == trickyBody, "mailto_bodyRoundTrip")
check(mailValues["subject"] == mailSubject, "mailto_subjectRoundTrip")
check(mailValues.count == 2, "mailto_onlyTwoFields")
let mailText = mail?.absoluteString ?? ""
check(!mailText.contains(" ") && !mailText.contains("\n"), "mailto_noRawSpaceOrNewline")
check(mailText.contains("%2B") && !mailText.contains("+"), "mailto_plusEncoded")

let fullBody = problemReportBody(sampleReport)
check(queryValues(mailtoURL(subject: mailSubject, body: fullBody))["body"] == fullBody, "mailto_fullReportRoundTrip")

let issueURL = githubIssueURL(title: "Problem: ", body: trickyBody)
check(issueURL != nil, "issue_built")
check(issueURL?.scheme == "https", "issue_scheme")
check(issueURL?.host == "github.com", "issue_host")
check(issueURL?.path == "/Optimas-p/off-screen-switcher/issues/new", "issue_path")
let issueValues = queryValues(issueURL)
check(issueValues["title"] == "Problem: ", "issue_titleRoundTrip")
check(issueValues["body"] == trickyBody, "issue_bodyRoundTrip")
check(queryValues(githubIssueURL(title: "Problem: ", body: fullBody))["body"] == fullBody, "issue_fullReportRoundTrip")

// MARK: - Display off when the lid closes

func sleepNow(_ modeOn: Bool, _ option: Bool, _ closed: Bool?, _ wasClosed: Bool?, _ since: TimeInterval?) -> Bool {
    shouldSleepDisplay(modeOn: modeOn, optionEnabled: option, lidClosed: closed, lidWasClosed: wasClosed,
                       secondsSinceLastRequest: since)
}
check(sleepNow(true, true, true, false, nil), "display_lidJustClosed_sleeps")
check(sleepNow(true, true, true, nil, nil), "display_firstCheckLidClosed_sleeps")
check(!sleepNow(true, true, true, true, 10), "display_stillClosedRecently_waits")
check(sleepNow(true, true, true, true, 60), "display_stillClosed60s_repeats")
check(sleepNow(true, true, true, true, nil), "display_stillClosedNoRequestYet_sleeps")
check(!sleepNow(false, true, true, false, nil), "display_modeOff_doesNothing")
check(!sleepNow(true, false, true, false, nil), "display_optionOff_doesNothing")
check(!sleepNow(true, true, false, true, nil), "display_lidOpen_doesNothing")
check(!sleepNow(true, true, nil, false, nil), "display_lidUnknown_doesNothing")
check(turnOffDisplayDefaultsKey == "TurnOffDisplayWhenLidClosed", "display_defaultsKey")

if failures > 0 {
    print("\(failures) TEST(S) FAILED")
    exit(1)
}
print("ALL TESTS PASSED")
