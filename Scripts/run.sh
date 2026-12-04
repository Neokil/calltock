#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP="$ROOT/.build/CallTock.app"
if [ ! -x "$APP/Contents/MacOS/CallTock" ]; then
    printf '%s\n' "CallTock.app is missing. Run 'make package' first." >&2
    exit 1
fi

# Avoid leaving an older menu bar instance visible after rebuilding.
if pgrep -x CallTock >/dev/null 2>&1; then
    printf '%s\n' "Stopping the existing CallTock instance..."
    pkill -x CallTock
    attempts=0
    while pgrep -x CallTock >/dev/null 2>&1; do
        attempts=$((attempts + 1))
        if [ "$attempts" -ge 20 ]; then
            printf '%s\n' "CallTock is still running; quit it before launching the new build." >&2
            exit 1
        fi
        sleep 0.1
    done
fi

if [ -f "$ROOT/.env" ]; then
    set -a
    . "$ROOT/.env"
    set +a
fi

open -na "$APP"
