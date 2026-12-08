# Mono audio mode

Opt-in per-app playback conversion with four modes: original stereo, weighted mix to both channels, left to both and right to both. Equal mix is 50/50 by default; adjustable weighting has unity total gain and never performs an unscaled sum. Optional stored settings preserve legacy stereo playback. A lock-free atomic publishes mode and weight together, with a 25 ms matrix ramp for mode or weight changes. No allocation, additional tap or device changes.

The downmix runs after Voice Clarity, EQ, spatial processing and bass enhancement, before normalization, independent channel balance, app gain/mute and the linked limiter. This ensures mono output is not widened by earlier effects, and balance can intentionally attenuate one ear afterward. Left/right modes select the processed channel, not the raw source. Opposite-phase stereo may cancel when summed; use left/right mode if needed. This is managed playback only, not a system-wide accessibility switch. Hardware output balance and destination speaker layout remain independent.

Validation pending: compilation, DSP/model/backend tests, physical ear/channel mapping, single-ear listening, phase cancellation, rapid toggles, interactions with other effects, sample-rate transitions and mute/bypass. No application build, merge or release during the feature stage.
