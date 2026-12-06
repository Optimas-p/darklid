# Off Screen Switcher

A macOS menu bar app that keeps your MacBook awake with the lid closed, and puts it back to normal sleep with one click. It wraps `pmset -a disablesleep` in a simple toggle, adds thermal and low-battery protection, and works for every user account on the Mac, including standard (non-admin) ones, after a one-time installation.

## Features

- **The icon always shows the real system state.** The app reads `pmset -g` every 2 seconds and never relies on a stored value.
  - The icon is an external monitor with a closed laptop in front of it.
  - Red screen: the Mac stays awake with the lid closed (`disablesleep 1`).
  - Empty screen (follows the menu bar colour): normal sleep (`disablesleep 0`).
  - Three yellow dots on the screen: the state could not be read. Unknown is never shown as "off".
- **Left click** toggles the mode. **Right click** (or Control-click) opens the menu:
  - a header with the current state (red dot: on, empty circle: off, yellow triangle: unknown) and the Turn On / Turn Off item;
  - live info lines: power source and battery level, temperature (Normal, Elevated, High, Critical) and the time of the last check, plus the reason for the last automatic turn-off, if any;
  - **Check State Now**: reads the system again and shows a window with the system setting, power, temperature and protection status, with a "Copy Details" button;
  - **About Off Screen Switcher**, **Report a Problem by Email…**, **Report a Problem on GitHub…** (both prefill a short diagnostics report with the app, macOS and Mac model versions, the mode, power, temperature and the last notice; no user name, host name or serial number), **Visit Website**, and **Quit Off Screen Switcher**.
- **Display off with the lid closed.** While the mode is on and the lid is closed, the app turns the built-in display off (`pmset displaysleepnow`, no admin rights needed), so the screen does not stay lit behind the lid, wasting battery and adding heat. The request is repeated every 60 seconds while the lid stays closed. You can switch this off in the menu: "Turn Off Display When Lid Is Closed" (on by default, per user).
- **Protection.** The mode turns itself off, and refuses to turn on, when the thermal state is serious or critical, or when the Mac is running on battery at 15% or lower.
- **Returns to normal sleep** when you quit the app, log out, shut down or restart, and at every boot (through a LaunchDaemon).
- **Works for every user account**, including non-admin accounts. Each logged-in user gets their own menu bar icon, and all of them show the same system state.

## Requirements

- macOS 13 or later
- Apple silicon (arm64)
- An administrator password, once, at install time

## Install

1. Download `OffScreenSwitcher-1.2.pkg` from the [latest release](https://github.com/Optimas-p/off-screen-switcher/releases/latest).
2. Double-click the package and follow the installer.
3. The package is not notarized. If macOS blocks it, open System Settings → Privacy & Security and click "Open Anyway" next to the package.
4. On a standard (non-admin) account, the installer asks for an administrator name and password once.

The icon appears in the menu bar right after installation and at every login.

## Usage

- Click the icon to turn lid-closed mode on or off.
- Right-click (or Control-click) the icon for the menu: state and details, the "Turn Off Display When Lid Is Closed" option, Check State Now, About, Report a Problem (by email or on GitHub), Visit Website and Quit.
- Red means the Mac will not sleep when you close the lid. Turn it off when you are done.

## Security model

The installer adds one sudo rule, `/etc/sudoers.d/wodevelopment-offscreenswitcher`. It lets every user run, without a password, exactly two commands and nothing else (no wildcards):

```
/usr/bin/pmset -a disablesleep 1
```

```
/usr/bin/pmset -a disablesleep 0
```

- The rule is validated with `visudo` before it is installed.
- Worst case if a user account is compromised: the Mac is kept awake until the next reboot. There is no privilege escalation.
- All installed files are owned by root and are not writable by users.
- The boot LaunchDaemon only calls `/usr/bin/pmset`.
- The app has no network access, stores no passwords and never invokes a shell. It runs fixed commands with explicit argument lists.

## Installed files

- `/Applications/Off Screen Switcher.app`
- `/etc/sudoers.d/wodevelopment-offscreenswitcher`
- `/Library/LaunchDaemons/com.wodevelopment.offscreenswitcher.bootreset.plist`
- `/Library/LaunchAgents/com.wodevelopment.offscreenswitcher.plist`

## Uninstall

The uninstaller ships inside the app. It returns the Mac to normal sleep, stops the app and the services, and removes every installed file.

From an administrator account, in Terminal:

```
sudo "/Applications/Off Screen Switcher.app/Contents/Resources/uninstall.sh"
```

From a standard account, in Terminal:

```
su ADMIN -c "sudo '/Applications/Off Screen Switcher.app/Contents/Resources/uninstall.sh'"
```

Replace `ADMIN` with the short name of an administrator account. You are asked for that administrator's password.

## Check state

In Terminal, from any account. `1` means awake with the lid closed, `0` means normal sleep.

```
pmset -g | grep SleepDisabled
```

## Build from source

You need the Xcode Command Line Tools. Run the commands from the project folder.

Build the app and run the tests (output goes to `build/`):

```
scripts/build.sh
```

Build the installer package (output goes to `dist/`):

```
scripts/package.sh
```

The app icon is `Resources/AppIcon.icns`, rendered from `Resources/AppIcon.svg`. After changing the artwork, rebuild it (needs Google Chrome):

```
scripts/make-icon.sh
```

## Warning

A closed MacBook that never sleeps can get hot, for example inside a bag. The built-in protection is a safety net, not a substitute for care. Turn the mode off when you are done.

## License

MIT License. © 2026 "Wo Development" SRL.

## Contact

wo5.appsdevelop@gmail.com
