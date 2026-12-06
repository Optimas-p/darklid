#!/bin/sh
# Darklid uninstaller (run as root).
# Ships inside the app: /Applications/Darklid.app/Contents/Resources/uninstall.sh
set -eu
umask 022
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH

if [ "$(id -u)" -ne 0 ]; then
    echo "Error: administrator rights required. Run:" >&2
    echo "sudo \"/Applications/Darklid.app/Contents/Resources/uninstall.sh\"" >&2
    exit 1
fi

APP="/Applications/Darklid.app"
SUDOERS="/etc/sudoers.d/wodevelopment-darklid"
DAEMON_LABEL="com.wodevelopment.darklid.bootreset"
AGENT_LABEL="com.wodevelopment.darklid"
DAEMON_PLIST="/Library/LaunchDaemons/$DAEMON_LABEL.plist"
AGENT_PLIST="/Library/LaunchAgents/$AGENT_LABEL.plist"
PKG_ID="com.wodevelopment.darklid"

reset_sleep() {
    /usr/bin/pmset -a disablesleep 0 || echo "Warning: 'pmset -a disablesleep 0' failed; check the state manually."
}

# 1. Return to normal sleep.
reset_sleep

# 2. Stop the app in every session and the boot daemon.
dscl . -list /Users UniqueID 2>/dev/null | awk '{ print $NF }' | while read -r uid; do
    case "$uid" in
        ''|*[!0-9]*) continue ;;
    esac
    if [ "$uid" -ge 500 ] && launchctl print "gui/$uid/$AGENT_LABEL" >/dev/null 2>&1; then
        launchctl bootout "gui/$uid/$AGENT_LABEL" >/dev/null 2>&1 || true
    fi
done
launchctl bootout "system/$DAEMON_LABEL" >/dev/null 2>&1 || true

# 3. Remove installed files and the package receipt.
rm -f "$AGENT_PLIST" "$DAEMON_PLIST" "$SUDOERS"
rm -rf "$APP"
pkgutil --forget "$PKG_ID" >/dev/null 2>&1 || true

# Leftovers of the previous product name, Off Screen Switcher (versions 1.0-1.2), if any.
launchctl bootout "system/com.wodevelopment.offscreenswitcher.bootreset" >/dev/null 2>&1 || true
rm -f "/Library/LaunchDaemons/com.wodevelopment.offscreenswitcher.bootreset.plist" \
      "/Library/LaunchAgents/com.wodevelopment.offscreenswitcher.plist" \
      "/etc/sudoers.d/wodevelopment-offscreenswitcher"
rm -rf "/Applications/Off Screen Switcher.app"
pkgutil --forget "com.wodevelopment.offscreenswitcher" >/dev/null 2>&1 || true

# 4. Reset once more in case the app changed anything while quitting.
reset_sleep

cat <<SUMMARY_EOF

Darklid has been removed.
  Removed: $APP
           $SUDOERS
           $DAEMON_PLIST
           $AGENT_PLIST
  Sleep:   normal (disablesleep 0)

Check the state:
  pmset -g | grep SleepDisabled
SUMMARY_EOF
