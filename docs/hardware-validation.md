# Hardware validation

The Linux suite exercises the policy and sample processing. The macOS workflow builds and runs those tests against the native toolchain after the repository is connected to GitHub. The route, capture, latency, permissions and crash tests below require an Apple silicon Mac.

## Run the diagnostic

```sh
swift test
swift run auraldock-audio-check inventory
```

The inventory command prints local device UIDs. Before testing the microphone or process taps, build the following local diagnostic with permission descriptions embedded. For repeated permission tests, use a consistently signed development app host with the same descriptions.

```sh
swift build --product auraldock-audio-check \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist \
  -Xlinker "$PWD/docs/AudioCheck-Info.plist"
binary="$(swift build --show-bin-path)/auraldock-audio-check"
"$binary" tone OUTPUT_UID
"$binary" mic INPUT_UID
"$binary" mix BUNDLE_ID OUTPUT_UID 0.25
```

Start known test media before running `mix`. Use a dedicated stereo output with an interleaved Float32 client format, matching tap and output sample rates, and no physical input stream. The prototype checks that render callbacks run. Listen and measure separately to verify audible output. It declines duplex, incompatible format and unsupported layouts. Test tones are brief and low gain, and mic tests return a scalar peak from transient audio. The mixer uses system audio permissions and can temporarily take over the selected process’s playback. [Apple process-tap documentation](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)

## Tests before enabling the mixer

| Scenario | Evidence to record |
| --- | --- |
| Headset reconnect and manual mic override | Record default input before and after reconnect, recovery latency, override behavior, and hardware mute state. Confirm silence from the mic during output-only tests. |
| Private route removed | Test with an approved private fallback, an unapproved speaker, and no fallback. Confirm the managed engine writes audio only to the intended or approved endpoint. Track macOS behavior for unmanaged playback separately. |
| Tap permission and media coverage | Test first prompt, denial, revocation during playback, standard and protected content, multiple processes and browser helpers. Record render and audible output separately. |
| Bypass, sleep and crash | Verify no lingering mute or duplicate playback after bypass, normal quit, force quit and sleep/wake. Verify removal of private aggregate devices and taps. |
| Mixer and EQ | Measure round-trip latency, gain transition and EQ response on a wired reference device. Exercise 44.1 and 48 kHz, clipping, channel isolation, multiple playing apps and hotplug. |
| Call workflows | Exercise AirPods, a different Bluetooth headset, USB input, built-in endpoints and an HDMI/USB-C dock. Test Zoom, Teams, Meet and FaceTime. Explicit in-app audio selection may bypass macOS defaults. |

Record macOS build, device models, application versions and observed outcomes against the AuralDock PRD before making compatibility, safety or performance claims. A production release also needs the frontend, licensing and signed distribution. Advanced DSP, multi-output, automatic meeting detection and anti-ducking are later PRD phases.
