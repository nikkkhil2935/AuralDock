#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/AuralDock.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"

swift build --package-path "$ROOT_DIR" -c release --arch arm64 --product AuralDock
BIN_PATH="$(swift build --package-path "$ROOT_DIR" -c release --arch arm64 --show-bin-path)/AuralDock"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"
cp "$BIN_PATH" "$MACOS_DIR/AuralDock"
cp "$ROOT_DIR/docs/AuralDock-Info.plist" "$CONTENTS_DIR/Info.plist"

if command -v codesign >/dev/null 2>&1; then
    IDENTITY="${AURALDOCK_CODESIGN_IDENTITY:--}"
    codesign --force --options runtime --entitlements "$ROOT_DIR/docs/AuralDock.entitlements" --sign "$IDENTITY" "$APP_DIR"
fi

echo "Built $APP_DIR"
