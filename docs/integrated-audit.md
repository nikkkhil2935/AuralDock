# Integrated audit — all 30 roadmap features

Audit date: 2026-12-09 (IST). Starting source: ba91ff965a3432a9923fe07c97f1b0005bfb2260. Main at 37bc08938e51e5c80009c5cb6e9509f0a204f4fa. Comparison: 63 cumulative commits, 165 changed files, zero commits behind main. This is a targeted source/contract audit, not a claim to have exhaustively inspected every line or proven every runtime behavior. All 30 roadmap entries are assessed; existing regression suites plus CI are the next evidence layer. No feature is certified for release before native acceptance. One cumulative integration branch, one draft PR, no release from that branch.

## Verdict: NO-GO for main/production

23 source-implemented and 7 partial on the starting tracker. Partial features 02, 03, 07, 21, 22, 26, 30 remain release blockers for the promised full scope. Apple Silicon development packaging is authorized independently of merge. Even a green CI cannot establish physical audio correctness, driver installation, microphone privacy, or signed-update compatibility. No credentials, signing keys or physical Mac access are available in this audit. Do not publish an ad-hoc development artifact as a verified production app.

## Targeted findings and changes

- High, F05/F16/F30: AudioBackend failure fallback could release a paused tap while a ducking rule attenuates playback or while explicit additional destinations were configured, silently dropping constraints. Require no extra destinations and no active attenuation before that existing fallback. This still cannot guarantee silence when no tap exists; explicit bypass remains user-controlled.
- High, F09/F21: backend ignored microphone-forwarding stop errors when a managed route overlaps the forwarding destination. Hold the session and report failure instead of proceeding after failed cleanup.
- High, F08/F28/F30: ProcessTapMixer inserted a new session in its dictionary before update succeeded; error cleanup could leave a reference to a retired session. Publish only after successful update.
- Medium, F19: confirmed meeting evidence could be refreshed after a long polling gap before expiring. Expire evidence older than eight seconds before accepting new observations.
- Medium, F06/F30: route-stable context policy did not compare experimental mixed-rate permission. Treat changed permission as a route-policy difference.
- Medium, F23/F24: export directory creation assumed the app support parent already existed. Create intermediate directories; existing mode/owner checks remain. Same-user filesystem remains untrusted and this does not authenticate URL callers.
- Test reliability, F29: read-only scan test should compare mixer requests to pre-scan state, not require an empty mixer. Correct assertion.
- CI: latest main run 48121509961 was cancelled in build; preceding 48120635511 had CGEvent Sendable compiler failure in MediaKeyController. Current source contains a synchronous borrowed-event correction, but its compile result is not yet verified. Separate build/package attempt from a failing test step and add isolated ring/MCP checks to integration CI. No workflow releases on non-main.

## Feature-by-feature acceptance review

| ID | Feature | Source review and remaining acceptance |
|---|---|---|
| 01 | Notch media player | NotchMediaController fixed provider/script commands, timeout and generation checks; artwork bounds post-write, network artwork opt-in. Need Music/Spotify automation prompts, denial, track changes and actual notch layout. Browser universality not claimed. |
| 02 | Live audio visualizer | SmartNotchDeck uses managed post-DSP peaks. Not a frequency spectrum; missing FFT/bands and refresh/load validation. Partial. |
| 03 | Voice isolation | AudioDSP voice_frame shapes audio with conventional DSP; no actual model separating voice from background. Need quality/evaluation, CPU and latency. Partial. |
| 04 | Normalization | DSP target bounded, adaptive normalization before final gain/ceiling. Verify long silence, transients, gain ramp, clipping and actual loudness. RMS not LUFS. |
| 05 | Ducking | AudioDucking state attack/release and cap multiplication. Corrected fail-open loss of attenuation. Need integration timing tests and overlapping source playback. |
| 06 | Context profiles | ContextProfilePolicy validates routes; added mixed-rate flag comparison. Need auto/manual preview, rule priorities, undo and profile races. |
| 07 | Microphone mute | Hardware-only mute, supported/unsupported reports, explicit unmute. Cannot promise universal device mute; verify real USB/BT/internal microphones and guard recovery. Partial. |
| 08 | Per-app recording | PlaybackRecorder local CAF, post-DSP ring, bounded duration/size, partial output on failures; corrected tap lifetime publication ordering. Verify file permissions, user approval, route loss, stop/mute and deletion on hardware. |
| 09 | Noise cancellation | MicrophoneNoiseSession checks physical source/virtual destination and matching format; callbacks bounded, stop error now blocks conflicting route. Separate clocks can overflow/underrun; no guarantee of isolation, actual owned driver pending. |
| 10 | Parametric EQ | 31 bands + correction/loudness layers, C filters and blend; validate high bands at lower sample rates, frequency response and callback budget. |
| 11 | Spatial simulation | Stereo width/crossfeed/ambience before final limiter; not head-tracked spatial audio. Verify phase, mono compatibility, clipping, latency. |
| 12 | Bass enhancement | Bounded bass/subbass parameters and linked limiter. Verify low-frequency response, transitions and peak safety across sample rates. |
| 13 | Stereo balance | Per-channel gain ramp after content effects. Verify endpoints, ramps and crossfeed interactions. |
| 14 | Mono audio | Weighted mono before balance, normalization and limiter; verify all modes and transitions. |
| 15 | Estimated hearing protection | Digital per-app sample peak limiter after effects; cannot enforce acoustic SPL or sum of multiple apps. Verify true peak/combined output risk, no acoustic dose claim. |
| 16 | Sleep timer | Monotonic timer, held mute and route/pause guard; no OS media pause. Verify timer expiry during sleep, route loss and emergency bypass. |
| 17 | Audio delay | Bounded delay storage, epoch invalidation on mute/pause; verify sample-accurate impulse delays, click-free transitions and buffered tails. |
| 18 | AirPods battery | Bounded system_profiler parsing, optional fields and unique names; private/unstable schema and names may misidentify devices. Verify stale/reconnect, battery/charging readings against native UI. |
| 19 | Meeting detection | Known bundle input/output observations, debounce and grace; corrected stale confirmed state after gap. Verify browser/muted calls and manual override. Inferred, not confirmed meetings. |
| 20 | Microphone usage | Input stream metadata only; unknown state and own capture visibility. Verify helpers/virtual streams, warnings, actual privacy indicator differences. |
| 21 | Virtual devices | Separate 48 kHz libASPL driver buses and ring; standalone ring tests possible in CI. Full driver dependency/build/signing/installation not validated; same-user clients can read/write. Partial. |
| 22 | Audio Units | Bounded chain/parameter configuration and isolated offline synthetic probe. Helper not packaged; no live realtime hosting, sandbox or validated plugin latency. Partial. |
| 23 | Raycast | Local bounded state and strict URL confirmation; fixed missing parent directory. Need extension dependency resolution/typecheck and real client/native permission tests. |
| 24 | MCP | stdio read-only default, double write opt-in, tool validation and native confirmation; fixed export directory creation. Isolated bridge tests do not cover SDK registration or client integration. |
| 25 | Usage statistics | Opt-in monotonic aggregate playback estimates, retention and reset; deletion failures are reported; pending durable delete/restart and same-user path security checks. No actual listening measurement. |
| 26 | Updates | Signed feed policy/Sparkle conditional source, production keys/packaging/notarization absent; existing ad-hoc preview intentionally excluded. Partial. |
| 27 | Preset transfers | Allowlisted portable archive, bounded input, inactive copies, bypass imported AU stages; validate malformed/duplicate keys and native file import/export. No full-machine backup. |
| 28 | Engine health | Atomic counters, timestamp gaps and watchdog retained; corrected retired-session publication. Timing is proxy, not xrun/CPU/SPL measurement. Need real overhead/latency/recovery evidence. |
| 29 | Conflict scanner | Read-only HAL ownership, utility hints and virtual routes; corrected test to compare state before scan. No proof of incompatibility/feedback. Verify actual exclusive ownership, missing properties, UI load. |
| 30 | Mixed-rate routes | Opt-in aggregate negotiation, common callback format and drift checks, no explicit rate writes. Fixed multi-route fail-open/context policy. No independent resampler, measured sync/latency or hardware support. Partial. |

## Build and verification gates

- Run existing Swift regression tests, release audio-check and arm64 development packaging; separate standalone C++ ring/MCP bridge checks. Download artifacts only if package step succeeds. Compatibility jobs check launch on supported CI images only after build job is green.
- A green build is not native audio acceptance. Physical Apple Silicon Mac: permission grant/revoke, stereo/duplex device matrix, Bluetooth transitions, exclusive access, feedback, driver install/uninstall, recording and mic stop, sleep/wake, long-running drift and stress, UI notch/keyboard/accessibility/animation review. Benchmark callback time, CPU, memory, glitches and latency with real devices. Do not invent benchmarks.
- Full remaining scope requires seven partial-feature implementations/verification, signed distribution, comprehensive threat modeling and dependency review. No automatic main merge or release merely because the development build succeeds.
- CI status: not yet observed at report creation. Run URL and actual results must be appended after inspection. 

## Initial CI result and corrective attempt 1

- Tested source: `962ea4f28d83a74b4eaa3637dbb4006e632d79da`, [run 48149605365](https://github.com/nikkkhil2935/AuralDock/actions/runs/48149605365), completed with failure. Swift test failed **during compilation**, before the regression suite executed: `Sources/AuralDockAUProbe/Probe.swift:81:87`, ambiguous `AudioUnitParameterInfo` type (Apple AudioToolbox vs AuralDockCore). Rename the project's model to `AUProbeParameterDescriptor` consistently in the model, helper and existing regression tests; JSON field layout and validation are unchanged. The next full Swift test run will verify the correction. No tests removed, skipped or weakened.
- Standalone C++ loopback ring tests passed; MCP bridge 5/5 passed; JSON manifests passed. Release audio-check compilation, Apple Silicon DMG/ZIP packaging and artifact upload passed, but compatibility was skipped due to the failing Swift test build. Development artifact [AuralDock-macOS-arm64](https://github.com/nikkkhil2935/AuralDock/actions/runs/48149605365/artifacts/16209428919), 5,019,493 bytes, sha256 eadccd2577c72ce853b4040faaf2bc7de01e4edf05e170a6846bfa089d18e54b, not production-signed or acceptance-tested. This artifact is from the **initial** SHA, not the corrective commit. Main remains gated.

## Corrective attempt 2 — compile-test and warning root causes

- [Run 48150912701](https://github.com/nikkkhil2935/AuralDock/actions/runs/48150912701), tested `fea1c5c9a17101b1a9df4a08677c5371e1cf5fe5`: original AudioToolbox name collision no longer appears. Swift test compilation failed before execution because Swift Testing's `#expect` macro expands mutating methods on value-type state into calls on immutable closure arguments. Nine diagnostics in ListeningLimitTests were observed. Extracted 64 stateful assertions across ListeningLimit, MeetingDetection, AudioDucking, ContextProfile, AirPodsBattery and MicrophoneActivity tests into evaluated Boolean locals before asserting, preserving evaluation order, expected values and number of assertions. No test skipped or weakened; new test execution remains pending.
- Compiler warning fixes: three SwiftUI binding callbacks explicitly retain main-actor/Sendable closure semantics, EQ plot captures immutable frequency bounds before Canvas rendering, and the offline probe uses a synchronous buffer-queue helper (awaiting buffer consumption before manual rendering would stall). The prior run had these five distinct Swift warnings. No compiler-warning suppression flags.
- macOS 27 hdiutil deprecation: use documented diskutil image blank/attach/eject/from operations on macOS 27+, with a private temporary APFS image and explicit mount verification, signature verification and cleanup that refuses to remove an unconfirmed mounted directory. Older hosts retain the tested hdiutil path. This new packaging path must pass CI; not a verified compatibility result yet. Reference: https://keith.github.io/xcode-man-pages/diskutil.8.html .
- Standalone ring and MCP bridge checks passed again, release audio-check and app packaging succeeded. Artifact [AuralDock-macOS-arm64](https://github.com/nikkkhil2935/AuralDock/actions/runs/48150912701/artifacts/16208938893), 5,019,925 bytes, SHA256 bcf0fb31aed80274025668068795ffc37ac2f7a591d6909f766a957bb473c511, belongs to the failed-test SHA above. Compatibility skipped; no production release or merge. The next run verifies all corrections together.
