#!/bin/bash
# Builds build/Switchboard.app. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Switchboard"

APP="build/Switchboard.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/Switchboard"
cp Support/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"   # ad-hoc signature for local use
echo "Built $APP ($(du -sh "$APP" | cut -f1))"

if [[ "${1:-}" == "--install" ]]; then
    osascript -e 'quit app "Switchboard"' 2>/dev/null || true
    rm -rf /Applications/Switchboard.app
    cp -R "$APP" /Applications/
    echo "Installed /Applications/Switchboard.app"
    open /Applications/Switchboard.app
fi
