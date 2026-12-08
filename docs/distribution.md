# Distribution

AuralDock targets Apple silicon Macs on macOS 14.2 or newer. The regular build workflow creates a development DMG and ZIP and verifies the packaged app on Apple silicon runners. Those artifacts use ad-hoc signing.

For distribution, install a **Developer ID Application** certificate with its private key in the signing Mac’s Keychain and configure a Keychain profile for `notarytool`. Run the distribution recipe on that Mac.

```sh
AURALDOCK_CODESIGN_IDENTITY='Developer ID Application: Name (TEAMID)' \
AURALDOCK_NOTARY_PROFILE='auraldock-notary' \
bash scripts/package-app.sh --distribution
```

The recipe checks the compiled deployment target, signs the app and DMG, submits the image to Apple, attaches the ticket, and verifies Gatekeeper acceptance before placing `AuralDock-macOS-arm64-release.dmg` under `build/`. [Apple’s packaging and signing guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)

Before claiming hardware compatibility, run the [audio hardware checks](hardware-validation.md). The normal app omits the per-app tap mixer until those checks pass. Paid sales require checkout and a signed entitlement system. This build requires no trial or license key.
