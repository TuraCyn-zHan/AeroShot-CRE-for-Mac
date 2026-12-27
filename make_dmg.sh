#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
OUT="${1:-$(pwd)/AeroShot CRE for Mac.dmg}"
STAGE="$(mktemp -d)"
mkdir -p "$STAGE"
cp -R "AeroShot CRE for Mac.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$OUT"
hdiutil create -volname "AeroShot CRE for Mac" -srcfolder "$STAGE" -ov -format UDZO "$OUT" >/dev/null
rm -rf "$STAGE"
echo "DMG 已生成: $OUT"
ls -la "$OUT"
