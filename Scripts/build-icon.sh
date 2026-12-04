#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BUILD="$ROOT/.build"
ICONSET="$BUILD/CallTock.iconset"
SOURCE="$BUILD/CallTock-AppIcon.png"

mkdir -p "$BUILD"
sips -s format png "$ROOT/Assets/CallTock-AppIcon.svg" --out "$SOURCE" >/dev/null
rm -rf "$ICONSET"
mkdir -p "$ICONSET"

make_icon() {
    filename=$1
    size=$2
    sips -z "$size" "$size" "$SOURCE" --out "$ICONSET/$filename" >/dev/null
}

make_icon icon_16x16.png 16
make_icon icon_16x16@2x.png 32
make_icon icon_32x32.png 32
make_icon icon_32x32@2x.png 64
make_icon icon_128x128.png 128
make_icon icon_128x128@2x.png 256
make_icon icon_256x256.png 256
make_icon icon_256x256@2x.png 512
make_icon icon_512x512.png 512
make_icon icon_512x512@2x.png 1024

iconutil -c icns "$ICONSET" -o "$BUILD/CallTock.icns"
