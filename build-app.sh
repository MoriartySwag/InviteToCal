#!/bin/bash
# Builds build/InviteToCal.app. Everything stays inside this folder.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="build/InviteToCal.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/InviteToCal "$APP/Contents/MacOS/InviteToCal"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"
