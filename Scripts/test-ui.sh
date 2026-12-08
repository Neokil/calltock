#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
RESULT_BUNDLE="$ROOT/.build/CallTockUITests.xcresult"
rm -rf "$RESULT_BUNDLE"
xcodebuild test \
    -project CallTock.xcodeproj \
    -scheme CallTock \
    -destination 'platform=macOS' \
    -derivedDataPath "$ROOT/.build/xcode" \
    -resultBundlePath "$RESULT_BUNDLE" \
    CODE_SIGN_IDENTITY=-
