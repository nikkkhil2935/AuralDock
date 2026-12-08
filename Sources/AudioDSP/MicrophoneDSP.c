#include "AudioDSP.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>

struct ADMicDSP {
    _Atomic(float) strength;
    float blend, low, envelope, noise, gain;
    float hp, attack, release, learn, smooth;
};

ADMicDSP *ad_mic_create(double rate) {
    if (!isfinite(rate) || rate < 32000 || rate > 192000) return NULL;
    ADMicDSP *m = calloc(1, sizeof(*m));
    if (!m) return NULL;
    atomic_init(&m->strength, 0.65f);
    if (!atomic_is_lock_free(&m->strength)) { free(m); return NULL; }
    m->gain = 1; m->noise = 0.003f;
    m->hp = (float)(1 - exp(-2 * 3.141592653589793 * 100 / rate));
    m->attack = (float)(1 - exp(-1 / (0.004 * rate)));
    m->release = (float)(1 - exp(-1 / (0.12 * rate)));
    m->learn = (float)(1 - exp(-1 / (1.0 * rate)));
    m->smooth = (float)(1 - exp(-1 / (0.025 * rate)));
    return m;
}
void ad_mic_destroy(ADMicDSP *m) { free(m); }
bool ad_mic_set_strength(ADMicDSP *m, float strength) {
    if (!m || !isfinite(strength) || strength < 0 || strength > 1) return false;
    atomic_store_explicit(&m->strength, strength, memory_order_relaxed);
    return true;
}
void ad_mic_render(ADMicDSP *m, const float *input, float *output, size_t frames) {
    if (!m || !input || !output) return;
    float target = atomic_load_explicit(&m->strength, memory_order_relaxed);
    for (size_t i = 0; i < frames; ++i) {
        float x = isfinite(input[i]) ? fminf(1, fmaxf(-1, input[i])) : 0;
        m->blend += (target - m->blend) * m->smooth;
        if (target == 0 && m->blend < 0.00001f) m->blend = 0;
        m->low += (x - m->low) * m->hp;
        float high = x - m->low;
        float level = fabsf(high);
        m->envelope += (level - m->envelope) * (level > m->envelope ? m->attack : m->release);
        // Learn only low-level passages, never loud speech. Floor bounded to
        // prevent sustained speech from becoming the estimated noise floor.
        if (m->envelope < 0.018f) {
            m->noise += (m->envelope - m->noise) * m->learn;
            m->noise = fminf(0.012f, fmaxf(0.001f, m->noise));
        }
        float threshold = fmaxf(0.012f, m->noise * 3);
        float open = fminf(1, fmaxf(0, (m->envelope - threshold * 0.5f) / (threshold * 1.5f)));
        float desired = 0.12f + 0.88f * open;
        m->gain += (desired - m->gain) * (desired > m->gain ? m->attack : m->release);
        float clean = high * m->gain;
        output[i] = fminf(1, fmaxf(-1, x + (clean - x) * m->blend));
    }
}
