# AuralDock frontend handoff

Use the AuralDock v1 PRD for the SwiftUI and AppKit shell. Add the repository as a local Swift package and link the `AuralDockCore` and `AuralDockMac` products in an arm64 app target with a macOS 14.2 deployment target. Guard Liquid Glass APIs for macOS 26 and newer.

## Lifecycle and commands

Own a single `MacAudioRuntime` on the main actor. Read `updates()` from a retained task and call `start()` to begin observing. Call `refresh()` after a user command for immediate feedback and use `shutdown()` during normal quit. Display errors from user actions and teardown.

| Surface | API and behavior |
| --- | --- |
| Status | `BackendSnapshot` includes inventory, current profile, mixer health, mode, incident codes and last verified time. Verified state means the current default endpoints were observed and available. Show unresolved recovery separately. Bluetooth risk is inferred from the two default endpoint transports. |
| Device center | Use stable endpoint IDs. Read `outputControls(on:)` before enabling each hardware slider or mute. Write using the backend setters and display verified read-back values. `selectDefault(_:for:)` puts route automation on hold until the user resumes it. |
| Onboarding | Persist preferred endpoints, guard activation, and ordered fallback approvals using `updateSettings(_:)`. Store completion in `onboardingCompletedAt` after the flow succeeds. Use `resumeGuard()` when the user enables immediate recovery. |
| Guard | Expose `pause(until:)`, `resumeGuard()`, `emergencyBypass()`, and `exitBypass()`. Bypass releases managed taps and returns app audio to macOS. Disclose the possibility of unmanaged audio playing on the system-selected output. |
| Preflight | Use `preflight()` for availability, permission, and Bluetooth inference. Call `runMicrophoneTest(on:)` or `playTestTone(on:)` only when the user explicitly initiates the test with a selected endpoint. Meter output is a short-test peak in the 0–1 range. |
| Profiles | Present the target configuration and route changes returned by `previewProfile(_:)`. Confirm through `applyProfile(_:)` using the preview token. Preview tokens expire after 60 seconds and become stale when settings or routes change. `undoProfile()` checks that routes and settings are still owned by the applied profile. |
| Mixer | Fetch playing processes from the snapshot. Unknown or differently identified helpers remain separate. Persist app controls by bundle ID. Explicitly arm supported apps through `enableMixing(for:)`. `setMeetingMode(_:)` applies media caps over current gains while meeting mode is active. |
| Diagnostics | Read `store.incidents()` and expose explicit clear and export actions. Incident exports include timestamps, reason codes, outcomes and transport categories. Device names, UIDs, process identifiers and audio samples stay out of exports. |

## Permissions and capability

Set `NSMicrophoneUsageDescription` for explicit microphone tests and `NSAudioCaptureUsageDescription` for the process-tap prototype. For a hardened host that runs mic tests, enable Audio Input access with the appropriate entitlement. The product’s audio path and state are local. Keep the standard runtime initializer for the frontend, so the mixer remains disabled until the hardware gates pass. For UI previews and automated shell tests, inject an `AudioHardware` implementation into `AudioBackend` and exercise the real policy with fixture devices.

The product reference for the mixer is [FineTune](https://github.com/ronitsingh10/FineTune). The approved layout, product boundaries, and permission copy should come from the AuralDock PRD.
