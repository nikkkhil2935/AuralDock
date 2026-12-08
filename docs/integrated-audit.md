# Integrated audit — all 30 roadmap features

Audited December 9, 2026 (IST). Fetched main at `37bc089` and confirmed the integration branch contains the tips of all 30 remote feature branches, including the standard audio baseline. The review covers all 30 roadmap entries, their implementation limits, automated evidence and pending acceptance on physical Mac hardware. [Draft PR #2](https://github.com/nikkkhil2935/AuralDock/pull/2)

## Merge and beta release blocked

Twenty-three features have their scoped implementations in source. Seven still lack requested behavior or distribution support (02, 03, 07, 21, 22, 26 and 30). Several of the 23 depend on those seven for end-to-end use. The development package uses ad-hoc signing. Physical audio, permission changes, the driver and signed updates need native evidence before the 30-feature beta. The Gemini UI/UX handoff is pending backend acceptance.

## Findings and changes

- High, app volume and F15/F19. A tap update failure on the default output could release a previously managed session while app, software output or meeting gain was below unity. Releasing a retained tap removes managed attenuation and can cause a sudden volume increase. Suspend the tap while the effective gain is below unity. The regression cases cover one-quarter gain and unity gain on the same default route. The OS can still play unmanaged audio when the tap never started or has already failed.
- Medium, F11/F12. Spatial width and final limiter recovery could stall short of their targets due to float rounding. Use double-precision smoothing state, retaining float audio output and the final peak clamp. The local C reproduction failed before the fix and passed at 32, 44.1, 48, 96 and 192 kHz after it. All original Swift assertions remain in place.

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
| 11 | Spatial simulation | Stereo width/crossfeed/ambience before final limiter; not head-tracked spatial audio. The rounding bug in the return to bypass was corrected. Verify stereo/mono perception and latency on hardware. See SpatialSimulationTests. |
| 12 | Bass enhancement | Bounded bass/subbass parameters and linked limiter. The rounding bug in final limiter recovery was corrected. Verify low-frequency response and perceived gain on hardware. See BassEnhancementTests. |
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
| 23 | Raycast | Local bounded state and strict URL confirmation; fixed missing parent directory. Extension dependencies resolved and TypeScript passed in a temporary copy. Raycast launch, native confirmation and permissions remain open. See RaycastRequestTests. |
| 24 | MCP | stdio read-only default, double write opt-in, tool validation and native confirmation; fixed export directory creation. Five bridge tests pass. An actual SDK stdio client initialized in both modes and saw five read tools by default and six additional request tools after enabling writes. The live AuralDock approval and client permission path remains open. |
| 25 | Usage statistics | Opt-in monotonic aggregate playback estimates, retention and reset; deletion failures are reported; pending durable delete/restart and same-user path security checks. No actual listening measurement. |
| 26 | Updates | Signed feed policy/Sparkle conditional source, production keys/packaging/notarization absent; existing ad-hoc preview intentionally excluded. Partial. |
| 27 | Preset transfers | Allowlisted portable archive, bounded input, inactive copies, bypass imported AU stages; validate malformed/duplicate keys and native file import/export. No full-machine backup. |
| 28 | Engine health | Atomic counters, timestamp gaps and watchdog retained; corrected retired-session publication. Timing is proxy, not xrun/CPU/SPL measurement. Need real overhead/latency/recovery evidence. |
| 29 | Conflict scanner | Read-only HAL ownership, utility hints and virtual routes; corrected test to compare state before scan. No proof of incompatibility/feedback. Verify actual exclusive ownership, missing properties, UI load. |
| 30 | Mixed-rate routes | Opt-in aggregate negotiation, common callback format and drift checks, no explicit rate writes. Fixed multi-route fail-open/context policy. No independent resampler, measured sync/latency or hardware support. Partial. |

## Standard audio baseline

The separate mandatory baseline still has gaps. DDC monitor volume is absent. Display and DAC volume currently rely on Core Audio or managed software gain. Loudness compensation uses an approximate two-shelf curve. Native verification still needs actual media keys, repeat and popup focus, keyboard and wheel controls, real gain and mute, device priority and route restoration, input and alert volume, Bluetooth, the HUD, device inspection and theme and density changes. [Feature baseline](feature-baseline.md)

## Build and verification

- At `418d5bf`, 40 presentation tests passed. Of 128 core tests, the spatial and bass transition tests failed with seven assertions between them. The same run built the release diagnostic and generated and uploaded the Apple silicon DMG and ZIP. It skipped installation and launch checks because the Swift test step failed. The standalone virtual loopback ring, MCP bridge and integration manifests passed. [macOS Actions run](https://github.com/nikkkhil2935/AuralDock/actions/runs/48152424951)
- Earlier runs found a Swift name collision between the project’s Audio Unit model and AudioToolbox and mutating Swift Testing assertions that failed compilation. The model rename and explicit local evaluations allowed the complete suite to run. The new macOS 27 packaging path successfully produced the DMG on the runner. [Compile failure](https://github.com/nikkkhil2935/AuralDock/actions/runs/48149605365) · [Test compilation failure](https://github.com/nikkkhil2935/AuralDock/actions/runs/48150912701)
- The DSP correction also passed an independent strict GCC reproduction across all five rates. Locally, the C++ loopback tests passed and the MCP bridge passed all five tests. The Swift suite and development package run in macOS Actions against the pull request head. [Current checks](https://github.com/nikkkhil2935/AuralDock/pull/2/checks)
- Virtual device tests exercise the standalone ring. The HAL plugin needs a native build, signing, enumeration, isolation and installation checks. Update policy tests exercise configuration. The updater requires authorized Developer ID signing, notarization, a signed feed and a real upgrade and rollback test.
- The Apple silicon manual pass needs permission grant and revocation, route loss and restoration, sleep and wake, microphone shutdown, recording finalization, Bluetooth and USB devices, actual mixed-rate clock and latency behavior, and audio callback performance under load. No physical latency, glitch rate, microphone privacy or CPU measurements were collected. [Hardware acceptance cases](hardware-validation.md)

## Terminal audit evidence — December 9, 2026 IST

The final branch source SHA `4f16d44df07231450ebb1622c22b736a655252f4` has [run 48156609965](https://github.com/nikkkhil2935/AuralDock/actions/runs/48156609965), completed/cancelled. Integration checks succeeded (standalone C++ ring, five Python MCP tests, manifests). Native build, compatibility and release jobs were cancelled; native build logs returned HTTP 404 BlobNotFound, so the cancellation cause and native test counts cannot be established. No artifact exists for this SHA. No further retries or source changes are justified within the bounded audit. The latest native-tested source with an available package is `418d5bfe09af4dcdd69fc8f57677bad80f62976d`: 40 presentation tests passed, 128 core tests ran with two failing tests and seven issues (spatial/bass recovery); packaging succeeded but installation/launch was not verified. [Development artifact AuralDock-macOS-arm64](https://github.com/nikkkhil2935/AuralDock/actions/runs/48152424951/artifacts/16212345288), 4,738,423 bytes, SHA-256 e02243ffa14fac608725dae536724a4b9a5e2b83708f89726da3bddcfe38ac1f, expires March 8, 2027. This is an older ad-hoc-signed development package, not a signed/notarized release and not evidence of the final source passing. Merge and release remain blocked by native verification, seven partial features and hardware/security/signing acceptance above. No release published.
