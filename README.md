<img src="assets/icon.svg" width="64" height="64" alt="">

# AuralDock

AuralDock is a local-first audio control utility for Apple silicon Macs on macOS Sonoma 14.2 or newer. This repository contains its native audio backend, cross-platform presentation layer, SwiftUI and AppKit shell, and hardware-check executable.

## Test on your Mac

Download the latest `AuralDock-macOS-arm64.dmg` from [GitHub Releases](https://github.com/nikkkhil2935/AuralDock/releases), open it, and drag AuralDock to Applications. The ZIP is also available for manual extraction. Open AuralDock from Applications and look for it in the menu bar. Preview builds use ad-hoc signing and are awaiting Developer ID signing and Apple notarization.

## First run

Use **Setup & Tour** to choose a preferred microphone and approve fallback outputs. In the menu bar, **Overview** checks your current devices, **Devices** switches routes, **Profiles** previews saved setups, and **Diagnostics** explains route changes. Reopen the tour from **Settings → General**. Audio and preferences stay on the Mac.

## Architecture

- **AuralDockCore** contains route policy, preferred-input recovery, approved output fallbacks, profile preview and undo, manual meeting mix, preflight results, and local incident storage.
- **AuralDockMac** connects the core to Core Audio for device and playback-process discovery, default-device selection, supported output controls, and explicit microphone and tone tests. Its opt-in per-app mixer uses private Core Audio process taps and a C DSP stage for gain, limiting, mute, and ten-band EQ.
- **AuralDockPresentation** implements the observable view model, Call Ready evaluation, plain-language diagnostics copy, EQ presets, `auraldock://` deep link parser, and fixture hardware/mixer doubles for previews and unit tests.
- **AuralDockApp** (`AuralDock` product) provides the native menu-bar popover, notch panel (`NSPanel` with `NSScreen.safeAreaInsets` awareness), transient HUD, 4-step onboarding, 10-section settings window, and global shortcuts. It uses Liquid Glass on macOS Tahoe and newer and standard system materials on older supported versions.
- **auraldock-audio-check** lets you check devices and run explicit hardware tests directly from the terminal.

FineTune is the mixer and routing benchmark. AuralDock adds Call Ready preflight, preferred-input guard, private-audio fallback approvals, profile preview and 1-click undo, notch controls, and sanitized incident history. [FineTune](https://github.com/ronitsingh10/FineTune)

## Development

```sh
swift test
swift run auraldock-audio-check inventory
./scripts/build-app.sh
```

The core and DSP tests also run on Linux with Swift 6.2 or newer. Native compilation uses Xcode 27 on macOS, and final audio verification requires physical Apple silicon hardware.

- [Frontend handoff and API](docs/frontend-handoff.md)
- [Standard build feature baseline](docs/feature-baseline.md)
- [Signing and packaging for distribution](docs/distribution.md)
- [Hardware checks and release gates](docs/hardware-validation.md)
