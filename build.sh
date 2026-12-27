#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="AeroShot CRE for Mac.app"
BIN="$APP/Contents/MacOS/AeroShot"
FW="$APP/Contents/Frameworks"
BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$FW"

echo "==> 编译 Swift（arm64 macOS 11+ / x86_64 macOS 10.13+）"
swiftc -O -parse-as-library \
    -target arm64-apple-macos11.0 \
    Settings.swift Capture.swift L10n.swift main.swift \
    -o "$BUILD/AeroShot-arm64"
swiftc -O -parse-as-library \
    -target x86_64-apple-macos10.13 \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    Settings.swift Capture.swift L10n.swift main.swift \
    -o "$BUILD/AeroShot-x86_64"

lipo -create "$BUILD/AeroShot-arm64" "$BUILD/AeroShot-x86_64" -output "$BIN"

echo "==> 内嵌 Swift 运行库（macOS 10.13–10.14.3 需要）"
STDLIB_TOOL="$(command -v swift-stdlib-tool 2>/dev/null || true)"
if [ -z "$STDLIB_TOOL" ]; then
    STDLIB_TOOL="/Library/Developer/CommandLineTools/usr/bin/swift-stdlib-tool"
fi
"$STDLIB_TOOL" --copy \
    --scan-executable "$BUILD/AeroShot-x86_64" \
    --destination "$FW" \
    --platform macosx >/dev/null

echo "==> 拷贝资源"
cp Info.plist "$APP/Contents/Info.plist"
if [ -f AppIcon.icns ]; then cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi
if [ -f menubar.png ]; then cp menubar.png "$APP/Contents/Resources/menubar.png"; fi
if [ -f menubar@2x.png ]; then cp menubar@2x.png "$APP/Contents/Resources/menubar@2x.png"; fi

echo "==> 签名"
for lib in "$FW"/*.dylib; do
    codesign --force --sign - "$lib" >/dev/null 2>&1 || true
done
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "==> 大小"
du -sh "$APP"
echo "构建完成: $APP"
