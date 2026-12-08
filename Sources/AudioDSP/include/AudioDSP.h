#ifndef AURALDOCK_AUDIO_DSP_H
#define AURALDOCK_AUDIO_DSP_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define AD_EQ_MAX_FILTERS 49 /* 31 custom + 16 correction + 2 loudness shelves */
typedef struct ADDSP ADDSP;
typedef struct {
    int32_t kind;
    double frequency;
    double gain;
    double quality;
} ADEQFilter;

ADDSP *ad_dsp_create(double sampleRate);
void ad_dsp_destroy(ADDSP *dsp);
void ad_dsp_set_gain(ADDSP *dsp, float gain);
void ad_dsp_set_boosted_gain(ADDSP *dsp, float gain);
bool ad_dsp_set_eq(ADDSP *dsp, const double gains[5], bool bypassed);
bool ad_dsp_set_filters(ADDSP *dsp, const ADEQFilter *filters, size_t count, double preamp, bool bypassed);
// mode: 0 off, 1 speech, 2 dialogue, 3 noisy audio. Strength is 0...1.
bool ad_dsp_set_voice_clarity(ADDSP *dsp, uint32_t mode, float strength);
// Opt-in RMS-based loudness leveling; target is dBFS, not LUFS.
bool ad_dsp_set_normalization(ADDSP *dsp, bool enabled, float targetDBFS);
// Stereo simulation: width 0.5...1.8, crossfeed and ambience 0...1.
bool ad_dsp_set_spatial(ADDSP *dsp, bool enabled, float width, float crossfeed, float ambience);
// Independent bass and sub-bass enhancement: 0...9 dB and 0...6 dB.
bool ad_dsp_set_bass(ADDSP *dsp, bool enabled, float frequency, float bassDB, float subDB);
// Independent attenuation-only channel gains, 0...1. Center is (1,1).
bool ad_dsp_set_stereo_balance(ADDSP *dsp, float left, float right);
// 0 stereo, 1 weighted mono, 2 left to both, 3 right to both.
bool ad_dsp_set_mono(ADDSP *dsp, uint32_t mode, float rightWeight);
// Optional digital sample-peak ceiling; not an acoustic SPL limit.
typedef struct {
    uint64_t frames, activeFrames, limitedFrames, energyMicrounits;
    float blockPeak;
} ADListeningMeter;
bool ad_dsp_set_listening_limit(ADDSP *dsp, bool enabled, float peakDBFS);
bool ad_dsp_listening_meter(ADDSP *dsp, ADListeningMeter *meter);
// Positive playback delay in whole milliseconds (0...1000).
bool ad_dsp_set_delay(ADDSP *dsp, uint32_t milliseconds);
// Request logical invalidation of buffered audio; safe from the control thread.
void ad_dsp_flush_delay(ADDSP *dsp);
void ad_dsp_render(ADDSP *dsp, const float *input, float *output, size_t frames);

// Single producer (audio callback), single consumer (control thread).
typedef struct ADRecordingRing ADRecordingRing;
ADRecordingRing *ad_record_create(size_t capacityFrames);
void ad_record_destroy(ADRecordingRing *ring);
bool ad_record_start(ADRecordingRing *ring);
void ad_record_stop(ADRecordingRing *ring);
bool ad_record_quiescent(ADRecordingRing *ring);
size_t ad_record_write(ADRecordingRing *ring, const float *stereo, size_t frames);
size_t ad_record_read(ADRecordingRing *ring, float *stereo, size_t capacityFrames);
uint64_t ad_record_dropped(ADRecordingRing *ring);

typedef struct ADMicDSP ADMicDSP;
ADMicDSP *ad_mic_create(double rate);
void ad_mic_destroy(ADMicDSP *mic);
bool ad_mic_set_strength(ADMicDSP *mic, float strength);
void ad_mic_render(ADMicDSP *mic, const float *input, float *output, size_t frames);
#ifdef __APPLE__
#include <CoreAudio/CoreAudio.h>
typedef struct ADMicBridge ADMicBridge;
ADMicBridge *ad_mic_bridge_create(double rate, uint32_t inputChannels);
void ad_mic_bridge_destroy(ADMicBridge *bridge);
void ad_mic_bridge_enable(ADMicBridge *bridge, bool enabled);
bool ad_mic_bridge_strength(ADMicBridge *bridge, float strength);
bool ad_mic_bridge_failed(ADMicBridge *bridge);
uint64_t ad_mic_bridge_input_frames(ADMicBridge *bridge);
uint64_t ad_mic_bridge_output_frames(ADMicBridge *bridge);
float ad_mic_bridge_raw_peak(ADMicBridge *bridge);
float ad_mic_bridge_clean_peak(ADMicBridge *bridge);
OSStatus ad_mic_bridge_install_input(AudioObjectID device, ADMicBridge *bridge, AudioDeviceIOProcID *token);
OSStatus ad_mic_bridge_install_output(AudioObjectID device, ADMicBridge *bridge, AudioDeviceIOProcID *token);

typedef struct ADIO ADIO;

ADIO *ad_io_create(double sampleRate, unsigned mode, unsigned outputCount);
void ad_io_destroy(ADIO *io);
void ad_io_enable(ADIO *io, bool enabled);
ADDSP *ad_io_dsp(ADIO *io);
float ad_io_peak(ADIO *io);
ADRecordingRing *ad_io_recording(ADIO *io);
uint64_t ad_io_frames(ADIO *io);
typedef struct {
    uint64_t callbacks, invalidBuffers, timestampGaps, missingFrames, overBudget;
    uint64_t timedCallbacks, peakRenderMicros, frames, recordingDroppedFrames;
} ADIOHealth;
// Independent atomic counters; not a transactional snapshot.
bool ad_io_health(ADIO *io, ADIOHealth *health);
bool ad_io_failed(ADIO *io);
OSStatus ad_io_install(AudioObjectID device, ADIO *io, AudioDeviceIOProcID *token);
OSStatus ad_io_disable_streams(AudioObjectID device, AudioDeviceIOProcID token,
                               AudioObjectPropertyScope scope, uint32_t count);
#endif

#endif
