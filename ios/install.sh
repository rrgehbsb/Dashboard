#!/bin/zsh
# Build Tick and put it on the plugged-in iPhone (free Apple account: redo every 7 days).
# Your team ID goes in ios/.team (not committed). Usage: ./install.sh
set -e
cd "$(dirname "$0")"
TEAM=$(cat .team 2>/dev/null || true)
[ -z "$TEAM" ] && { echo "Put your Apple team ID in ios/.team first."; exit 1; }
DEV=$(xcrun devicectl list devices 2>/dev/null | awk '/physical/ && /available|connected/ {for(i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) print $i}' | head -1)
[ -z "$DEV" ] && { echo "Plug in your iPhone (and unlock it), then try again."; exit 1; }
DD=/tmp/tick-build
xcodebuild -project Tick.xcodeproj -scheme Tick -configuration Debug -destination "id=$DEV" -derivedDataPath $DD -allowProvisioningUpdates DEVELOPMENT_TEAM=$TEAM build -quiet
xcrun devicectl device install app --device "$DEV" $DD/Build/Products/Debug-iphoneos/Tick.app >/dev/null
xcrun devicectl device process launch --device "$DEV" io.github.rrgehbsb.tick >/dev/null
echo "Tick is on your iPhone."
