<p align="center"><img src="docs/images/icon.png" width="128" height="128" alt="Darklid icon"></p>

# Darklid

A macOS menu bar app that keeps your MacBook awake with the lid closed, with the display dark behind the lid, and puts it back to normal sleep with one click. It wraps `pmset -a disablesleep` in a simple toggle, turns the built-in display off while the lid is closed, adds thermal and low-battery protection, and works for every user account on the Mac, including standard (non-admin) ones, after a one-time installation.

Formerly **Off Screen Switcher** (versions 1.0–1.2). Installing Darklid removes the old app automatically.

Website: [https://optimas-p.github.io/darklid/](https://optimas-p.github.io/darklid/)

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
  - **About Darklid**, **Report a Problem by Email…**, **Report a Problem on GitHub…** (both prefill a short diagnostics report with the app, macOS and Mac model versions, the mode, power, temperature and the last notice; no user name, host name or serial number), **Visit Website**, and **Quit Darklid**.
- **Display off with the lid closed.** While the mode is on and the lid is closed, the app turns the built-in display off (`pmset displaysleepnow`, no admin rights needed), so the screen does not stay lit behind the lid, wasting battery and adding heat. The request is repeated every 60 seconds while the lid stays closed. You can switch this off in the menu: "Turn Off Display When Lid Is Closed" (on by default, per user).
- **Protection.** The mode turns itself off, and refuses to turn on, when the thermal state is serious or critical, or when the Mac is running on battery at 15% or lower.
- **Returns to normal sleep** when you quit the app, log out, shut down or restart, and at every boot (through a LaunchDaemon).
- **Works for every user account**, including non-admin accounts. Each logged-in user gets their own menu bar icon, and all of them show the same system state.

## Requirements

- macOS 13 or later
- Apple silicon or Intel (universal app)
- An administrator password, once, at install time

## Install

### Option 1: one command in Terminal (recommended)

```
curl -fsSL https://raw.githubusercontent.com/Optimas-p/darklid/main/install.sh | bash
```

The script downloads the package of the latest release from GitHub, checks it against the release's `SHA256SUMS` file and installs it with the macOS `installer` tool. There is no "unidentified developer" prompt this way. It asks for an administrator password once; on a standard (non-admin) account it finds the administrator account by itself (and asks which one only if the Mac has several) and asks for that account's password. You can read the script before running it: [install.sh](install.sh).

### Option 2: installer package

1. Download `Darklid-<version>.pkg` from the [latest release](https://github.com/Optimas-p/darklid/releases/latest).
2. Double-click the package and follow the installer.
3. The package is not notarized. If macOS blocks it, open System Settings → Privacy & Security and click "Open Anyway" next to the package.
4. On a standard (non-admin) account, the installer asks for an administrator name and password once.

To check a download by hand, compare `shasum -a 256 Darklid-<version>.pkg` with the `SHA256SUMS` file of the same release.

The icon appears in the menu bar right after installation and at every login.

## Usage

- Click the icon to turn lid-closed mode on or off.
- Right-click (or Control-click) the icon for the menu: state and details, the "Turn Off Display When Lid Is Closed" option, Check State Now, Check for Updates (and the "Check for Updates Automatically" option), Questions & Answers, About, Report a Problem (by email or on GitHub), Visit Website and Quit.
- When a newer version is out, an "Update Available" item appears at the top of the menu with the install command.
- Red means the Mac will not sleep when you close the lid. Turn it off when you are done.

## Security model

The installer adds one sudo rule, `/etc/sudoers.d/wodevelopment-darklid`. It lets every user run, without a password, exactly two commands and nothing else (no wildcards):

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
- The app's only network request is the update check: a read-only HTTPS request to `api.github.com` for the latest version number, at most once a day and when you choose "Check for Updates…". It sends no personal data, and it never downloads or installs anything by itself. Untick "Check for Updates Automatically" to turn the daily check off.
- The app stores no passwords and never invokes a shell. It runs fixed commands with explicit argument lists.

## Installed files

- `/Applications/Darklid.app`
- `/etc/sudoers.d/wodevelopment-darklid`
- `/Library/LaunchDaemons/com.wodevelopment.darklid.bootreset.plist`
- `/Library/LaunchAgents/com.wodevelopment.darklid.plist`

## Uninstall

The uninstaller ships inside the app. It returns the Mac to normal sleep, stops the app and the services, and removes every installed file.

From an administrator account, in Terminal:

```
sudo "/Applications/Darklid.app/Contents/Resources/uninstall.sh"
```

From a standard account, in Terminal:

```
su ADMIN -c "sudo '/Applications/Darklid.app/Contents/Resources/uninstall.sh'"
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
