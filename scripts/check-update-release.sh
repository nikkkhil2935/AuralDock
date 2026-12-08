#!/usr/bin/env bash
# Inspect a future distribution artifact; never builds, signs, installs, or publishes.
set -euo pipefail
[[ $# -eq 2 ]] || { echo "Usage: bash scripts/check-update-release.sh <AuralDock.app> <notarized.dmg>" >&2; exit 2; }
app="$1"
dmg="$2"
plist="$app/Contents/Info.plist"
[[ -d "$app" && -f "$plist" && -f "$dmg" ]]
readkey() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist"; }
[[ "$(readkey CFBundleIdentifier)" == com.auraldock.app ]]
[[ "$(readkey SUFeedURL)" == "https://github.com/nikkkhil2935/AuralDock/releases/download/updates/appcast.xml" ]]
[[ "$(readkey SURequireSignedFeed)" == true && "$(readkey SUVerifyUpdateBeforeExtraction)" == true ]]
[[ "$(readkey SUSignedFeedFailureExpirationInterval)" == 0 ]]
[[ "$(readkey SUAllowsAutomaticUpdates)" == false && "$(readkey SUEnableAutomaticChecks)" == false ]]
[[ "$(readkey SUEnableSystemProfiling)" == false ]]
key="$(readkey SUPublicEDKey)"
[[ "$key" =~ ^[A-Za-z0-9+/]{43}=$ && "$key" != AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA= ]]
[[ "$(printf '%s' "$key" | /usr/bin/base64 -D | /usr/bin/wc -c | tr -d ' ')" == 32 ]]
[[ "$(readkey CFBundleVersion)" =~ ^[1-9][0-9]*$ ]]
[[ -d "$app/Contents/Frameworks/Sparkle.framework" ]]
/usr/bin/codesign --verify --deep --strict --verbose=2 -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and identifier "com.auraldock.app"' "$app"
/usr/bin/codesign --verify --strict --verbose=2 "$dmg"
/usr/sbin/spctl --assess --type execute --verbose=2 "$app"
/usr/sbin/spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
xcrun stapler validate "$dmg"
/usr/bin/lipo -verify_arch arm64 "$app/Contents/MacOS/AuralDock"
echo "Artifact preflight passed. Still verify mounted DMG matches the app, feed/archive signatures, version monotonicity and native update tests before publication."
