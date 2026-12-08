<img src="assets/icon.svg" width="64" height="64" alt="">

# AuralDock

AuralDock is a local-first audio control utility targeting Apple silicon Macs on macOS 27 or newer. This repository contains its native audio backend, cross-platform presentation layer, SwiftUI and AppKit shell, and hardware-check executable.

## Test on your Mac

Download `AuralDock-macOS-arm64.zip` from [GitHub Releases](https://github.com/nikkkhil2935/AuralDock/releases), extract it, and move `AuralDock.app` to Applications. Open the app and look for AuralDock in the menu bar. The preview requires an Apple silicon Mac with macOS 27 or newer. Preview builds are ad-hoc signed and are awaiting Developer ID signing and Apple notarization.

## Architecture

- **AuralDockCore** contains route policy, preferred-input recovery, approved output fallbacks, profile preview and undo, manual meeting mix, preflight results, and local incident storage.
- **AuralDockMac** connects the core to Core Audio for device and playback-process discovery, default-device selection, supported output controls, and explicit microphone and tone tests. Its experimental mixer uses private Core Audio process taps and a C DSP stage for gain, mute, and five-band output EQ.
- **AuralDockPresentation** implements the observable view model, Call Ready evaluation, plain-language diagnostics copy, EQ presets, `auraldock://` deep link parser, and fixture hardware/mixer doubles for previews and unit tests.
- **AuralDockApp** (`AuralDock` product) provides the native macOS 27 menu-bar popover, notch panel (`NSPanel` with `NSScreen.safeAreaInsets` awareness), transient HUD, 4-step onboarding, 10-section settings window, and global shortcut support.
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
- [Hardware checks and release gates](docs/hardware-validation.md)
