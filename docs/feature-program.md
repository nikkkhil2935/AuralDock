# Feature program — implementation-only stage

All features were individually scoped and integrated on a cumulative feature-branch chain. Integration audit is now authorized; see [integrated audit](integrated-audit.md). Development builds/tests are allowed on the audit branch; production release and main merge remain gated. Source implementation is not a verified feature. Native compilation, tests, real-device checks, security/privacy checks and release gates follow integration. No claims of full isolation or unsupported macOS capability without evidence.

| ID | Feature | State | Acceptance / boundary |
|---|---|---|---|
| 01 | Advanced notch media player | Source implemented | Music/Spotify opt-in, playback and fallback; browser universal control remains out of scope |
| 02 | Live audio visualizer | Partial | Managed playback peaks in notch; richer spectrum and other surfaces pending |
| 03 | Voice isolation | Partial | Voice Clarity DSP; actual separation model and evaluation pending |
| 04 | Smart volume normalization | Source implemented | Bounded RMS leveling; verify dynamics and mute |
| 05 | Automatic audio ducking | Source implemented | Explicit source/target rules, attack/release hysteresis, multiplicative attenuation without editing user gains; native verification pending |
| 06 | Context-based audio profiles | Source implemented | Playback, foreground, connected device and local-time rules; automatic route-stable profiles only, others require preview |
| 07 | Universal microphone mute | Partial | Verified hardware mute for supported connected inputs, global mute-only shortcut; unsupported hardware/system-wide guarantees remain open |
| 08 | Audio recording per application | Source implemented | Explicit post-mix CAF recording, persistent indicator, local files and deletion, bounded buffer, stop on route loss; more formats and native validation pending |
| 09 | Microphone noise cancellation | Source implemented (external loopback) | Local noise suppression, explicit virtual device forwarding and privacy controls; native testing, AuralDock-owned driver and advanced separation pending |
| 10 | 31-band parametric EQ | Source implemented | 31 independent peak/shelf bands, response graph, presets, correction layer and 49-filter DSP capacity; verification pending |
| 11 | Spatial audio simulation | Source implemented | Adjustable stereo width, low-frequency headphone crossfeed, side-only ambience and presets; native verification pending; no Atmos or head tracking |
| 12 | Bass enhancement | Source implemented | Per-app bass and sub-bass boosts, adjustable cutoff, presets and linked enhancement limiting; verification pending |
| 13 | Stereo balance control | Source implemented | Independent per-app channel attenuation, balance slider, hardware balance preserved, smooth transitions; verification pending |
| 14 | Mono audio mode | Source implemented | Weighted mono downmix, left/right to both channels, convex mixing, smooth transitions and per-app persistence; native verification pending |
| 15 | Estimated hearing protection | Source implemented (digital only) | Opt-in sample-peak ceiling, per-app digital activity/RMS and session history, attenuation warning; no SPL/dose estimate without calibration |
| 16 | Audio sleep timer | Source implemented | Per-app monotonic countdown, configurable fade, session mute hold, cancellation, profile and pause behavior; native verification pending |
| 17 | Audio delay and lip-sync correction | Source implemented | Per-app positive delay 0–1000 ms, bounded buffer, requested delay reporting, presets and flush on mute/pause; native verification pending |
| 18 | AirPods battery indicator | Source implemented (best effort) | Connected-device system profiler reporting, separate components, unavailable fields, opt-in warnings and notch; native verification pending |
| 19 | Automatic meeting detection | Source implemented (inferred) | Opt-in HAL input/output activity, debounced transitions, manual override, per-profile meeting caps and notch status; native verification pending |
| 20 | Microphone usage indicator | Source implemented (observed input activity) | Opt-in per-process input-stream report, grouped app list, unknown states, local test/processing indicator, warnings and verified hardware mute controls; native verification pending |
| 21 | Virtual audio devices | Partial | Separate microphone and cable HAL plug-in source, fixed 48 kHz, routing policy and deployment instructions; driver compile, signing, install and native validation pending |
| 22 | Audio Unit plugin support | Partial | AU effect discovery, ordered saved chains, parameter overrides, isolated synthetic offline probe and reported latency; signed helper packaging, native verification and realtime hosting pending |
| 23 | Raycast integration | Source implemented | Opt-in local snapshot, searchable Raycast commands, strict URL requests and native confirmation; extension build and Mac verification pending |
| 24 | Local MCP server for AI control | Source implemented | Local stdio server, independent opt-in read export, double write opt-in, strict requests and native confirmation; dependency/client and Mac verification pending |
| 25 | Audio usage statistics | Source implemented | Opt-in daily aggregates, per-app observed stream duration, default/managed output estimates, weekly charts, 7/30-day retention and reset; native verification pending |
| 26 | Automatic application updates | Partial | Opt-in Sparkle 2.10.1 source, signed-feed and Developer ID gate, automatic/manual checks, preview channel, release preflight; signed packaging, feed publication, rollback and native validation pending |
| 27 | Preset import and export | Source implemented | Versioned portable profiles and EQ library, JSON backup/restore as new copies, bounded validation, preview and explicit import; native verification pending |
| 28 | Audio engine health monitoring | Source implemented | Session callback/format/timestamp/budget counters, watchdog context, route availability and sanitized report; native performance and recovery verification pending |
| 29 | Audio utility conflict detection | Source implemented | Read-only bounded device ownership scan, known running utilities, virtual routes and feedback-risk observations, local troubleshooting; native verification pending |
| 30 | Mixed-sample-rate multi-device routing | Partial | Opt-in Core Audio aggregate resampling negotiation, verified rate/clock composition, stereo format checks and route safety; native support, independent fallback and latency validation pending |

Companion feature docs: smart-audio-notch.md, voice-clarity.md, volume-normalization.md.
