#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

case "${1:---development}" in
    --development)
        image_name=AuralDock-macOS-arm64.dmg
        ;;
    --distribution)
        image_name=AuralDock-macOS-arm64-release.dmg
        if [[ "${AURALDOCK_CODESIGN_IDENTITY:-}" != "Developer ID Application: "* ||
              -z "${AURALDOCK_NOTARY_PROFILE:-}" ]]; then
            echo "Distribution needs a Developer ID Application identity and an Apple notary keychain profile." >&2
            exit 2
        fi
        ;;
    *)
        echo "Usage: bash scripts/package-app.sh [--development | --distribution]" >&2
        exit 2
        ;;
esac

bash scripts/build-app.sh
app=build/AuralDock.app
binary="$app/Contents/MacOS/AuralDock"
codesign --verify --strict --verbose=2 "$app"
lipo -verify_arch arm64 "$binary"
bundle_minimum="$(/usr/libexec/PlistBuddy -c 'Print LSMinimumSystemVersion' "$app/Contents/Info.plist")"
binary_minimum="$(xcrun vtool -show-build "$binary" | awk '$1 == "minos" {print $2}')"
if [[ "$bundle_minimum" != "14.2" || "$binary_minimum" != "$bundle_minimum" ]]; then
    echo "The app bundle and arm64 executable must both target macOS 14.2." >&2
    exit 1
fi

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/auraldock-dmg.XXXXXX")"
work_dir="$(cd "$work_dir" && pwd -P)"
mount_dir="$work_dir/mounted"
mount_pending=0
cleanup() {
    if [[ "$mount_pending" == 1 ]]; then
        # Never recursively delete a directory that may still be a mounted disk.
        if ! /usr/sbin/diskutil eject "$mount_dir" >/dev/null 2>&1; then
            echo "Could not confirm disk image ejection; retaining temporary directory: $work_dir" >&2
            return
        fi
    fi
    rm -rf "$work_dir"
}
trap cleanup EXIT
image="$work_dir/$image_name"
major="$(sw_vers -productVersion | cut -d. -f1)"
if [[ "$major" -ge 27 ]]; then
    # macOS 27 deprecates hdiutil. Use a temporary raw APFS image,
    # then convert the detached image to the same compressed UDZO format.
    raw="$work_dir/staging.dmg"
    app_kib="$(du -sk "$app" | awk '{print $1}')"
    image_kib=$(( app_kib * 2 + 131072 ))
    /usr/sbin/diskutil image create blank --format RAW --size "${image_kib}k" --volumeName AuralDock -fs APFS "$raw"
    mount_pending=1
    /usr/sbin/diskutil image attach --nobrowse --mountPoint "$mount_dir" "$raw"
    actual_mount="$(/usr/sbin/diskutil info -plist "$mount_dir" | plutil -extract MountPoint raw -o - -)"
    [[ "$actual_mount" == "$mount_dir" ]]
    ditto "$app" "$mount_dir/AuralDock.app"
    ln -s /Applications "$mount_dir/Applications"
    codesign --verify --strict "$mount_dir/AuralDock.app"
    /usr/sbin/diskutil eject "$mount_dir"
    mount_pending=0
    /usr/sbin/diskutil image create from --format UDZO "$raw" "$image"
else
    # Preserve the validated folder-to-HFS+ workflow on older build hosts.
    mkdir "$work_dir/volume"
    ditto "$app" "$work_dir/volume/AuralDock.app"
    ln -s /Applications "$work_dir/volume/Applications"
    hdiutil create -volname AuralDock -srcfolder "$work_dir/volume" -fs HFS+ -format UDZO "$image"
fi

if [[ "${1:-}" == "--distribution" ]]; then
    codesign --timestamp --sign "$AURALDOCK_CODESIGN_IDENTITY" --identifier com.auraldock.app.diskimage "$image"
    receipt="$work_dir/notary.json"
    xcrun notarytool submit "$image" --keychain-profile "$AURALDOCK_NOTARY_PROFILE" --wait --output-format json > "$receipt"
    cat "$receipt"
    [[ "$(plutil -extract status raw -o - "$receipt")" == "Accepted" ]]
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$image"
else
    ditto -c -k --keepParent "$app" "$work_dir/AuralDock-macOS-arm64.zip"
    mv -f "$work_dir/AuralDock-macOS-arm64.zip" build/
fi

mv -f "$image" "build/$image_name"
echo "Packaged build/$image_name"
