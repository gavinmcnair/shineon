#!/bin/sh
# Builds Shine.app, installs it and starts it. INSTALL_DIR overrides /Applications;
# NO_OPEN=1 skips quitting and starting the app. OPEN_AT_LOGIN=1 also registers it
# to start at login.
set -eu
cd "$(dirname "$0")/.."
dest="${INSTALL_DIR:-/Applications}/Shine.app"

# Only ever replace our own app.
if [ -e "$dest" ]; then
    id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$dest/Contents/Info.plist" 2>/dev/null || true)
    if [ "$id" != "local.shineon.menu" ]; then
        echo "$dest exists and is a different app; not touching it" >&2
        exit 1
    fi
fi

./scripts/make-signing-identity.sh
./scripts/build-app.sh
[ -n "${NO_OPEN:-}" ] || pkill -x ShineMenu || true
rm -rf "$dest"
ditto build/Shine.app "$dest"
echo "Installed $dest"
if [ -z "${NO_OPEN:-}" ]; then
    # Only one copy should exist to be launched.
    rm -rf build/Shine.app
    if [ -n "${OPEN_AT_LOGIN:-}" ]; then
        open "$dest" --args --open-at-login
    else
        open "$dest"
    fi
fi
