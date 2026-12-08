#include "AudioDSP.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

// state: 0 stopped, 1 enabled, 2 writer owns slot, 3 stopping with writer in flight.
// start/stop/read are serialized on the consumer thread. No callback waits.
struct ADRecordingRing {
    size_t capacity;
    float *samples;
    _Atomic(uint32_t) state;
    _Atomic(uint64_t) written;
    _Atomic(uint64_t) read;
    _Atomic(uint64_t) dropped;
};
ADRecordingRing *ad_record_create(size_t capacity) {
    if (!capacity || capacity > 262144) return NULL;
    ADRecordingRing *r = calloc(1, sizeof(*r));
    if (!r) return NULL;
    r->samples = calloc(capacity * 2, sizeof(float));
    if (!r->samples) { free(r); return NULL; }
    r->capacity = capacity;
    atomic_init(&r->state, 0);
    atomic_init(&r->written, 0);
    atomic_init(&r->read, 0);
    atomic_init(&r->dropped, 0);
    if (!atomic_is_lock_free(&r->state) || !atomic_is_lock_free(&r->written) ||
        !atomic_is_lock_free(&r->read) || !atomic_is_lock_free(&r->dropped)) {
        free(r->samples); free(r); return NULL;
    }
    return r;
}
void ad_record_destroy(ADRecordingRing *r) {
    if (r) { memset(r->samples, 0, r->capacity * 2 * sizeof(float)); free(r->samples); free(r); }
}
bool ad_record_start(ADRecordingRing *r) {
    if (!r || atomic_load(&r->state) != 0) return false;
    memset(r->samples, 0, r->capacity * 2 * sizeof(float));
    atomic_store(&r->written, 0);
    atomic_store(&r->read, 0);
    atomic_store(&r->dropped, 0);
    atomic_store(&r->state, 1);
    return true;
}
void ad_record_stop(ADRecordingRing *r) {
    if (!r) return;
    uint32_t state = atomic_load(&r->state);
    while (state == 1 || state == 2) {
        uint32_t desired = state == 1 ? 0 : 3;
        if (atomic_compare_exchange_weak(&r->state, &state, desired)) return;
    }
}
bool ad_record_quiescent(ADRecordingRing *r) { return r && atomic_load(&r->state) == 0; }
size_t ad_record_write(ADRecordingRing *r, const float *stereo, size_t frames) {
    if (!r || !stereo || !frames) return 0;
    uint32_t expected = 1;
    if (!atomic_compare_exchange_strong(&r->state, &expected, 2)) return 0;
    uint64_t w = atomic_load(&r->written);
    uint64_t rd = atomic_load(&r->read);
    size_t available = r->capacity - (size_t)(w - rd);
    size_t count = frames < available ? frames : available;
    size_t offset = (size_t)(w % r->capacity);
    size_t first = count < r->capacity - offset ? count : r->capacity - offset;
    memcpy(r->samples + offset * 2, stereo, first * 2 * sizeof(float));
    if (count > first) memcpy(r->samples, stereo + first * 2, (count - first) * 2 * sizeof(float));
    atomic_store(&r->written, w + count);
    if (count < frames) atomic_fetch_add(&r->dropped, frames - count);
    expected = 2;
    if (!atomic_compare_exchange_strong(&r->state, &expected, 1)) atomic_store(&r->state, 0);
    return count;
}
size_t ad_record_read(ADRecordingRing *r, float *stereo, size_t capacity) {
    if (!r || !stereo || !capacity) return 0;
    uint64_t rd = atomic_load(&r->read);
    uint64_t w = atomic_load(&r->written);
    size_t available = (size_t)(w - rd);
    size_t count = capacity < available ? capacity : available;
    size_t offset = (size_t)(rd % r->capacity);
    size_t first = count < r->capacity - offset ? count : r->capacity - offset;
    memcpy(stereo, r->samples + offset * 2, first * 2 * sizeof(float));
    if (count > first) memcpy(stereo + first * 2, r->samples, (count - first) * 2 * sizeof(float));
    // Erase consumed samples before returning their slots to the writer.
    memset(r->samples + offset * 2, 0, first * 2 * sizeof(float));
    if (count > first) memset(r->samples, 0, (count - first) * 2 * sizeof(float));
    atomic_store(&r->read, rd + count);
    return count;
}
uint64_t ad_record_dropped(ADRecordingRing *r) { return r ? atomic_load(&r->dropped) : 0; }
