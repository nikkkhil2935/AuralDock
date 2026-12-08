#include "AudioDSP.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>

enum { bands = AD_EQ_MAX_FILTERS, coefficients = 5, parameterCount = bands * coefficients + 1 };
static const double legacyFrequencies[5] = { 80, 250, 1000, 4000, 12000 };
static const double pi = 3.14159265358979323846;

typedef struct {
    double values[parameterCount];
    double history[bands][2][2];
    size_t activeCount;
} FilterBank;

struct ADDSP {
    double sampleRate;
    unsigned rampFrames;
    unsigned gainFrames;
    unsigned blendFrames;
    float gain;
    float gainDestination;
    double limiterGain;
    double limiterRelease;
    _Atomic(float) targetGain;
    // Packed mode and strength are published atomically by the control thread.
    _Atomic(uint32_t) voiceTarget;
    _Atomic(uint32_t) normalizationTarget;
    _Atomic(uint32_t) spatialTarget;
    _Atomic(uint32_t) bassTarget;
    _Atomic(uint32_t) balanceTarget;
    _Atomic(uint32_t) monoTarget;
    _Atomic(uint32_t) listeningTarget;
    _Atomic(uint32_t) delayTarget, delayEpoch;
    uint32_t delaySeenEpoch;
    size_t delayCapacity, delayFrames, delayWrite, delayValid;
    float *delaySamples;
    unsigned delayFade, delayFadeLength;
    bool delayWasMuted;
    _Atomic(uint64_t) listeningVersion, listeningFrames, listeningActive, listeningLimited, listeningEnergy;
    _Atomic(float) listeningPeak;
    // Stereo-to-stereo matrix, row major; identity by default.
    float monoMatrix[4], monoDestination[4];
    unsigned monoRampFrames;
    float channelGain[2], channelDestination[2];
    unsigned channelRampFrames;
    double bassLow[2][2], bassSub[2][2];
    double bassSmooth, bassAlpha, bassSubAlpha;
    double bassAmount, subAmount;
    double bassProtection, bassRelease;
    double spatialWidth, spatialCrossfeed, spatialAmbience, spatialSmooth;
    float spatialLow, spatialAlpha;
    float spatialDelay[4096];
    unsigned spatialIndex, spatialDelayFrames;
    float normEnergy, normGain, normBlend;
    float normMeterAttack, normMeterRelease, normGainAttack, normGainRelease;
    float voiceLow[2], voiceHigh[2];
    float voiceLowAlpha, voiceHighAlpha;
    float voiceAttack, voiceRelease, voiceSmoothing;
    float voiceEnvelope, voiceGate;
    float voiceBassCut, voicePresence, voiceTrebleCut, voiceSideCut, voiceReduction;
    _Atomic(uint32_t) version;
    _Atomic(double) parameters[parameterCount];
    uint32_t seenVersion;
    FilterBank current;
    FilterBank next;
};

ADDSP *ad_dsp_create(double sampleRate) {
    if (!isfinite(sampleRate) || sampleRate < 32000 || sampleRate > 192000) return NULL;
    ADDSP *dsp = calloc(1, sizeof(*dsp));
    if (!dsp) return NULL;
    dsp->sampleRate = sampleRate;
    // Reserve at most 1,536,008 bytes at 192 kHz. No callback allocation.
    dsp->delayCapacity = (size_t)ceil(sampleRate) + 1;
    dsp->delaySamples = calloc(dsp->delayCapacity * 2, sizeof(float));
    // A failed optional allocation disables nonzero delay, not the mixer.
    dsp->delayFadeLength = (unsigned)fmax(1, sampleRate * 0.005);
    atomic_init(&dsp->delayTarget, 0);
    atomic_init(&dsp->delayEpoch, 0);
    dsp->rampFrames = (unsigned)(sampleRate * 0.025);
    dsp->limiterGain = 1;
    dsp->limiterRelease = 1 - exp(-1 / (sampleRate * 0.05));
    atomic_init(&dsp->targetGain, 0);
    atomic_init(&dsp->voiceTarget, 0);
    atomic_init(&dsp->normalizationTarget, 0);
    atomic_init(&dsp->spatialTarget, 0);
    atomic_init(&dsp->bassTarget, 0);
    atomic_init(&dsp->balanceTarget, (1000u << 16) | 1000u);
    atomic_init(&dsp->monoTarget, 0);
    atomic_init(&dsp->listeningTarget, 0);
    atomic_init(&dsp->listeningVersion, 0);
    atomic_init(&dsp->listeningFrames, 0);
    atomic_init(&dsp->listeningActive, 0);
    atomic_init(&dsp->listeningLimited, 0);
    atomic_init(&dsp->listeningEnergy, 0);
    atomic_init(&dsp->listeningPeak, 0);
    dsp->monoMatrix[0] = dsp->monoMatrix[3] = 1;
    dsp->monoDestination[0] = dsp->monoDestination[3] = 1;
    dsp->channelGain[0] = dsp->channelGain[1] = 1;
    dsp->channelDestination[0] = dsp->channelDestination[1] = 1;
    dsp->bassSmooth = 1 - exp(-1 / (sampleRate * 0.025));
    dsp->bassAlpha = 1 - exp(-2 * pi * 100 / sampleRate);
    dsp->bassSubAlpha = 1 - exp(-2 * pi * 45 / sampleRate);
    dsp->bassProtection = 1;
    dsp->bassRelease = 1 - exp(-1 / (sampleRate * 0.12));
    dsp->spatialWidth = 1;
    dsp->spatialAlpha = (float)(1 - exp(-2 * pi * 700 / sampleRate));
    dsp->spatialSmooth = 1 - exp(-1 / (sampleRate * 0.025));
    dsp->spatialDelayFrames = (unsigned)lround(sampleRate * 0.012);
    dsp->normGain = 1;
    dsp->normMeterAttack = (float)(1 - exp(-1 / (sampleRate * 0.075)));
    dsp->normMeterRelease = (float)(1 - exp(-1 / (sampleRate * 0.6)));
    dsp->normGainAttack = (float)(1 - exp(-1 / (sampleRate * 0.06)));
    dsp->normGainRelease = (float)(1 - exp(-1 / (sampleRate * 1.2)));
    dsp->voiceLowAlpha = (float)(1 - exp(-2 * pi * 180 / sampleRate));
    dsp->voiceHighAlpha = (float)(1 - exp(-2 * pi * 4400 / sampleRate));
    dsp->voiceAttack = (float)(1 - exp(-1 / (sampleRate * 0.004)));
    dsp->voiceRelease = (float)(1 - exp(-1 / (sampleRate * 0.14)));
    dsp->voiceSmoothing = (float)(1 - exp(-1 / (sampleRate * 0.025)));
    dsp->voiceGate = 1;
    atomic_init(&dsp->version, 0);
    for (size_t i = 0; i < parameterCount; ++i) {
        double value = (i % coefficients == 0) ? 1 : 0;
        atomic_init(&dsp->parameters[i], value);
        dsp->current.values[i] = value;
    }
    if (!atomic_is_lock_free(&dsp->parameters[0]) || !atomic_is_lock_free(&dsp->targetGain) || !atomic_is_lock_free(&dsp->version) || !atomic_is_lock_free(&dsp->voiceTarget) || !atomic_is_lock_free(&dsp->normalizationTarget) || !atomic_is_lock_free(&dsp->spatialTarget) || !atomic_is_lock_free(&dsp->bassTarget) || !atomic_is_lock_free(&dsp->balanceTarget) || !atomic_is_lock_free(&dsp->monoTarget) || !atomic_is_lock_free(&dsp->listeningTarget) || !atomic_is_lock_free(&dsp->listeningVersion) || !atomic_is_lock_free(&dsp->listeningFrames) || !atomic_is_lock_free(&dsp->listeningActive) || !atomic_is_lock_free(&dsp->listeningLimited) || !atomic_is_lock_free(&dsp->listeningEnergy) || !atomic_is_lock_free(&dsp->listeningPeak) || !atomic_is_lock_free(&dsp->delayTarget) || !atomic_is_lock_free(&dsp->delayEpoch)) {
        free(dsp->delaySamples);
        free(dsp);
        return NULL;
    }
    return dsp;
}

void ad_dsp_destroy(ADDSP *dsp) { if (dsp) { free(dsp->delaySamples); free(dsp); } }

void ad_dsp_set_gain(ADDSP *dsp, float gain) {
    ad_dsp_set_boosted_gain(dsp, isfinite(gain) ? fminf(gain, 1) : 0);
}

void ad_dsp_set_boosted_gain(ADDSP *dsp, float gain) {
    float next = isfinite(gain) ? fminf(4, fmaxf(0, gain)) : 0;
    float previous = atomic_exchange_explicit(&dsp->targetGain, next, memory_order_relaxed);
    // Even a mute/unmute between callbacks must invalidate queued audio.
    if ((previous == 0) != (next == 0)) ad_dsp_flush_delay(dsp);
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
static void coefficients_for(ADEQFilter filter, double sampleRate, double out[5]) {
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
    out[0] = (b0 / a0);
    out[1] = (b1 / a0);
    out[2] = (b2 / a0);
    out[3] = (a1 / a0);
    out[4] = (a2 / a0);
}

bool ad_dsp_set_filters(ADDSP *dsp, const ADEQFilter *filters, size_t count, double preamp, bool bypassed) {
    if (!dsp || count > bands || (count && !filters) || !isfinite(preamp) || preamp < -60 || preamp > 12) return false;
    double parameters[parameterCount] = {0};
    size_t active = 0;
    for (size_t i = 0; i < bands; ++i) parameters[i * coefficients] = 1;
    for (size_t i = 0; i < count; ++i) {
        ADEQFilter filter = filters[i];
        if (filter.kind < 0 || filter.kind > 2 ||
            !(filter.frequency >= 10 && filter.frequency <= 24000) ||
            !(fabs(filter.gain) <= 24) || !(filter.quality >= 0.1 && filter.quality <= 18)) return false;
        if (!bypassed && filter.gain != 0 && filter.frequency < 0.49 * dsp->sampleRate) {
            double *out = &parameters[active++ * coefficients];
            coefficients_for(filter, dsp->sampleRate, out);
            if (!isfinite(out[0]) || !isfinite(out[1]) || !isfinite(out[2]) || !isfinite(out[3]) || !isfinite(out[4]) ||
                fabs(out[4]) >= 1 || 1.0 + out[3] + out[4] <= 0 || 1.0 - out[3] + out[4] <= 0) {
                return false;
            }
        }
    }
    parameters[parameterCount - 1] = bypassed ? 1 : pow(10, preamp / 20);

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
    for (size_t i = 0; i < bands; ++i) {
        const double *c = &next.values[i * coefficients];
        if (c[0] != 1 || c[1] != 0 || c[2] != 0) next.activeCount = i + 1;
    }
    dsp->next = next;
    dsp->seenVersion = version;
    dsp->blendFrames = dsp->rampFrames;
}

static float filter(FilterBank *bank, float sample, size_t channel) {
    double value = sample * bank->values[parameterCount - 1];
    for (size_t i = 0; i < bank->activeCount; ++i) {
        const double *c = &bank->values[i * coefficients];
        if (c[0] == 1 && c[1] == 0 && c[2] == 0) continue;
        double *history = bank->history[i][channel];
        double output = value * c[0] + history[0];
        history[0] = value * c[1] - output * c[3] + history[1];
        history[1] = value * c[2] - output * c[4];
        if (!isfinite(output) || !isfinite(history[0]) || !isfinite(history[1])) {
            history[0] = history[1] = 0; value = 0; continue;
        }
        if (fabs(history[0]) < 1e-20) history[0] = 0;
        if (fabs(history[1]) < 1e-20) history[1] = 0;
        value = output;
    }
    return (float)value;
}

bool ad_dsp_set_voice_clarity(ADDSP *dsp, uint32_t mode, float strength) {
    if (!dsp || mode > 3 || !isfinite(strength) || strength < 0 || strength > 1) return false;
    uint32_t quantized = (uint32_t)lroundf(strength * 1000);
    atomic_store_explicit(&dsp->voiceTarget, mode ? (mode << 16) | quantized : 0, memory_order_relaxed);
    return true;
}

// A linked stereo speech-band shaper and soft downward expander.
// It never separates speakers or identifies voices, and it never boosts quiet noise.
static void voice_frame(ADDSP *dsp, float x[2], uint32_t mode, float strength) {
    const float bass[] = {0, 0.55f, 0.35f, 0.75f};
    const float presence[] = {0, 0.28f, 0.32f, 0.18f};
    const float treble[] = {0, 0.20f, 0.10f, 0.48f};
    const float side[] = {0, 0, 0.45f, 0};
    const float reduction[] = {0, 0.25f, 0.15f, 0.60f};
    float alpha = dsp->voiceSmoothing;
    dsp->voiceBassCut += (bass[mode] * strength - dsp->voiceBassCut) * alpha;
    dsp->voicePresence += (presence[mode] * strength - dsp->voicePresence) * alpha;
    dsp->voiceTrebleCut += (treble[mode] * strength - dsp->voiceTrebleCut) * alpha;
    dsp->voiceSideCut += (side[mode] * strength - dsp->voiceSideCut) * alpha;
    dsp->voiceReduction += (reduction[mode] * strength - dsp->voiceReduction) * alpha;

    // Keep the disabled path sample-identical after its short smoothing tail.
    if (!strength && dsp->voiceBassCut + dsp->voicePresence + dsp->voiceTrebleCut +
        dsp->voiceSideCut + dsp->voiceReduction < 0.00001f) {
        dsp->voiceBassCut = dsp->voicePresence = dsp->voiceTrebleCut = 0;
        dsp->voiceSideCut = dsp->voiceReduction = dsp->voiceEnvelope = 0;
        dsp->voiceGate = 1;
        for (size_t ch = 0; ch < 2; ++ch) dsp->voiceLow[ch] = dsp->voiceHigh[ch] = 0;
        return;
    }

    float speech[2];
    for (size_t ch = 0; ch < 2; ++ch) {
        dsp->voiceLow[ch] += (x[ch] - dsp->voiceLow[ch]) * dsp->voiceLowAlpha;
        dsp->voiceHigh[ch] += (x[ch] - dsp->voiceHigh[ch]) * dsp->voiceHighAlpha;
        speech[ch] = dsp->voiceHigh[ch] - dsp->voiceLow[ch];
        x[ch] += speech[ch] * dsp->voicePresence - dsp->voiceLow[ch] * dsp->voiceBassCut
                 - (x[ch] - dsp->voiceHigh[ch]) * dsp->voiceTrebleCut;
    }
    float detector = fmaxf(fabsf(speech[0]), fabsf(speech[1]));
    dsp->voiceEnvelope += (detector - dsp->voiceEnvelope) *
        (detector > dsp->voiceEnvelope ? dsp->voiceAttack : dsp->voiceRelease);
    // Soft knee from about -50 dBFS to -30 dBFS; no hard noise gate.
    float open = fminf(1, fmaxf(0, (dsp->voiceEnvelope - 0.0032f) / 0.0284f));
    float gate = 1 - dsp->voiceReduction * (1 - open);
    dsp->voiceGate += (gate - dsp->voiceGate) *
        (gate > dsp->voiceGate ? dsp->voiceAttack : dsp->voiceRelease);
    // Dialogue mode attenuates stereo side content only in the speech band.
    float bandSide = 0.5f * (speech[0] - speech[1]) * dsp->voiceSideCut;
    x[0] = (x[0] - bandSide) * dsp->voiceGate;
    x[1] = (x[1] + bandSide) * dsp->voiceGate;
}

bool ad_dsp_set_normalization(ADDSP *dsp, bool enabled, float targetDBFS) {
    if (!dsp || !isfinite(targetDBFS) || targetDBFS < -30 || targetDBFS > -12) return false;
    uint32_t target = (uint32_t)lroundf((targetDBFS + 30) * 100);
    atomic_store_explicit(&dsp->normalizationTarget, enabled ? 0x80000000u | target : 0, memory_order_relaxed);
    return true;
}

// Stereo-linked RMS leveler: bounded gain, silence gate, no lookahead or allocation.
// Runs before the user volume and final limiter so a muted app remains muted.
static void normalize_frame(ADDSP *dsp, float x[2], bool enabled, float target) {
    dsp->normBlend += ((enabled ? 1.0f : 0.0f) - dsp->normBlend) * dsp->voiceSmoothing;
    if (!enabled && dsp->normBlend < 0.00001f) {
        dsp->normBlend = dsp->normEnergy = 0;
        dsp->normGain = 1;
        return;
    }
    float energy = 0.5f * (x[0] * x[0] + x[1] * x[1]);
    dsp->normEnergy += (energy - dsp->normEnergy) *
        (energy > dsp->normEnergy ? dsp->normMeterAttack : dsp->normMeterRelease);
    // Do not amplify silence or very quiet background noise. Max boost +6 dB,
    // attenuation up to -12 dB, with slower recovery to avoid pumping.
    float desired = 1;
    if (enabled && dsp->normEnergy > 0.0001f) {
        desired = fminf(2, fmaxf(0.25f, target / sqrtf(dsp->normEnergy)));
    }
    dsp->normGain += (desired - dsp->normGain) *
        (desired < dsp->normGain ? dsp->normGainAttack : dsp->normGainRelease);
    float gain = 1 + (dsp->normGain - 1) * dsp->normBlend;
    x[0] *= gain;
    x[1] *= gain;
}

bool ad_dsp_set_spatial(ADDSP *dsp, bool enabled, float width, float crossfeed, float ambience) {
    if (!dsp || !isfinite(width) || width < 0.5f || width > 1.8f ||
        !isfinite(crossfeed) || crossfeed < 0 || crossfeed > 1 ||
        !isfinite(ambience) || ambience < 0 || ambience > 1) return false;
    uint32_t w = (uint32_t)lroundf((width - 0.5f) / 1.3f * 1000);
    uint32_t c = (uint32_t)lroundf(crossfeed * 1000);
    uint32_t a = (uint32_t)lroundf(ambience * 1000);
    atomic_store_explicit(&dsp->spatialTarget, enabled ? (1u << 30) | (w << 20) | (c << 10) | a : 0,
                          memory_order_relaxed);
    return true;
}

// Frequency-dependent crossfeed and short, side-only ambience. The mid signal
// remains unchanged so summing the result to mono preserves the original center.
// No feedback, no HRTF claims, no callback allocation or external audio capture.
static void spatial_frame(ADDSP *dsp, float x[2], float width, float crossfeed, float ambience) {
    // Float smoothing can stall before the width reaches the bypass threshold.
    double alpha = dsp->spatialSmooth;
    dsp->spatialWidth += (width - dsp->spatialWidth) * alpha;
    dsp->spatialCrossfeed += (crossfeed - dsp->spatialCrossfeed) * alpha;
    dsp->spatialAmbience += (ambience - dsp->spatialAmbience) * alpha;
    if (fabs(dsp->spatialWidth - width) < 0.00001) dsp->spatialWidth = width;
    if (fabs(dsp->spatialCrossfeed - crossfeed) < 0.00001) dsp->spatialCrossfeed = crossfeed;
    if (fabs(dsp->spatialAmbience - ambience) < 0.00001) dsp->spatialAmbience = ambience;

    float mid = x[0] * 0.5f + x[1] * 0.5f;
    float side = x[0] * 0.5f - x[1] * 0.5f;
    // Warm the history even when bypassed so enabling never plays stale audio.
    // Bound internal state independently of preceding EQ boosts.
    float bounded = fminf(8, fmaxf(-8, side));
    dsp->spatialLow += (bounded - dsp->spatialLow) * dsp->spatialAlpha;
    float highSide = bounded - dsp->spatialLow;
    unsigned read = (dsp->spatialIndex + 4096 - dsp->spatialDelayFrames) % 4096;
    float delayed = dsp->spatialDelay[read];
    dsp->spatialDelay[dsp->spatialIndex] = highSide;
    dsp->spatialIndex = (dsp->spatialIndex + 1) % 4096;
    if (dsp->spatialWidth == 1 && dsp->spatialCrossfeed == 0 && dsp->spatialAmbience == 0) return;
    // Crossfeed affects low frequencies more than treble; ambience is a
    // bounded feed-forward mix of the original and delayed high-frequency side.
    float shaped = side - 0.6f * (float)dsp->spatialCrossfeed * dsp->spatialLow;
    shaped += 0.30f * (float)dsp->spatialAmbience * (delayed - highSide);
    shaped *= (float)dsp->spatialWidth;
    x[0] = mid + shaped;
    x[1] = mid - shaped;
}

bool ad_dsp_set_bass(ADDSP *dsp, bool enabled, float frequency, float bassDB, float subDB) {
    if (!dsp || !isfinite(frequency) || frequency < 60 || frequency > 180 ||
        !isfinite(bassDB) || bassDB < 0 || bassDB > 9 ||
        !isfinite(subDB) || subDB < 0 || subDB > 6) return false;
    // Atomic snapshot: frequency in Hz, gains in hundredths of a dB.
    uint32_t f = (uint32_t)lroundf(frequency);
    uint32_t b = (uint32_t)lroundf(bassDB * 100);
    uint32_t s = (uint32_t)lroundf(subDB * 100);
    atomic_store_explicit(&dsp->bassTarget, enabled ? (1u << 30) | (f << 20) | (b << 10) | s : 0,
                          memory_order_relaxed);
    return true;
}

// Two independent cascaded one-pole low-pass paths. Parallel low-band boost;
// no generated harmonics, no delay allocation, no feedback across channels.
static void bass_frame(ADDSP *dsp, float x[2], double alpha, double amount, double sub) {
    dsp->bassAlpha += (alpha - dsp->bassAlpha) * dsp->bassSmooth;
    dsp->bassAmount += (amount - dsp->bassAmount) * dsp->bassSmooth;
    dsp->subAmount += (sub - dsp->subAmount) * dsp->bassSmooth;
    if (amount == 0 && fabs(dsp->bassAmount) < 0.00001) dsp->bassAmount = 0;
    if (sub == 0 && fabs(dsp->subAmount) < 0.00001) dsp->subAmount = 0;
    double added[2];
    for (size_t ch = 0; ch < 2; ++ch) {
        const double input = x[ch];
        dsp->bassLow[ch][0] += (input - dsp->bassLow[ch][0]) * dsp->bassAlpha;
        dsp->bassLow[ch][1] += (dsp->bassLow[ch][0] - dsp->bassLow[ch][1]) * dsp->bassAlpha;
        dsp->bassSub[ch][0] += (input - dsp->bassSub[ch][0]) * dsp->bassSubAlpha;
        dsp->bassSub[ch][1] += (dsp->bassSub[ch][0] - dsp->bassSub[ch][1]) * dsp->bassSubAlpha;
        // Flush denormals to avoid callback CPU spikes in silence.
        for (size_t i = 0; i < 2; ++i) {
            if (fabs(dsp->bassLow[ch][i]) < 1e-20) dsp->bassLow[ch][i] = 0;
            if (fabs(dsp->bassSub[ch][i]) < 1e-20) dsp->bassSub[ch][i] = 0;
        }
        added[ch] = dsp->bassLow[ch][1] * dsp->bassAmount + dsp->bassSub[ch][1] * dsp->subAmount;
    }
    if (dsp->bassAmount == 0 && dsp->subAmount == 0) {
        dsp->bassProtection = 1;
        return;
    }
    // Reduce only the enhancement when it would push an otherwise bounded
    // sample over full scale. Linked channels preserve the stereo image.
    double permitted = 1;
    for (size_t ch = 0; ch < 2; ++ch) {
        if (fabs(x[ch]) >= 1) permitted = 0;
        else if (added[ch] > 0) permitted = fmin(permitted, (1 - x[ch]) / added[ch]);
        else if (added[ch] < 0) permitted = fmin(permitted, (-1 - x[ch]) / added[ch]);
    }
    permitted = fmax(0, fmin(1, permitted));
    if (permitted < dsp->bassProtection) dsp->bassProtection = permitted;
    else dsp->bassProtection += (permitted - dsp->bassProtection) * dsp->bassRelease;
    for (size_t ch = 0; ch < 2; ++ch) x[ch] = (float)(x[ch] + added[ch] * dsp->bassProtection);
}

bool ad_dsp_set_stereo_balance(ADDSP *dsp, float left, float right) {
    if (!dsp || !isfinite(left) || !isfinite(right) ||
        left < 0 || left > 1 || right < 0 || right > 1) return false;
    uint32_t l = (uint32_t)lroundf(left * 1000);
    uint32_t r = (uint32_t)lroundf(right * 1000);
    atomic_store_explicit(&dsp->balanceTarget, (l << 16) | r, memory_order_relaxed);
    return true;
}

bool ad_dsp_set_mono(ADDSP *dsp, uint32_t mode, float rightWeight) {
    if (!dsp || mode > 3 || !isfinite(rightWeight) || rightWeight < 0 || rightWeight > 1) return false;
    uint32_t weight = (uint32_t)lroundf(rightWeight * 1000);
    atomic_store_explicit(&dsp->monoTarget, (mode << 16) | weight, memory_order_relaxed);
    return true;
}

static void read_mono(ADDSP *dsp) {
    uint32_t packed = atomic_load_explicit(&dsp->monoTarget, memory_order_relaxed);
    uint32_t mode = packed >> 16;
    float matrix[4] = {1, 0, 0, 1};
    if (mode != 0) {
        float right = mode == 2 ? 0 : mode == 3 ? 1 : (float)(packed & 0xffffu) / 1000;
        matrix[0] = matrix[2] = 1 - right;
        matrix[1] = matrix[3] = right;
    }
    bool changed = false;
    for (size_t i = 0; i < 4; ++i) {
        if (matrix[i] != dsp->monoDestination[i]) changed = true;
        dsp->monoDestination[i] = matrix[i];
    }
    if (changed) dsp->monoRampFrames = dsp->rampFrames;
}

static void mono_frame(ADDSP *dsp, float x[2]) {
    if (dsp->monoRampFrames > 0) {
        for (size_t i = 0; i < 4; ++i)
            dsp->monoMatrix[i] += (dsp->monoDestination[i] - dsp->monoMatrix[i]) /
                (float)dsp->monoRampFrames;
        if (--dsp->monoRampFrames == 0)
            for (size_t i = 0; i < 4; ++i) dsp->monoMatrix[i] = dsp->monoDestination[i];
    }
    if (dsp->monoMatrix[0] == 1 && dsp->monoMatrix[1] == 0 &&
        dsp->monoMatrix[2] == 0 && dsp->monoMatrix[3] == 1) return;
    float left = x[0], right = x[1];
    // Each row is a convex combination, not an unscaled sum. No extra boost.
    x[0] = left * dsp->monoMatrix[0] + right * dsp->monoMatrix[1];
    x[1] = left * dsp->monoMatrix[2] + right * dsp->monoMatrix[3];
}

bool ad_dsp_set_listening_limit(ADDSP *dsp, bool enabled, float peakDBFS) {
    if (!dsp || !isfinite(peakDBFS) || peakDBFS < -30 || peakDBFS > -3) return false;
    uint32_t packed = enabled ? (1u << 31) | (uint32_t)lroundf((peakDBFS + 30) * 100) : 0;
    atomic_store_explicit(&dsp->listeningTarget, packed, memory_order_relaxed);
    return true;
}

// Consistent snapshot of block-level counters. The reader may retry; the
// real-time writer never waits, allocates, or touches a file.
bool ad_dsp_listening_meter(ADDSP *dsp, ADListeningMeter *meter) {
    if (!dsp || !meter || !(atomic_load(&dsp->listeningTarget) & (1u << 31))) return false;
    for (unsigned attempt = 0; attempt < 4; ++attempt) {
        uint64_t before = atomic_load(&dsp->listeningVersion);
        if (before & 1u) continue;
        ADListeningMeter value = {
            atomic_load(&dsp->listeningFrames), atomic_load(&dsp->listeningActive),
            atomic_load(&dsp->listeningLimited), atomic_load(&dsp->listeningEnergy),
            atomic_load(&dsp->listeningPeak)
        };
        if (before == atomic_load(&dsp->listeningVersion)) {
            *meter = value; return true;
        }
    }
    return false;
}

bool ad_dsp_set_delay(ADDSP *dsp, uint32_t milliseconds) {
    if (!dsp || milliseconds > 1000 || (milliseconds && !dsp->delaySamples)) return false;
    atomic_store_explicit(&dsp->delayTarget, milliseconds, memory_order_relaxed);
    return true;
}

void ad_dsp_flush_delay(ADDSP *dsp) {
    if (dsp) atomic_fetch_add_explicit(&dsp->delayEpoch, 1, memory_order_release);
}

static void reset_delay(ADDSP *dsp) {
    // O(1) invalidation: stale slots cannot be read until overwritten.
    dsp->delayWrite = 0;
    dsp->delayValid = 0;
    dsp->delayFade = dsp->delayFadeLength;
}

static void delay_frame(ADDSP *dsp, float x[2], bool muted) {
    if (muted) {
        if (dsp->delayFrames) x[0] = x[1] = 0;
        return;
    }
    if (!dsp->delayFrames) return;
    size_t write = dsp->delayWrite;
    float l = x[0], r = x[1];
    if (dsp->delayValid < dsp->delayFrames) {
        x[0] = x[1] = 0;
        ++dsp->delayValid;
    } else {
        size_t read = (write + dsp->delayCapacity - dsp->delayFrames) % dsp->delayCapacity;
        float fade = 1;
        if (dsp->delayFade) {
            fade = 1 - (float)dsp->delayFade / (float)dsp->delayFadeLength;
            --dsp->delayFade;
        }
        x[0] = dsp->delaySamples[read * 2] * fade;
        x[1] = dsp->delaySamples[read * 2 + 1] * fade;
    }
    dsp->delaySamples[write * 2] = l;
    dsp->delaySamples[write * 2 + 1] = r;
    dsp->delayWrite = (write + 1) % dsp->delayCapacity;
}

void ad_dsp_render(ADDSP *dsp, const float *input, float *output, size_t frames) {
    read_parameters(dsp);
    read_mono(dsp);
    uint32_t listening = atomic_load_explicit(&dsp->listeningTarget, memory_order_relaxed);
    bool listeningEnabled = (listening & (1u << 31)) != 0;
    float ceiling = listeningEnabled ? powf(10, ((float)(listening & 0xffffu) / 100 - 30) / 20) : 1;
    uint64_t activeFrames = 0, limitedFrames = 0;
    double energy = 0;
    float blockPeak = 0;
    uint32_t voice = atomic_load_explicit(&dsp->voiceTarget, memory_order_relaxed);
    uint32_t voiceMode = voice >> 16;
    float voiceStrength = (float)(voice & 0xffff) / 1000;
    uint32_t norm = atomic_load_explicit(&dsp->normalizationTarget, memory_order_relaxed);
    bool normEnabled = (norm & 0x80000000u) != 0;
    float normTarget = powf(10, ((float)(norm & 0xffff) / 100 - 30) / 20);
    uint32_t spatial = atomic_load_explicit(&dsp->spatialTarget, memory_order_relaxed);
    bool spatialEnabled = (spatial & (1u << 30)) != 0;
    float width = spatialEnabled ? 0.5f + 1.3f * (float)((spatial >> 20) & 1023u) / 1000 : 1;
    // Preserve an exact neutral setting despite the packed width quantization.
    if (fabsf(width - 1) < 0.0007f) width = 1;
    float crossfeed = spatialEnabled ? (float)((spatial >> 10) & 1023u) / 1000 : 0;
    float ambience = spatialEnabled ? (float)(spatial & 1023u) / 1000 : 0;
    uint32_t bass = atomic_load_explicit(&dsp->bassTarget, memory_order_relaxed);
    bool bassEnabled = (bass & (1u << 30)) != 0;
    double bassFrequency = bassEnabled ? (double)((bass >> 20) & 1023u) : 100;
    double bassAlpha = bassEnabled ? 1 - exp(-2 * pi * bassFrequency / dsp->sampleRate) : dsp->bassAlpha;
    double bassGain = bassEnabled ? pow(10, (double)((bass >> 10) & 1023u) / 2000) - 1 : 0;
    double subGain = bassEnabled ? pow(10, (double)(bass & 1023u) / 2000) - 1 : 0;
    uint32_t balance = atomic_load_explicit(&dsp->balanceTarget, memory_order_relaxed);
    float left = (float)(balance >> 16) / 1000;
    float right = (float)(balance & 0xffffu) / 1000;
    if (left != dsp->channelDestination[0] || right != dsp->channelDestination[1]) {
        dsp->channelDestination[0] = left;
        dsp->channelDestination[1] = right;
        dsp->channelRampFrames = dsp->rampFrames;
    }
    float target = atomic_load_explicit(&dsp->targetGain, memory_order_relaxed);
    uint32_t epoch = atomic_load_explicit(&dsp->delayEpoch, memory_order_acquire);
    size_t requestedDelay = (size_t)llround(dsp->sampleRate *
        (double)atomic_load_explicit(&dsp->delayTarget, memory_order_relaxed) / 1000);
    bool muted = target == 0;
    if (epoch != dsp->delaySeenEpoch || requestedDelay != dsp->delayFrames || muted != dsp->delayWasMuted) {
        dsp->delaySeenEpoch = epoch;
        dsp->delayFrames = requestedDelay;
        dsp->delayWasMuted = muted;
        reset_delay(dsp);
    }
    if (dsp->gainDestination != target) {
        dsp->gainDestination = target;
        dsp->gainFrames = dsp->rampFrames;
    }
    for (size_t frame = 0; frame < frames; ++frame) {
        float stereo[2];
        for (size_t channel = 0; channel < 2; ++channel) {
            float value = input[frame * 2 + channel];
            stereo[channel] = isfinite(value) ? fmaxf(-1, fminf(1, value)) : 0;
        }
        // Delay raw sanitized stereo before all effects, gain and final ceiling.
        delay_frame(dsp, stereo, muted);
        if (voiceStrength > 0 || dsp->voiceBassCut != 0 || dsp->voicePresence != 0 ||
            dsp->voiceTrebleCut != 0 || dsp->voiceSideCut != 0 || dsp->voiceReduction != 0) {
            voice_frame(dsp, stereo, voiceMode, voiceStrength);
        }
        if (dsp->gainFrames > 0) {
            dsp->gain += (dsp->gainDestination - dsp->gain) / (float)dsp->gainFrames--;
        }
        for (size_t channel = 0; channel < 2; ++channel) {
            float sample = stereo[channel];
            float processed = filter(&dsp->current, sample, channel);
            if (dsp->blendFrames > 0) {
                float transition = 1 - (float)dsp->blendFrames / (float)dsp->rampFrames;
                processed += (filter(&dsp->next, sample, channel) - processed) * transition;
            }
            stereo[channel] = isfinite(processed) ? processed : 0;
        }
        // Bound the upstream signal before warming the spatial history.
        for (size_t channel = 0; channel < 2; ++channel) {
            stereo[channel] = isfinite(stereo[channel]) ? fminf(64, fmaxf(-64, stereo[channel])) : 0;
        }
        spatial_frame(dsp, stereo, width, crossfeed, ambience);
        // A corrupt upstream signal must not poison dynamics or the limiter.
        for (size_t channel = 0; channel < 2; ++channel) {
            stereo[channel] = isfinite(stereo[channel]) ? fminf(64, fmaxf(-64, stereo[channel])) : 0;
        }
        bass_frame(dsp, stereo, bassAlpha, bassGain, subGain);
        mono_frame(dsp, stereo);
        if (normEnabled || dsp->normBlend != 0) normalize_frame(dsp, stereo, normEnabled, normTarget);
        // Balance follows all content effects and normalization, preventing
        // crossfeed or adaptive leveling from undoing a muted channel.
        if (dsp->channelRampFrames > 0) {
            for (size_t ch = 0; ch < 2; ++ch)
                dsp->channelGain[ch] += (dsp->channelDestination[ch] - dsp->channelGain[ch]) /
                    (float)dsp->channelRampFrames;
            if (--dsp->channelRampFrames == 0) {
                dsp->channelGain[0] = dsp->channelDestination[0];
                dsp->channelGain[1] = dsp->channelDestination[1];
            }
        }
        stereo[0] *= dsp->channelGain[0];
        stereo[1] *= dsp->channelGain[1];
        stereo[0] *= dsp->gain;
        stereo[1] *= dsp->gain;
        float peak = fmaxf(fabsf(stereo[0]), fabsf(stereo[1]));
        float allowed = peak > ceiling ? ceiling / peak : 1;
        if (listeningEnabled && peak > ceiling) ++limitedFrames;
        if (allowed < dsp->limiterGain) dsp->limiterGain = allowed;
        else dsp->limiterGain += (allowed - dsp->limiterGain) * dsp->limiterRelease;
        // Keep release state at double precision so it can return to unity.
        float limiterGain = (float)dsp->limiterGain;
        for (size_t channel = 0; channel < 2; ++channel) {
            output[frame * 2 + channel] = fmaxf(-ceiling, fminf(ceiling, stereo[channel] * limiterGain));
        }
        if (listeningEnabled) {
            float l = output[frame * 2], r = output[frame * 2 + 1];
            float currentPeak = fmaxf(fabsf(l), fabsf(r));
            blockPeak = fmaxf(blockPeak, currentPeak);
            // A digital activity threshold, not an audible/SPL threshold.
            if (currentPeak >= 0.001f) ++activeFrames;
            energy += 0.5 * ((double)l * l + (double)r * r);
        }
        if (dsp->blendFrames > 0 && --dsp->blendFrames == 0) dsp->current = dsp->next;
    }
    if (listeningEnabled && frames) {
        atomic_fetch_add(&dsp->listeningVersion, 1);
        atomic_fetch_add(&dsp->listeningFrames, frames);
        atomic_fetch_add(&dsp->listeningActive, activeFrames);
        atomic_fetch_add(&dsp->listeningLimited, limitedFrames);
        atomic_fetch_add(&dsp->listeningEnergy, (uint64_t)llround(energy * 1000000));
        atomic_store(&dsp->listeningPeak, blockPeak);
        atomic_fetch_add(&dsp->listeningVersion, 1);
    }
}
