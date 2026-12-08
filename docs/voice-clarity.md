# Voice Clarity
Opt-in, per-app incoming playback DSP: speech frequency shaping, stereo center emphasis for dialogue, and linked soft downward expansion for quiet noise. Off by default; persists per profile and app. Mixer and Effects settings expose preset, strength, reset and engine state. Does not arm taps automatically. Existing gain, EQ and limiter remain in the path. Atomic packed control updates, no callback allocation, no audio storage or upload.

This is conventional DSP, not ML source separation or true voice isolation. Loud overlapping music/noise cannot reliably be removed; microphone processing is separate. Tests cover tonal response, low-level noise, stereo center preference, invalid input, mute, limiter, settings migration and backend propagation. No tests or app builds executed under the feature-only instruction.

Integration gate: compile with supported macOS SDK, run full tests, measure CPU and glitch rate at all supported rates, evaluate recordings of speech/noise and movie dialogue with matched loudness, verify bypass and mute, permission behavior and no capture without consent.
