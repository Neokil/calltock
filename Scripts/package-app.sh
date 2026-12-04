#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
swift build --product CallTock
APP="$ROOT/.build/CallTock.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/.build/debug/CallTock" "$APP/Contents/MacOS/CallTock"
cp "$ROOT/Packaging/Info.plist" "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"
printf '%s\n' "$APP"
