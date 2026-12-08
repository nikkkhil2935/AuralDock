#ifndef AURALDOCK_AUDIO_DSP_H
#define AURALDOCK_AUDIO_DSP_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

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

#ifdef __APPLE__
#include <CoreAudio/CoreAudio.h>

typedef struct ADIO ADIO;

ADIO *ad_io_create(double sampleRate, unsigned mode, unsigned outputCount);
void ad_io_destroy(ADIO *io);
void ad_io_enable(ADIO *io, bool enabled);
ADDSP *ad_io_dsp(ADIO *io);
float ad_io_peak(ADIO *io);
ADRecordingRing *ad_io_recording(ADIO *io);
uint64_t ad_io_frames(ADIO *io);
bool ad_io_failed(ADIO *io);
OSStatus ad_io_install(AudioObjectID device, ADIO *io, AudioDeviceIOProcID *token);
OSStatus ad_io_disable_streams(AudioObjectID device, AudioDeviceIOProcID token,
                               AudioObjectPropertyScope scope, uint32_t count);
#endif

#endif
