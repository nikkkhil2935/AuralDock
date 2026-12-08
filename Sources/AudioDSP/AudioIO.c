#include "AudioDSP.h"

#ifdef __APPLE__
#include <math.h>
#include <mach/mach_time.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

enum { mix = 0, meter = 1, tone = 2 };

struct ADIO {
    ADDSP *dsp;
    ADRecordingRing *recording;
    unsigned mode;
    unsigned outputCount;
    double rate;
    uint32_t toneFrame;
    _Atomic(bool) enabled;
    _Atomic(bool) failed;
    _Atomic(float) peak;
    _Atomic(uint64_t) frames;
    _Atomic(uint64_t) callbacks, invalidBuffers, timestampGaps, missingFrames, overBudget;
    _Atomic(uint64_t) timedCallbacks, peakRenderMicros, timingEpoch;
    uint64_t observedEpoch;
    double expectedSampleTime, microsPerTick;
    bool timestampValid;
};

ADIO *ad_io_create(double rate, unsigned mode, unsigned outputCount) {
    if (!isfinite(rate) || rate < 32000 || rate > 192000 || mode > tone ||
        outputCount == 0 || outputCount > 4) return NULL;
    ADIO *io = calloc(1, sizeof(*io));
    if (!io) return NULL;
    io->mode = mode;
    io->outputCount = outputCount;
    io->rate = rate;
    io->dsp = mode == mix ? ad_dsp_create(rate) : NULL;
    if (mode == mix && !io->dsp) { free(io); return NULL; }
    // The ring is allocated before installing the callback and freed only after
    // the callback is destroyed. A failed optional allocation disables recording only.
    io->recording = mode == mix ? ad_record_create(262144) : NULL;
    atomic_init(&io->enabled, false);
    atomic_init(&io->failed, false);
    atomic_init(&io->peak, 0);
    atomic_init(&io->frames, 0);
    atomic_init(&io->callbacks, 0);
    atomic_init(&io->invalidBuffers, 0);
    atomic_init(&io->timestampGaps, 0);
    atomic_init(&io->missingFrames, 0);
    atomic_init(&io->overBudget, 0);
    atomic_init(&io->timedCallbacks, 0);
    atomic_init(&io->peakRenderMicros, 0);
    atomic_init(&io->timingEpoch, 1);
    mach_timebase_info_data_t base;
    if (mach_timebase_info(&base) == KERN_SUCCESS && base.denom)
        io->microsPerTick = (double)base.numer / (double)base.denom / 1000.0;
    if (!atomic_is_lock_free(&io->callbacks) || !atomic_is_lock_free(&io->timingEpoch)) {
        ad_record_destroy(io->recording); ad_dsp_destroy(io->dsp); free(io); return NULL;
    }
    return io;
}

void ad_io_destroy(ADIO *io) { ad_record_destroy(io->recording); ad_dsp_destroy(io->dsp); free(io); }
void ad_io_enable(ADIO *io, bool enabled) {
    // Invalidate even when no callbacks occur between pause and resume.
    if (!enabled) {
        atomic_store(&io->enabled, false);
        atomic_fetch_add(&io->timingEpoch, 1);
        ad_dsp_flush_delay(io->dsp);
    } else {
        atomic_store(&io->enabled, true);
    }
}
ADDSP *ad_io_dsp(ADIO *io) { return io->dsp; }
float ad_io_peak(ADIO *io) { return atomic_load(&io->peak); }
ADRecordingRing *ad_io_recording(ADIO *io) { return io->recording; }
uint64_t ad_io_frames(ADIO *io) { return atomic_load(&io->frames); }
bool ad_io_failed(ADIO *io) { return atomic_load(&io->failed); }

bool ad_io_health(ADIO *io, ADIOHealth *h) {
    if (!io || !h || io->mode != mix) return false;
    h->callbacks = atomic_load(&io->callbacks);
    h->invalidBuffers = atomic_load(&io->invalidBuffers);
    h->timestampGaps = atomic_load(&io->timestampGaps);
    h->missingFrames = atomic_load(&io->missingFrames);
    h->overBudget = atomic_load(&io->overBudget);
    h->timedCallbacks = atomic_load(&io->timedCallbacks);
    h->peakRenderMicros = atomic_load(&io->peakRenderMicros);
    h->frames = atomic_load(&io->frames);
    h->recordingDroppedFrames = io->recording ? ad_record_dropped(io->recording) : 0;
    return true;
}

static void observe_timing(ADIO *io, const AudioTimeStamp *stamp, uint32_t frames,
                           uint64_t start, uint64_t epoch) {
    if (epoch != atomic_load(&io->timingEpoch)) { io->timestampValid = false; return; }
    if (io->observedEpoch != epoch) {
        io->timestampValid = false; io->observedEpoch = epoch;
    }
    if (stamp && (stamp->mFlags & kAudioTimeStampSampleTimeValid) &&
        isfinite(stamp->mSampleTime) && fabs(stamp->mSampleTime) < 9007199254740992.0) {
        if (io->timestampValid) {
            double gap = stamp->mSampleTime - io->expectedSampleTime;
            // Discontinuities (including backward jumps) are observations, not xruns.
            if (fabs(gap) > 0.5) {
                atomic_fetch_add(&io->timestampGaps, 1);
                if (gap > 0.5 && gap <= io->rate * 2)
                    atomic_fetch_add(&io->missingFrames, (uint64_t)llround(gap));
            }
        }
        io->expectedSampleTime = stamp->mSampleTime + frames;
        io->timestampValid = true;
    } else { io->timestampValid = false; }

    if (io->microsPerTick > 0) {
        double elapsed = (double)(mach_absolute_time() - start) * io->microsPerTick;
        if (isfinite(elapsed) && elapsed >= 0 && elapsed <= 1e9) {
            uint64_t micros = (uint64_t)ceil(elapsed);
            atomic_fetch_add(&io->timedCallbacks, 1);
            if (elapsed > (double)frames * 1e6 / io->rate)
                atomic_fetch_add(&io->overBudget, 1);
            // The audio callback is the sole writer of this monotonic maximum.
            if (micros > atomic_load(&io->peakRenderMicros))
                atomic_store(&io->peakRenderMicros, micros);
        }
    }
}

static void silence(AudioBufferList *output) {
    if (!output) return;
    for (UInt32 i = 0; i < output->mNumberBuffers; ++i) {
        AudioBuffer *buffer = &output->mBuffers[i];
        if (buffer->mData) memset(buffer->mData, 0, buffer->mDataByteSize);
    }
}

static uint32_t float_frames(const AudioBuffer *buffer) {
    uint32_t channels = buffer->mNumberChannels;
    if (!buffer->mData || !channels || channels > 32) return 0;
    uint32_t stride = channels * sizeof(float);
    return buffer->mDataByteSize % stride == 0 ? buffer->mDataByteSize / stride : 0;
}

static uint32_t render_mix(ADIO *io, const AudioBufferList *input, AudioBufferList *output) {
    if (!input || !output || input->mNumberBuffers != 1 ||
        output->mNumberBuffers != io->outputCount || input->mBuffers[0].mNumberChannels != 2) return 0;
    uint32_t frames = float_frames(&input->mBuffers[0]);
    for (UInt32 index = 0; index < output->mNumberBuffers; ++index) {
        AudioBuffer *buffer = &output->mBuffers[index];
        if (buffer->mNumberChannels != 2 || float_frames(buffer) != frames) return 0;
    }
    if (!frames) return 0;
    const AudioBuffer *first = &output->mBuffers[0];
    ad_dsp_render(io->dsp, input->mBuffers[0].mData, first->mData, frames);
    // Publish a current post-DSP peak, not an all-time maximum. No samples leave the callback.
    const float *samples = first->mData;
    float peak = 0;
    for (size_t i = 0; i < (size_t)frames * 2; ++i) {
        if (isfinite(samples[i])) peak = fmaxf(peak, fminf(1, fabsf(samples[i])));
    }
    atomic_store(&io->peak, peak);
    // Record the post-DSP, post-mute playback only, after explicit opt-in.
    if (io->recording) ad_record_write(io->recording, samples, frames);
    for (UInt32 index = 1; index < output->mNumberBuffers; ++index) {
        memcpy(output->mBuffers[index].mData, first->mData, first->mDataByteSize);
    }
    return frames;
}

static OSStatus render(AudioObjectID device, const AudioTimeStamp *now,
                       const AudioBufferList *input, const AudioTimeStamp *inputTime,
                       AudioBufferList *output, const AudioTimeStamp *outputTime, void *context) {
    (void)device; (void)now; (void)inputTime; (void)outputTime;
    ADIO *io = context;
    if (!atomic_load(&io->enabled) || atomic_load(&io->failed)) {
        silence(output);
        return noErr;
    }
    uint64_t start = io->mode == mix ? mach_absolute_time() : 0;
    uint64_t epoch = atomic_load(&io->timingEpoch);
    uint32_t frames = 0;
    if (io->mode == mix) {
        atomic_fetch_add(&io->callbacks, 1);
        frames = render_mix(io, input, output);
    } else if (io->mode == meter && input) {
        silence(output);
        float peak = atomic_load(&io->peak);
        for (UInt32 i = 0; i < input->mNumberBuffers; ++i) {
            const AudioBuffer *buffer = &input->mBuffers[i];
            uint32_t count = float_frames(buffer);
            if (!count) continue;
            const float *values = buffer->mData;
            for (size_t j = 0; j < (size_t)count * buffer->mNumberChannels; ++j) {
                if (isfinite(values[j])) peak = fmaxf(peak, fminf(1, fabsf(values[j])));
            }
            frames = count;
        }
        atomic_store(&io->peak, peak);
    } else if (io->mode == tone && output && output->mNumberBuffers == 1) {
        AudioBuffer *buffer = &output->mBuffers[0];
        frames = float_frames(buffer);
        float *samples = buffer->mData;
        uint32_t length = (uint32_t)(io->rate * 0.45);
        for (uint32_t i = 0; i < frames; ++i) {
            float value = 0;
            if (io->toneFrame < length) {
                double phase = (double)io->toneFrame / io->rate;
                double envelope = fmin(1, fmin(phase, 0.45 - phase) / 0.025);
                value = (float)(0.035 * envelope * sin(phase * 2764.601535159));
                ++io->toneFrame;
            }
            for (uint32_t channel = 0; channel < buffer->mNumberChannels; ++channel) {
                samples[(size_t)i * buffer->mNumberChannels + channel] = value;
            }
        }
    }
    if (!frames) {
        if (io->mode == mix) {
            atomic_fetch_add(&io->invalidBuffers, 1);
            io->timestampValid = false;
        }
        silence(output);
        atomic_store(&io->failed, true);
    } else {
        atomic_fetch_add(&io->frames, frames);
        if (io->mode == mix) observe_timing(io, inputTime, frames, start, epoch);
    }
    return noErr;
}

OSStatus ad_io_install(AudioObjectID device, ADIO *io, AudioDeviceIOProcID *token) {
    return AudioDeviceCreateIOProcID(device, render, io, token);
}

OSStatus ad_io_disable_streams(AudioObjectID device, AudioDeviceIOProcID token,
                               AudioObjectPropertyScope scope, uint32_t count) {
    if (!count || count > 64) return kAudioHardwareIllegalOperationError;
    UInt32 bytes = (UInt32)(offsetof(AudioHardwareIOProcStreamUsage, mStreamIsOn) +
                            count * sizeof(UInt32));
    AudioHardwareIOProcStreamUsage *usage = calloc(1, bytes);
    if (!usage) return kAudioHardwareUnspecifiedError;
    usage->mIOProc = (void *)token;
    usage->mNumberStreams = count;
    AudioObjectPropertyAddress address = {
        kAudioDevicePropertyIOProcStreamUsage, scope, kAudioObjectPropertyElementMain
    };
    OSStatus status = AudioObjectSetPropertyData(device, &address, 0, NULL, bytes, usage);
    if (!status) {
        memset(usage->mStreamIsOn, 0xff, count * sizeof(UInt32));
        status = AudioObjectGetPropertyData(device, &address, 0, NULL, &bytes, usage);
        if (!status && usage->mNumberStreams != count) status = kAudioHardwareIllegalOperationError;
        for (UInt32 i = 0; !status && i < count; ++i) {
            if (usage->mStreamIsOn[i]) status = kAudioHardwareIllegalOperationError;
        }
    }
    free(usage);
    return status;
}
#endif
