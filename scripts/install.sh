#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
DERIVED="$(mktemp -d)"
APP="Plan UBB.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

echo "Building..."
xcodebuild -project "$ROOT/PlanUBB.xcodeproj" -scheme PlanUBB -configuration Release \
  -derivedDataPath "$DERIVED" build -quiet

echo "Installing to /Applications..."
pkill -f "$APP/Contents/MacOS" || true
pkill -f "PlanWidget.appex/Contents/MacOS/PlanWidget" || true
rm -rf "/Applications/$APP"
cp -R "$DERIVED/Build/Products/Release/$APP" /Applications/
"$LSREGISTER" -u "$DERIVED/Build/Products/Release/$APP" || true
rm -rf "$DERIVED"
"$LSREGISTER" -f -R "/Applications/$APP"

echo "Reloading widgets..."
killall chronod 2>/dev/null || true
sleep 2
open "/Applications/$APP"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "/Applications/$APP/Contents/Info.plist")
echo "Installed Plan UBB $VERSION"
