#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP=$("$ROOT/Scripts/package-app.sh" | tail -n 1)
open -na "$APP"
