#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP="$ROOT/.build/CallTock.app"
if [ ! -x "$APP/Contents/MacOS/CallTock" ]; then
    printf '%s\n' "CallTock.app is missing. Run 'make package' first." >&2
    exit 1
fi
open -na "$APP"
