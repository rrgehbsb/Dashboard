#!/bin/zsh
# Build the apps and put them on the plugged-in iPhone (free Apple account: redo every 7 days).
# Your team ID goes in ios/.team (not committed).
# Usage: ./install.sh            just Tick
#        ./install.sh Tick Tape Tank
# A free account allows three of your own apps on a phone; the fourth is refused.
set -e
cd "$(dirname "$0")"
TEAM=$(cat .team 2>/dev/null || true)
[ -z "$TEAM" ] && { echo "Put your Apple team ID in ios/.team first."; exit 1; }
DEV=$(xcrun devicectl list devices 2>/dev/null | awk '/physical/ && /available|connected/ {for(i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) print $i}' | head -1)
[ -z "$DEV" ] && { echo "Plug in your iPhone (and unlock it), then try again."; exit 1; }
DD=/tmp/tick-build
[ $# -eq 0 ] && set -- Tick
for APP in "$@"; do
  case $APP in Tick|Tape|Tank) ;; *) echo "No app called $APP (Tick, Tape or Tank)."; exit 1;; esac
  if [ "$APP" = Tape ] && [ ! -d Vendor ]; then ./get-speech.sh; fi
  echo "Building $APP…"
  xcodebuild -project Tick.xcodeproj -scheme $APP -configuration Debug -destination "id=$DEV" -derivedDataPath $DD -allowProvisioningUpdates DEVELOPMENT_TEAM=$TEAM build -quiet
  xcrun devicectl device install app --device "$DEV" "$DD/Build/Products/Debug-iphoneos/$APP.app" >/dev/null
  echo "$APP is on your iPhone."
done
