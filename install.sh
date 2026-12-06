#!/bin/bash
# Darklid one-line installer:
#   curl -fsSL https://raw.githubusercontent.com/Optimas-p/darklid/main/install.sh | bash
# Downloads the installer package of the latest release (or DARKLID_VERSION) from GitHub,
# checks it against the release's SHA256SUMS file and installs it with macOS `installer`.
# Asks for an administrator password once. On a standard account it asks for an administrator's name.
# DARKLID_DRY_RUN=1 downloads and verifies the package without installing it.
# The whole script is wrapped in main() so that a partially downloaded script never runs.
set -euo pipefail

main() {
    local repo="Optimas-p/darklid"
    local version="${DARKLID_VERSION:-}"

    say() { printf '%s\n' "$*"; }
    die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

    [ "$(uname -s)" = "Darwin" ] || die "Darklid runs on macOS only."
    local major
    major="$(sw_vers -productVersion | cut -d. -f1)"
    [ "$major" -ge 13 ] 2>/dev/null || die "Darklid needs macOS 13 or later."

    if [ -z "$version" ]; then
        version="$(curl -fsSL --proto '=https' --tlsv1.2 "https://api.github.com/repos/$repo/releases/latest" \
            | sed -n 's/.*"tag_name": *"v\{0,1\}\([^"]*\)".*/\1/p' | head -1)"
    fi
    printf '%s' "$version" | grep -Eq '^[0-9]+(\.[0-9]+)*$' || die "could not determine the Darklid version."

    local name="Darklid-$version.pkg"
    local base="https://github.com/$repo/releases/download/v$version"
    # Global (not local): the EXIT trap runs after main() has returned.
    tmp="$(mktemp -d)"
    trap 'rm -rf "${tmp:-}"' EXIT

    say "Downloading Darklid $version..."
    curl -fsSL --proto '=https' --tlsv1.2 -o "$tmp/$name" "$base/$name"
    curl -fsSL --proto '=https' --tlsv1.2 -o "$tmp/SHA256SUMS" "$base/SHA256SUMS"

    say "Checking the download..."
    grep -q "  $name\$" "$tmp/SHA256SUMS" || die "SHA256SUMS does not list $name."
    (cd "$tmp" && grep "  $name\$" SHA256SUMS | shasum -a 256 -c -) >/dev/null \
        || die "checksum mismatch: the download is damaged or was changed. Nothing was installed."
    say "Checksum OK."

    if [ "${DARKLID_DRY_RUN:-0}" = "1" ]; then
        say "Dry run: $name downloaded and verified; not installed."
        return 0
    fi

    say "Installing (you will be asked for an administrator password)..."
    if id -Gn | tr ' ' '\n' | grep -qx admin; then
        sudo /usr/sbin/installer -pkg "$tmp/$name" -target /
    else
        local admin=""
        say "This account is not an administrator."
        printf 'Short name of an administrator account: '
        read -r admin < /dev/tty
        printf '%s' "$admin" | grep -Eq '^[A-Za-z0-9._-]+$' || die "invalid account name."
        say "Enter the password of '$admin' (asked twice: for su and for sudo)."
        su "$admin" -c "sudo /usr/sbin/installer -pkg '$tmp/$name' -target /" < /dev/tty
    fi

    if [ -x "/Applications/Darklid.app/Contents/MacOS/Darklid" ]; then
        say "Darklid $version is installed. Look for the monitor icon in the menu bar."
    else
        die "the installer finished, but /Applications/Darklid.app was not found."
    fi
}

main "$@"
