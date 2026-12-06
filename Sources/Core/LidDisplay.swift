import Foundation

/// While lid-closed mode keeps the Mac awake, the internal display would stay lit behind the closed lid,
/// wasting battery and adding heat. The app puts the display to sleep when the lid closes.

/// While the lid stays closed, the display sleep request is repeated at this interval,
/// in case something woke the display.
let displaySleepRepeatInterval: TimeInterval = 60

/// UserDefaults key of the menu option "Turn Off Display When Lid Is Closed" (default: on).
let turnOffDisplayDefaultsKey = "TurnOffDisplayWhenLidClosed"

/// Decides whether to put the display to sleep now.
/// - `lidClosed`: current lid state; `nil` = unknown (never acts).
/// - `lidWasClosed`: lid state at the previous check; `nil` = no previous check.
/// - `secondsSinceLastRequest`: time since the app last asked the display to sleep; `nil` = never.
/// Acts when the mode is on, the option is on and the lid is closed, and either the lid has just closed
/// or the last request is at least `displaySleepRepeatInterval` old.
func shouldSleepDisplay(modeOn: Bool, optionEnabled: Bool, lidClosed: Bool?, lidWasClosed: Bool?,
                        secondsSinceLastRequest: TimeInterval?) -> Bool {
    guard modeOn, optionEnabled, lidClosed == true else { return false }
    if lidWasClosed != true { return true }
    guard let elapsed = secondsSinceLastRequest else { return true }
    return elapsed >= displaySleepRepeatInterval
}
