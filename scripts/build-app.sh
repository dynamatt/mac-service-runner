#!/bin/bash
# Builds build/Switchboard.app.
#   --universal   build for Apple silicon and Intel (needs Xcode, not just the Command Line Tools)
#   --install     copy the app to /Applications and open it
# Set VERSION=1.2.3 to stamp the version into Info.plist.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS=()
INSTALL=false
for arg in "$@"; do
    case "$arg" in
        --universal) ARCH_FLAGS=(--arch arm64 --arch x86_64) ;;
        --install) INSTALL=true ;;
        *) echo "Unknown option: $arg" >&2; exit 2 ;;
    esac
done

swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)/Switchboard"

APP="build/Switchboard.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Switchboard"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
if [[ -n "${VERSION:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" \
                            -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
fi
codesign --force --sign - "$APP"   # ad-hoc signature; Apple silicon refuses to run unsigned code
echo "Built $APP ($(du -sh "$APP" | cut -f1), $(lipo -archs "$APP/Contents/MacOS/Switchboard"))"

if $INSTALL; then
    osascript -e 'quit app "Switchboard"' 2>/dev/null || true
    rm -rf /Applications/Switchboard.app
    cp -R "$APP" /Applications/
    echo "Installed /Applications/Switchboard.app"
    open /Applications/Switchboard.app
fi
