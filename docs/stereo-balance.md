# Stereo balance control

Independent per-app software channel gains (0–100%, attenuation only), conventional left/right balance slider, left-only/right-only and center reset. The relative slider replaces independent levels; individual sliders preserve the other channel. Optional profile storage defaults to unity on both channels for older settings. Existing hardware output balance and readback remain unchanged and may compound with software balance. Only explicitly armed managed stereo playback is affected; no new capture or system route changes.

Native C publishes both gains in one lock-free packed atomic, reads once per render buffer, and linearly ramps changes over 25 ms to exact destinations. The balance stage follows voice, EQ, spatial, bass and normalization, before user volume/mute and the final linked limiter. This prevents upstream crossfeed or normalization from reintroducing a muted channel. No extra allocation or delay. Balance attenuates original channels, not panning or copying them. Hardware device balance remains independent.

Validation pending: compile native app, run model/DSP/backend tests and verify physical left/right mapping, headphones, speakers, multiple devices, hardware balance stacking, mute, bypass, changing profiles, route transitions, and interaction with other effects. No application build or release during this stage.
