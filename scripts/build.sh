#!/bin/bash
# Builds build/Off Screen Switcher.app (no administrator rights needed).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP="$ROOT/build/Off Screen Switcher.app"
EXE="OffScreenSwitcher"

# 1. Unit tests: the build stops on failure.
"$ROOT/scripts/test.sh"

# 2. Bundle layout.
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# 3. Compile Core + App.
swiftc -O -swift-version 5 -target arm64-apple-macos13.0 \
    -framework AppKit -framework IOKit \
    "$ROOT"/Sources/Core/*.swift "$ROOT"/Sources/App/*.swift \
    -o "$APP/Contents/MacOS/$EXE"

# 4. Info.plist, app icon and the bundled uninstaller.
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/scripts/uninstall.sh" "$APP/Contents/Resources/uninstall.sh"
chmod 755 "$APP/Contents/Resources/uninstall.sh"

# 5. Ad-hoc signature and verification.
xattr -cr "$APP"
codesign --force --sign - --options runtime "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "Built: $APP"
