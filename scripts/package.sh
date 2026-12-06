#!/bin/bash
# Builds the installer package dist/Darklid-<version>.pkg (no administrator rights needed).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

ID="com.wodevelopment.darklid"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$ROOT/Resources/Info.plist")"
OUT="$ROOT/dist/Darklid-$VERSION.pkg"

# 1. Build and test the app.
"$ROOT/scripts/build.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/root" "$WORK/scripts" "$WORK/packages" "$WORK/resources" "$WORK/raw"

# 2. Payload: the app only. Installed files are owned by root (pkgbuild --ownership recommended).
#    Installed into /Applications; the payload holds only the app, so /Applications itself is never touched.
ditto --noextattr --noqtn "$ROOT/build/Darklid.app" "$WORK/root/Darklid.app"
chmod -R go-w "$WORK/root"

# 3. Scripts.
cp "$ROOT/scripts/pkg/preinstall" "$ROOT/scripts/pkg/postinstall" "$WORK/scripts/"
chmod 755 "$WORK/scripts/preinstall" "$WORK/scripts/postinstall"

# 4. Component package. Not relocatable: Installer must always write to /Applications,
#    never "upgrade" a copy of the app found elsewhere on disk.
pkgbuild --analyze --root "$WORK/root" "$WORK/component.plist" >/dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$WORK/component.plist"
pkgbuild --root "$WORK/root" \
    --component-plist "$WORK/component.plist" \
    --scripts "$WORK/scripts" \
    --identifier "$ID" \
    --version "$VERSION" \
    --install-location /Applications \
    --ownership recommended \
    "$WORK/component.pkg" >/dev/null

# 5. Rebuild payload, scripts and bill of materials without AppleDouble (._*) entries.
#    macOS tags newly written files with a protected com.apple.provenance attribute that cannot be removed,
#    and pkgbuild would store it as ._ files inside the package.
cpio_gz() {
    (cd "$1" && find . | LC_ALL=C sort | cpio -o --format odc -R 0:0 2>/dev/null) | gzip -9 -n
}
xar -xf "$WORK/component.pkg" -C "$WORK/raw"
cpio_gz "$WORK/root" > "$WORK/raw/Payload"
cpio_gz "$WORK/scripts" > "$WORK/raw/Scripts"
# Bill of materials: pkgbuild's own list (root ownership) minus the ._ entries.
lsbom "$WORK/raw/Bom" | grep -v '/\._' > "$WORK/bom.txt"
rm -f "$WORK/raw/Bom"
mkbom -i "$WORK/bom.txt" "$WORK/raw/Bom"
FILES="$(cd "$WORK/root" && find . | wc -l | tr -d ' ')"
KBYTES="$(du -sk "$WORK/root" | awk '{ print $1 }')"
sed -i '' -E "s/numberOfFiles=\"[0-9]+\"/numberOfFiles=\"$FILES\"/; s/installKBytes=\"[0-9]+\"/installKBytes=\"$KBYTES\"/" "$WORK/raw/PackageInfo"
(cd "$WORK/raw" && xar --compression none -cf "$WORK/packages/Darklid.pkg" Bom PackageInfo Payload Scripts)
if gzip -dc "$WORK/raw/Payload" | cpio -t 2>/dev/null | grep -q '/\._'; then
    echo "Error: AppleDouble entries left in payload" >&2
    exit 1
fi

# 6. Installer screens.
cat > "$WORK/resources/welcome.html" <<'HTML_EOF'
<html><body style="font-family: -apple-system, sans-serif; font-size: 13px;">
<h3>Darklid</h3>
<p>A menu-bar switch that keeps your Mac awake with the lid closed (red screen icon) or returns it to normal sleep (empty screen icon).</p>
<p>This installer adds:</p>
<ul>
<li>the app in <b>/Applications</b>, started at login for every user account;</li>
<li>a sudo rule that lets any user run, without a password, exactly two commands:
<code>/usr/bin/pmset -a disablesleep 1</code> and <code>/usr/bin/pmset -a disablesleep 0</code>;</li>
<li>a startup service that returns the Mac to normal sleep at every boot.</li>
</ul>
<p>The mode turns itself off when the Mac overheats or the battery is at 15% or below.
Administrator credentials are requested once, for this installation only.</p>
<p>&copy; 2026 "Wo Development" SRL</p>
</body></html>
HTML_EOF

cat > "$WORK/distribution.xml" <<DIST_EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Darklid</title>
    <organization>com.wodevelopment</organization>
    <welcome file="welcome.html" mime-type="text/html"/>
    <options customize="never" require-scripts="true" hostArchitectures="arm64,x86_64"/>
    <domains enable_localSystem="true" enable_currentUserHome="false" enable_anywhere="false"/>
    <allowed-os-versions>
        <os-version min="13.0"/>
    </allowed-os-versions>
    <choices-outline>
        <line choice="default">
            <line choice="$ID"/>
        </line>
    </choices-outline>
    <choice id="default"/>
    <choice id="$ID" visible="false">
        <pkg-ref id="$ID"/>
    </choice>
    <pkg-ref id="$ID" version="$VERSION" onConclusion="none">Darklid.pkg</pkg-ref>
</installer-gui-script>
DIST_EOF

# 7. Product archive.
mkdir -p "$ROOT/dist"
rm -f "$OUT"
productbuild --distribution "$WORK/distribution.xml" \
    --resources "$WORK/resources" \
    --package-path "$WORK/packages" \
    "$OUT"

# 8. Checksums file for the release (verified by install.sh).
(cd "$ROOT/dist" && shasum -a 256 "$(basename "$OUT")" > SHA256SUMS)

echo "Package: $OUT"
