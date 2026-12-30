#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "==> 编译 Release 版本…"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
APP="$ROOT/build/StandUpBuddy.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Sounds"
cp "$BIN_DIR/StandUpBuddy" "$APP/Contents/MacOS/StandUpBuddy"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/Resources/Sounds/"*.wav "$APP/Contents/Resources/Sounds/"
printf 'APPL????' > "$APP/Contents/PkgInfo"

SIGN_ID="${SIGN_ID:--}"
codesign --force --sign "$SIGN_ID" --identifier com.jiawei.standupbuddy --timestamp=none "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "Built $APP"
