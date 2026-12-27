#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="AeroShot CRE for Mac.app"
BIN="$APP/Contents/MacOS/AeroShot"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> 编译 Swift"
swiftc -O -parse-as-library \
    Settings.swift Capture.swift L10n.swift main.swift \
    -o "$BIN"

echo "==> 拷贝资源"
cp Info.plist "$APP/Contents/Info.plist"
if [ -f AppIcon.icns ]; then cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi
if [ -f menubar.png ]; then cp menubar.png "$APP/Contents/Resources/menubar.png"; fi
if [ -f menubar@2x.png ]; then cp menubar@2x.png "$APP/Contents/Resources/menubar@2x.png"; fi

echo "==> 签名"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "==> 大小"
du -sh "$APP"
echo "构建完成: $APP"
