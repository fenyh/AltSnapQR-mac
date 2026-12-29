#!/bin/sh
set -eu
cd "$(dirname "$0")"
app=AltSnapQR.app
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
mkdir -p "$bin" "$res/quirc"
cp Info.plist "$app/Contents/"
cp AltSnapQR.icns LICENSE "$res/"
cp quirc/LICENSE "$res/quirc/"
clang -Os -Wall -mmacosx-version-min=12.0 watch.c -framework CoreGraphics -framework Carbon -framework CoreFoundation -o "$bin/AltSnapQR-watch"
clang -Os -Wall -mmacosx-version-min=12.0 -fobjc-arc -Iquirc main.m quirc/*.c -framework Cocoa -framework ImageIO -framework CoreGraphics -framework Carbon -o "$bin/AltSnapQR"
strip -x "$bin/AltSnapQR" "$bin/AltSnapQR-watch"
codesign --force --sign - "$bin/AltSnapQR-watch"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --norsrc --noextattr --keepParent "$app" "AltSnapQR-mac-$(uname -m).zip"
