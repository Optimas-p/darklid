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

if failures > 0 {
    print("\(failures) TEST(S) FAILED")
    exit(1)
}
print("ALL TESTS PASSED")
