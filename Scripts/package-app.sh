#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
APP="$ROOT/.build/CallTock.app"
CONFIGURATION="${1:-debug}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/.build/$CONFIGURATION/CallTock" "$APP/Contents/MacOS/CallTock"
cp "$ROOT/Packaging/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/.build/CallTock.icns" "$APP/Contents/Resources/CallTock.icns"
plutil -lint "$APP/Contents/Info.plist"
printf '%s\n' "$APP"
