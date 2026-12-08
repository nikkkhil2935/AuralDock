#include "AudioDSP.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>

enum { bands = 28, coefficients = 5, parameterCount = bands * coefficients + 1 };
static const double legacyFrequencies[5] = { 80, 250, 1000, 4000, 12000 };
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
    float limiterGain;
    float limiterRelease;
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
    dsp->limiterGain = 1;
    dsp->limiterRelease = (float)(1 - exp(-1 / (sampleRate * 0.05)));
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
    ad_dsp_set_boosted_gain(dsp, isfinite(gain) ? fminf(gain, 1) : 0);
}

void ad_dsp_set_boosted_gain(ADDSP *dsp, float gain) {
    atomic_store_explicit(&dsp->targetGain, isfinite(gain) ? fminf(4, fmaxf(0, gain)) : 0,
                          memory_order_relaxed);
}

bool ad_dsp_set_eq(ADDSP *dsp, const double gains[5], bool bypassed) {
    ADEQFilter filters[5];
    double headroom = 0;
    for (size_t i = 0; i < 5; ++i) {
        if (!isfinite(gains[i]) || fabs(gains[i]) > 12) return false;
        filters[i] = (ADEQFilter){ 0, legacyFrequencies[i], gains[i], 1.1 };
        headroom += fmax(0, gains[i]);
    }
    return ad_dsp_set_filters(dsp, filters, 5, -headroom, bypassed);
}

// Biquad coefficients for a peaking filter or an RBJ shelving filter.
static void coefficients_for(ADEQFilter filter, double sampleRate, float out[5]) {
    double w = 2 * pi * filter.frequency / sampleRate;
    double c = cos(w);
    double a = pow(10, filter.gain / 40);
    double alpha = sin(w) / (2 * filter.quality);
    double beta = 2 * sqrt(a) * alpha;
    double b0, b1, b2, a0, a1, a2;
    if (filter.kind == 1) {
        b0 = a * ((a + 1) - (a - 1) * c + beta);
        b1 = 2 * a * ((a - 1) - (a + 1) * c);
        b2 = a * ((a + 1) - (a - 1) * c - beta);
        a0 = (a + 1) + (a - 1) * c + beta;
        a1 = -2 * ((a - 1) + (a + 1) * c);
        a2 = (a + 1) + (a - 1) * c - beta;
    } else if (filter.kind == 2) {
        b0 = a * ((a + 1) + (a - 1) * c + beta);
        b1 = -2 * a * ((a - 1) + (a + 1) * c);
        b2 = a * ((a + 1) + (a - 1) * c - beta);
        a0 = (a + 1) - (a - 1) * c + beta;
        a1 = 2 * ((a - 1) - (a + 1) * c);
        a2 = (a + 1) - (a - 1) * c - beta;
    } else {
        b0 = 1 + alpha * a;
        b1 = -2 * c;
        b2 = 1 - alpha * a;
        a0 = 1 + alpha / a;
        a1 = b1;
        a2 = 1 - alpha / a;
    }
    out[0] = (float)(b0 / a0);
    out[1] = (float)(b1 / a0);
    out[2] = (float)(b2 / a0);
    out[3] = (float)(a1 / a0);
    out[4] = (float)(a2 / a0);
}

bool ad_dsp_set_filters(ADDSP *dsp, const ADEQFilter *filters, size_t count, double preamp, bool bypassed) {
    if (count > bands || (count && !filters) || !isfinite(preamp) || preamp < -60 || preamp > 12) return false;
    float parameters[parameterCount] = {0};
    for (size_t i = 0; i < bands; ++i) {
        float *out = &parameters[i * coefficients];
        out[0] = 1;
        if (i >= count) continue;
        ADEQFilter filter = filters[i];
        if (filter.kind < 0 || filter.kind > 2 ||
            !(filter.frequency >= 10 && filter.frequency <= 24000) ||
            !(fabs(filter.gain) <= 24) || !(filter.quality >= 0.1 && filter.quality <= 18)) return false;
        if (!bypassed && filter.gain != 0 && filter.frequency < 0.49 * dsp->sampleRate) {
            coefficients_for(filter, dsp->sampleRate, out);
            if (fabsf(out[4]) >= 1 || 1.0 + out[3] + out[4] <= 0 || 1.0 - out[3] + out[4] <= 0) {
                return false;
            }
        }
    }
    parameters[parameterCount - 1] = bypassed ? 1 : (float)pow(10, preamp / 20);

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
        if (c[0] == 1 && c[1] == 0 && c[2] == 0) continue;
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
        float stereo[2];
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
            stereo[channel] = isfinite(processed) ? processed * dsp->gain : 0;
        }
        float peak = fmaxf(fabsf(stereo[0]), fabsf(stereo[1]));
        float allowed = peak > 1 ? 1 / peak : 1;
        if (allowed < dsp->limiterGain) dsp->limiterGain = allowed;
        else dsp->limiterGain += (allowed - dsp->limiterGain) * dsp->limiterRelease;
        for (size_t channel = 0; channel < 2; ++channel) {
            output[frame * 2 + channel] = fmaxf(-1, fminf(1, stereo[channel] * dsp->limiterGain));
        }
        if (dsp->blendFrames > 0 && --dsp->blendFrames == 0) dsp->current = dsp->next;
    }
}
