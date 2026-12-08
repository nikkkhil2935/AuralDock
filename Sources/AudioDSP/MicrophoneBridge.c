#include "AudioDSP.h"
#ifdef __APPLE__
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct ADMicBridge {
    ADMicDSP *dsp;
    ADRecordingRing *ring;
    uint32_t channels;
    _Atomic(bool) enabled, failed;
    _Atomic(uint64_t) inFrames, outFrames;
    _Atomic(float) rawPeak, cleanPeak;
};
ADMicBridge *ad_mic_bridge_create(double rate, uint32_t channels) {
    if (channels != 1 && channels != 2) return NULL;
    ADMicBridge *b = calloc(1, sizeof(*b));
    if (!b) return NULL;
    b->dsp = ad_mic_create(rate);
    b->ring = ad_record_create(8192);
    b->channels = channels;
    atomic_init(&b->enabled, false); atomic_init(&b->failed, false);
    atomic_init(&b->inFrames, 0); atomic_init(&b->outFrames, 0);
    atomic_init(&b->rawPeak, 0); atomic_init(&b->cleanPeak, 0);
    if (!b->dsp || !b->ring || !ad_record_start(b->ring) ||
        !atomic_is_lock_free(&b->enabled) || !atomic_is_lock_free(&b->failed) ||
        !atomic_is_lock_free(&b->inFrames) || !atomic_is_lock_free(&b->outFrames) ||
        !atomic_is_lock_free(&b->rawPeak) || !atomic_is_lock_free(&b->cleanPeak)) {
        ad_mic_bridge_destroy(b); return NULL;
    }
    return b;
}
void ad_mic_bridge_destroy(ADMicBridge *b) {
    if (b) { ad_record_destroy(b->ring); ad_mic_destroy(b->dsp); free(b); }
}
void ad_mic_bridge_enable(ADMicBridge *b, bool on) {
    atomic_store(&b->enabled, on);
    if (!on) ad_record_stop(b->ring);
}
bool ad_mic_bridge_strength(ADMicBridge *b, float strength) { return ad_mic_set_strength(b->dsp, strength); }
bool ad_mic_bridge_failed(ADMicBridge *b) { return atomic_load(&b->failed); }
uint64_t ad_mic_bridge_input_frames(ADMicBridge *b) { return atomic_load(&b->inFrames); }
uint64_t ad_mic_bridge_output_frames(ADMicBridge *b) { return atomic_load(&b->outFrames); }
float ad_mic_bridge_raw_peak(ADMicBridge *b) { return atomic_load(&b->rawPeak); }
float ad_mic_bridge_clean_peak(ADMicBridge *b) { return atomic_load(&b->cleanPeak); }

static void zero(AudioBufferList *out) {
    if (!out) return;
    for (UInt32 i = 0; i < out->mNumberBuffers; ++i) {
        AudioBuffer *buffer = &out->mBuffers[i];
        if (buffer->mData) memset(buffer->mData, 0, buffer->mDataByteSize);
    }
}
static uint32_t count(const AudioBufferList *list, uint32_t channels) {
    if (!list || list->mNumberBuffers != 1) return 0;
    const AudioBuffer *buf = &list->mBuffers[0];
    if (!buf->mData || buf->mNumberChannels != channels ||
        buf->mDataByteSize % (channels * sizeof(float))) return 0;
    uint32_t frames = buf->mDataByteSize / (channels * sizeof(float));
    return frames <= 8192 ? frames : 0;
}
static float safe(float x) { return isfinite(x) ? fminf(1, fmaxf(-1, x)) : 0; }
static OSStatus capture(AudioObjectID dev, const AudioTimeStamp *now, const AudioBufferList *in,
                        const AudioTimeStamp *it, AudioBufferList *out, const AudioTimeStamp *ot, void *ctx) {
    (void)dev; (void)now; (void)it; (void)ot;
    ADMicBridge *b = ctx;
    zero(out);
    if (!atomic_load(&b->enabled) || atomic_load(&b->failed)) return noErr;
    uint32_t frames = count(in, b->channels);
    if (!frames) { atomic_store(&b->failed, true); return noErr; }
    const float *samples = in->mBuffers[0].mData;
    float rawPeak = 0, cleanPeak = 0;
    for (uint32_t offset = 0; offset < frames;) {
        float mono[256], clean[256], stereo[512];
        uint32_t n = frames - offset > 256 ? 256 : frames - offset;
        for (uint32_t i = 0; i < n; ++i) {
            uint32_t index = (offset + i) * b->channels;
            mono[i] = safe(samples[index]);
            if (b->channels == 2) mono[i] = 0.5f * (mono[i] + safe(samples[index + 1]));
            rawPeak = fmaxf(rawPeak, fabsf(mono[i]));
        }
        ad_mic_render(b->dsp, mono, clean, n);
        for (uint32_t i = 0; i < n; ++i) {
            cleanPeak = fmaxf(cleanPeak, fabsf(clean[i]));
            stereo[i*2] = stereo[i*2+1] = clean[i];
        }
        if (ad_record_write(b->ring, stereo, n) != n) {
            if (atomic_load(&b->enabled)) atomic_store(&b->failed, true);
            return noErr;
        }
        offset += n;
    }
    atomic_store(&b->rawPeak, rawPeak);
    atomic_store(&b->cleanPeak, cleanPeak);
    atomic_fetch_add(&b->inFrames, frames);
    return noErr;
}
static OSStatus deliver(AudioObjectID dev, const AudioTimeStamp *now, const AudioBufferList *in,
                        const AudioTimeStamp *it, AudioBufferList *out, const AudioTimeStamp *ot, void *ctx) {
    (void)dev; (void)now; (void)in; (void)it; (void)ot;
    ADMicBridge *b = ctx;
    zero(out);
    if (!atomic_load(&b->enabled) || atomic_load(&b->failed)) return noErr;
    uint32_t frames = count(out, 2);
    if (!frames) { atomic_store(&b->failed, true); return noErr; }
    float *samples = out->mBuffers[0].mData;
    size_t n = ad_record_read(b->ring, samples, frames);
    if (!atomic_load(&b->enabled) || atomic_load(&b->failed)) { zero(out); return noErr; }
    atomic_fetch_add(&b->outFrames, n);
    return noErr;
}
OSStatus ad_mic_bridge_install_input(AudioObjectID device, ADMicBridge *b, AudioDeviceIOProcID *token) {
    return AudioDeviceCreateIOProcID(device, capture, b, token);
}
OSStatus ad_mic_bridge_install_output(AudioObjectID device, ADMicBridge *b, AudioDeviceIOProcID *token) {
    return AudioDeviceCreateIOProcID(device, deliver, b, token);
}
#endif
