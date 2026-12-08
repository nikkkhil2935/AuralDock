# Distribution

AuralDock targets Apple silicon Macs on macOS 14.2 or newer. The regular build workflow creates a development DMG and ZIP and verifies the packaged app on Apple silicon runners. Those artifacts use ad-hoc signing.

Successful builds on `main` automatically publish the next `v1.0.0-preview.N` GitHub prerelease only after tests and both compatibility jobs pass. Each preview contains the DMG, ZIP, SHA-256 checksums, and generated release notes; pull requests never publish. Superseded commits and already published commits are skipped. CI bundle build numbers increase with the workflow run number. These previews are not notarized or intended for paid distribution.

For distribution, install a **Developer ID Application** certificate with its private key in the signing Mac’s Keychain and configure a Keychain profile for `notarytool`. Run the distribution recipe on that Mac.

```sh
AURALDOCK_CODESIGN_IDENTITY='Developer ID Application: Name (TEAMID)' \
AURALDOCK_NOTARY_PROFILE='auraldock-notary' \
bash scripts/package-app.sh --distribution
```

The recipe checks the compiled deployment target, signs the app and DMG, submits the image to Apple, attaches the ticket, and verifies Gatekeeper acceptance before placing `AuralDock-macOS-arm64-release.dmg` under `build/`. [Apple’s packaging and signing guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)

Before distributing the mixer, run the [audio hardware checks](hardware-validation.md) and verify the combinations in the [feature baseline](feature-baseline.md). Paid sales require checkout and a signed entitlement system. This build requires no trial or license key.
