#include "AudioDSP.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>

enum { bands = 5, coefficients = 5, parameterCount = bands * coefficients + 1 };
static const double frequencies[bands] = { 80, 250, 1000, 4000, 12000 };
static const double pi = 3.14159265358979323846;

typedef struct {
    float values[parameterCount];
    float history[bands][2][2];
} FilterBank;

struct ADDSP {
    double sampleRate;
    unsigned rampFrames;
    unsigned gainFrames;
    unsigned blendFrames;
    float gain;
    float gainDestination;
    _Atomic(float) targetGain;
    _Atomic(uint32_t) version;
    _Atomic(float) parameters[parameterCount];
    uint32_t seenVersion;
    FilterBank current;
    FilterBank next;
};

ADDSP *ad_dsp_create(double sampleRate) {
    if (!isfinite(sampleRate) || sampleRate < 32000 || sampleRate > 192000) return NULL;
    ADDSP *dsp = calloc(1, sizeof(*dsp));
    if (!dsp) return NULL;
    dsp->sampleRate = sampleRate;
    dsp->rampFrames = (unsigned)(sampleRate * 0.025);
    atomic_init(&dsp->targetGain, 0);
    atomic_init(&dsp->version, 0);
    for (size_t i = 0; i < parameterCount; ++i) {
        float value = (i % coefficients == 0) ? 1 : 0;
        atomic_init(&dsp->parameters[i], value);
        dsp->current.values[i] = value;
    }
    if (!atomic_is_lock_free(&dsp->targetGain) || !atomic_is_lock_free(&dsp->version)) {
        free(dsp);
        return NULL;
    }
    return dsp;
}

void ad_dsp_destroy(ADDSP *dsp) { free(dsp); }

void ad_dsp_set_gain(ADDSP *dsp, float gain) {
    atomic_store_explicit(&dsp->targetGain, isfinite(gain) ? fminf(1, fmaxf(0, gain)) : 0,
                          memory_order_relaxed);
}

bool ad_dsp_set_eq(ADDSP *dsp, const double gains[5], bool bypassed) {
    float parameters[parameterCount] = {0};
    double headroom = 0;
    for (size_t i = 0; i < bands; ++i) {
        if (!isfinite(gains[i]) || fabs(gains[i]) > 12) return false;
        double db = bypassed ? 0 : gains[i];
        float *c = &parameters[i * coefficients];
        if (db == 0) {
            c[0] = 1;
            continue;
        }
        double w = 2 * pi * frequencies[i] / dsp->sampleRate;
        double a = pow(10, db / 40);
        double alpha = sin(w) / 2.2;
        double a0 = 1 + alpha / a;
        c[0] = (float)((1 + alpha * a) / a0);
        c[1] = (float)(-2 * cos(w) / a0);
        c[2] = (float)((1 - alpha * a) / a0);
        c[3] = c[1];
        c[4] = (float)((1 - alpha / a) / a0);
        headroom += fmax(0, db);
    }
    parameters[parameterCount - 1] = (float)pow(10, -headroom / 20);

    // One control-thread writer. The callback never waits for publication.
    atomic_fetch_add_explicit(&dsp->version, 1, memory_order_seq_cst);
    for (size_t i = 0; i < parameterCount; ++i) {
        atomic_store_explicit(&dsp->parameters[i], parameters[i], memory_order_seq_cst);
    }
    atomic_fetch_add_explicit(&dsp->version, 1, memory_order_seq_cst);
    return true;
}

static void read_parameters(ADDSP *dsp) {
    if (dsp->blendFrames != 0) return;
    uint32_t version = atomic_load_explicit(&dsp->version, memory_order_seq_cst);
    if ((version & 1) || version == dsp->seenVersion) return;
    FilterBank next = {0};
    for (size_t i = 0; i < parameterCount; ++i) {
        next.values[i] = atomic_load_explicit(&dsp->parameters[i], memory_order_seq_cst);
    }
    if (version != atomic_load_explicit(&dsp->version, memory_order_seq_cst)) return;
    dsp->next = next;
    dsp->seenVersion = version;
    dsp->blendFrames = dsp->rampFrames;
}

static float filter(FilterBank *bank, float sample, size_t channel) {
    sample *= bank->values[parameterCount - 1];
    for (size_t i = 0; i < bands; ++i) {
        const float *c = &bank->values[i * coefficients];
        if (c[0] == 1 && c[1] == 0) continue;
        float *history = bank->history[i][channel];
        float output = sample * c[0] + history[0];
        history[0] = sample * c[1] - output * c[3] + history[1];
        history[1] = sample * c[2] - output * c[4];
        if (fabsf(history[0]) < 1e-20f) history[0] = 0;
        if (fabsf(history[1]) < 1e-20f) history[1] = 0;
        sample = output;
    }
    return sample;
}

void ad_dsp_render(ADDSP *dsp, const float *input, float *output, size_t frames) {
    read_parameters(dsp);
    float target = atomic_load_explicit(&dsp->targetGain, memory_order_relaxed);
    if (dsp->gainDestination != target) {
        dsp->gainDestination = target;
        dsp->gainFrames = dsp->rampFrames;
    }
    for (size_t frame = 0; frame < frames; ++frame) {
        if (dsp->gainFrames > 0) {
            dsp->gain += (dsp->gainDestination - dsp->gain) / (float)dsp->gainFrames--;
        }
        for (size_t channel = 0; channel < 2; ++channel) {
            size_t index = frame * 2 + channel;
            float sample = isfinite(input[index]) ? fmaxf(-1, fminf(1, input[index])) : 0;
            float processed = filter(&dsp->current, sample, channel);
            if (dsp->blendFrames > 0) {
                float transition = 1 - (float)dsp->blendFrames / (float)dsp->rampFrames;
                processed += (filter(&dsp->next, sample, channel) - processed) * transition;
            }
            output[index] = fmaxf(-1, fminf(1, processed * dsp->gain));
        }
        if (dsp->blendFrames > 0 && --dsp->blendFrames == 0) dsp->current = dsp->next;
    }
}
