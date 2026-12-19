#!/bin/bash
# Builds build/AgentQuotaBar.app (ad-hoc signed).
#   ./build.sh            build only
#   ./build.sh --install  also copy to ~/Applications and launch it
# "Open at login" is a switch in the app's Settings; it is off until you turn it on.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/AgentQuotaBar.app
swift build -c release --product AgentQuotaBar
swift build -c release --product MakeIcon
BIN=$(swift build -c release --show-bin-path)

rm -rf "$APP" build/AppIcon.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/AgentQuotaBar" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp -R Resources/Fonts "$APP/Contents/Resources/"

# Bundle icon: aluminium tile (Finder can't switch icons by appearance without Xcode's actool);
# the running app swaps to the graphite tile in dark mode.
"$BIN/MakeIcon" build/AppIcon.iconset light
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  DEST="$HOME/Applications/AgentQuotaBar.app"
  mkdir -p "$HOME/Applications"
  pkill -x AgentQuotaBar 2>/dev/null || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  open "$DEST"
  echo "Installed to $DEST and launched"
fi
