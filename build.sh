#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="$PWD/build/Kanirtgec.app"
CACHE="${KANIRTGEC_SCRATCH:-$PWD/.build}"
ICON="$CACHE/Kanirtgec.iconset"
mkdir -p "$CACHE/modules" "$ICON" "$APP/Contents/MacOS" "$APP/Contents/Resources/tr.lproj"
export CLANG_MODULE_CACHE_PATH="$CACHE/modules"
export SWIFT_MODULECACHE_PATH="$CACHE/modules"
args=(--scratch-path "$CACHE" -c release --arch arm64)
if ! swift build "${args[@]}" >"$CACHE/build.log" 2>&1; then
  grep -i 'error:' "$CACHE/build.log" >&2 || tail -15 "$CACHE/build.log" >&2
  exit 1
fi
BIN="$(swift build "${args[@]}" --show-bin-path)"
swift Scripts/Icon.swift "$ICON"
iconutil -c icns "$ICON" -o "$APP/Contents/Resources/Kanirtgec.icns"
cp Info.plist "$APP/Contents/"
install -m 755 "$BIN/Kanirtgec" "$APP/Contents/MacOS/Kanirtgec"
identity="$(security find-identity -v -p codesigning | awk '/[0-9]+\) [[:xdigit:]]+/ && !found {print $2; found=1}')"
if [[ -z "$identity" ]]; then
  identity="-"
  echo "Ad-hoc imza kullanıldı. Her derlemede Tam Disk Erişimi’ni yeniden vermeniz gerekebilir." >&2
fi
codesign --force --sign "$identity" --entitlements Scripts/AppleEvents.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "$APP"
