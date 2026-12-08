# Smart Audio Notch

## Scope
A compact status pill below the physical camera housing opens a playback and device-control deck. Full controls remain available from the expanded notch. No-notch Macs continue to use the existing menu-bar panel.

- Music and Spotify playback, track/artist metadata and previous/play-pause/next use their scripting dictionaries. Automation is opt-in; only running supported players are queried. Browser/other players have no universal public metadata/control API in this implementation.
- Music cover art is read locally; Spotify CDN artwork requires a separate explicit preference. Missing art shows a music symbol.
- Output peak history uses real post-DSP stereo peaks from existing managed taps, never starts a new tap, and labels unavailable audio honestly. No waveform samples are recorded.
- Input status reports observed hardware mute and AuralDock test state, not macOS-wide microphone usage. Device menus use existing verified route controls; output sliders use existing hardware or managed software volume.
- No media metadata is added to persistent preferences or diagnostics. Optional preferences decode existing files without migration.
- Media workers are serialized and time-bounded. The polling task stops when disabled or hidden, and stale results are discarded. Failed automation targets are suppressed until they exit or media is re-enabled.
- Existing emergency bypass and full controls remain available. Reduced motion and accessibility labels are supported.

## Validation gate (not run)
This branch is feature-only: no app build, merge, pull request, package or release was triggered. Pure presentation tests are added but not executed. Before integration/release, run Swift 6.2 tests and macOS compilation, then verify on physical hardware:
1. Music and Spotify running/paused/quit, simultaneous playback, denied/revoked Automation, missing cover art, offline artwork.
2. Device selection and volume read-back, managed vs hardware controls, muted/unavailable mic, unmanaged audio vs actual managed peaks, disconnect and bypass.
3. Notched and non-notched displays, display changes, hover/click/escape, outside click, auto-hide, reduced motion, keyboard and VoiceOver, 240ms opening/150ms closing.
4. Verify no capture permission is requested by simply showing the notch, no unwanted network traffic with artwork disabled, and no audio interruption from telemetry.
5. Verify actual TCC attribution of osascript for the signed bundle, Apple Music local artwork format and Spotify command compatibility. These require macOS and installed players.
