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

# CI builds get a monotonically increasing bundle build number.
if [[ -n "${GITHUB_RUN_NUMBER:-}" ]]; then
    [[ "$GITHUB_RUN_NUMBER" =~ ^[0-9]+$ ]]
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((GITHUB_RUN_NUMBER + 3))" "$CONTENTS_DIR/Info.plist"
fi

identity="${AURALDOCK_CODESIGN_IDENTITY:--}"
timestamp=()
if [[ "$identity" == "Developer ID Application: "* ]]; then
    timestamp=(--timestamp)
fi
codesign --force --options runtime ${timestamp[@]+"${timestamp[@]}"} \
    --entitlements "$ROOT_DIR/docs/AuralDock.entitlements" --sign "$identity" "$APP_DIR"

echo "Built $APP_DIR"
