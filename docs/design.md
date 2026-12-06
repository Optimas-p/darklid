# Darklid: design

Author: "Wo Development" SRL (wo5.appsdevelop@gmail.com). Date: 2026-12-06.

## Purpose

A macOS menu bar switcher. Red: the Mac stays awake with the lid closed (`pmset -a disablesleep 1`). Grey: normal sleep (`disablesleep 0`). It is meant for use without an external display or dock, with no repeated password prompts, starting automatically, and working for every user account on the Mac.

## Constraints

- Apple silicon or Intel (universal binary), macOS 13 or later.
- Built with Swift and the Xcode Command Line Tools only (no Xcode project). The app is ad-hoc signed; there is no Developer ID certificate, so the installer package is not notarized.
- Users are often on a standard (non-admin) account. Administrator rights are available only through a one-time password prompt at install time.

## Approaches considered

- **A. One-time sudo rule at install (chosen).** The administrator password is entered once, during installation.
- B. Privileged helper through SMAppService: needs Xcode and a paid Apple Developer account. Deferred.
- C. No privileges (`caffeinate` / IOPMAssertion): does not keep a Mac awake with the lid closed and no external display. Rejected.

## How it works

1. **The app** `Darklid.app` (Swift and AppKit, built with `swiftc`) lives in `/Applications`, owned by root:wheel so users cannot replace it. It has no Dock icon and runs in any account, including a standard one.
   - Left click toggles the mode. Right click (or Control-click) opens a menu: current state, reason for the last automatic turn-off, "About Darklid", "Quit Darklid".
   - Icon ("second screen", drawn in code): red screen = awake with the lid closed; empty screen, template image (follows the menu bar theme) = normal sleep; three yellow dots = state unknown.
   - **The icon reflects only the real system state.** The app never stores the mode. The state is read from `pmset -g` (`SleepDisabled`) every 2 s, right after every switch, and when the menu opens. Unknown (unreadable or unparseable output) is never shown as "off".
   - A switch counts as successful only if a re-read shows the wanted value. Otherwise the icon stays as it was and the menu shows an error.
   - Several accounts at once: each logged-in user runs their own instance, and all of them show the same system state.
   - Switching runs `sudo -n /usr/bin/pmset -a disablesleep 1|0` (no password prompt; `-n` keeps sudo from hanging).
2. **Overheat and low-battery protection**, evaluated on thermal-state change notifications and on every state refresh (every 2 s):
   - macOS thermal state `serious` or `critical`: turn the mode off;
   - running on battery at 15% or lower: turn the mode off;
   - under these conditions turning the mode on is refused, and the menu shows the reason.
3. **Normal sleep restored at shutdown and startup:**
   - a boot LaunchDaemon (root) runs `/usr/bin/pmset -a disablesleep 0` at every system start;
   - the app also restores `disablesleep 0` on quit, logout, shutdown and restart;
   - after a crash the app is restarted automatically (LaunchAgent `KeepAlive`), so protection does not silently disappear.
4. **Display off with the lid closed:** with the mode on, a closed lid (IOPMrootDomain `AppleClamshellState`, read on every 2 s refresh) turns the display off with `/usr/bin/pmset displaysleepnow`, which needs no privileges. Done once when the lid closes, then every 60 s while it stays closed. Menu option "Turn Off Display When Lid Is Closed", stored per user in UserDefaults, on by default.
5. **Autostart:** a shared LaunchAgent in `/Library/LaunchAgents` (root:wheel, 0644) starts the app at login of every user account.

## Security

- The sudoers rule `/etc/sudoers.d/wodevelopment-darklid` (root:wheel, 0440, validated with `visudo -cf` before it is installed) lets any user (`ALL`) run, without a password, exactly two commands with exact arguments: `/usr/bin/pmset -a disablesleep 1` and `/usr/bin/pmset -a disablesleep 0`. Nothing else, no `*` wildcards.
- The LaunchDaemon (root:wheel, 0644) only calls the system `/usr/bin/pmset` and references no file that a user can modify.
- The app stores no passwords and never starts a shell (`Process` with an explicit executable and argument list).
- Network: only the update check, a read-only HTTPS GET to the GitHub "latest release" API (ephemeral session, no cookies, no personal data), at most once a day and on demand; can be turned off in the menu. The app never downloads or runs code: it shows the install command and the release page, and the user installs.
- Worst case if any user account is compromised: the Mac stays awake until the next reboot. There is no privilege escalation.
- All installed files are owned by root and are not writable by users.

## Installation and removal

- **Install:** the app is installed by a macOS installer package, `Darklid-<version>.pkg`, built by `scripts/package.sh` into `dist/`. The package copies the app to `/Applications`. The install logic lives in the package `postinstall` script, which runs as root and:
  - sets root ownership and removes user write access on the app bundle, and verifies its signature;
  - writes the sudoers rule, validates it with `visudo`, and removes it again if the full sudo configuration fails validation;
  - installs and loads the boot-reset LaunchDaemon;
  - installs the login LaunchAgent and starts the app for the user at the screen (other users get it at their next login).

  A `preinstall` script stops running instances first, so an upgrade replaces the app cleanly. On a standard account, Installer asks for an administrator name and password once.
- **Uninstall:** the uninstaller ships inside the app at `Contents/Resources/uninstall.sh`. Run as root (`sudo`), it restores `disablesleep 0`, stops the app and the services, and removes the sudoers rule, the LaunchDaemon, the LaunchAgent and the app.
- **Build from source:** `scripts/build.sh` runs the tests and builds the app into `build/`.

## Out of scope

External display or dock scenarios, notifications, a configurable threshold, Developer ID signing and notarization.
