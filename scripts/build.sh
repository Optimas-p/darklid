#!/bin/bash
# Builds build/Darklid.app (no administrator rights needed).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP="$ROOT/build/Darklid.app"
EXE="Darklid"

# 1. Unit tests: the build stops on failure.
"$ROOT/scripts/test.sh"

# 2. Bundle layout.
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# 3. Compile Core + App for Apple silicon and Intel, then join into one universal binary.
OBJ="$ROOT/build/obj"
mkdir -p "$OBJ"
for arch in arm64 x86_64; do
    swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" \
        -framework AppKit -framework IOKit \
        "$ROOT"/Sources/Core/*.swift "$ROOT"/Sources/App/*.swift \
        -o "$OBJ/$EXE-$arch"
done
lipo -create "$OBJ/$EXE-arm64" "$OBJ/$EXE-x86_64" -output "$APP/Contents/MacOS/$EXE"
lipo "$APP/Contents/MacOS/$EXE" -verify_arch arm64 x86_64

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
