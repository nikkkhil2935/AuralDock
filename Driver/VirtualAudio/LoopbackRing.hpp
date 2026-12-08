#pragma once
#include <array>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <cmath>
#include <limits>
#include <algorithm>

// One mixed-output producer, multiple independent readers. Timestamp-addressed
// slots: readers do not consume each other's data. Every payload is atomic.
class LoopbackRing {
    static constexpr size_t Capacity = 16384;
    static constexpr uint64_t Delay = 2048;
    struct Slot {
        std::atomic<uint64_t> sequence{0}, frame{0}, generation{0}, stereo{0};
    };
    static_assert(std::atomic<uint64_t>::is_always_lock_free, "64-bit atomics required");
    std::array<Slot, Capacity> slots{};
    std::atomic<uint64_t> epoch{1};
    std::atomic<bool> enabled{false};
    std::atomic_flag writing = ATOMIC_FLAG_INIT;

    static bool position(double t, size_t n, uint64_t& start) noexcept {
        if (!std::isfinite(t) || t < 0 || t >= 9007199254740992.0 ||
            std::floor(t) != t || n > Capacity) return false;
        start = static_cast<uint64_t>(t);
        return true;
    }
    static float clean(float x) noexcept {
        return std::isfinite(x) ? std::clamp(x, -1.0f, 1.0f) : 0.0f;
    }
public:
    void start() noexcept { epoch.fetch_add(1); enabled.store(true); }
    void stop() noexcept { enabled.store(false); epoch.fetch_add(1); }
    void write(double timestamp, const void* bytes, size_t count) noexcept {
        uint64_t start;
        if (!bytes || count % 8 || !position(timestamp,count/8,start) || !enabled.load()) return;
        // If HAL unexpectedly overlaps mixed writes, drop the second block
        // rather than corrupt the sequence protocol or block a callback.
        if (writing.test_and_set(std::memory_order_acquire)) return;
        const uint64_t g = epoch.load();
        if (!enabled.load()) { writing.clear(std::memory_order_release); return; }
        auto* src = static_cast<const unsigned char*>(bytes);
        for (size_t i=0;i<count/8;++i) {
            float f[2]; std::memcpy(f,src+i*8,8);
            f[0]=clean(f[0]); f[1]=clean(f[1]);
            uint64_t bits; std::memcpy(&bits,f,8);
            auto& slot=slots[(start+i)%Capacity];
            slot.sequence.fetch_add(1);
            slot.stereo.store(bits); slot.frame.store(start+i); slot.generation.store(g);
            slot.sequence.fetch_add(1);
        }
        writing.clear(std::memory_order_release);
    }
    void read(double timestamp, void* bytes, size_t count) noexcept {
        if (!bytes) return;
        std::memset(bytes,0,count);
        uint64_t start;
        if (count%8 || !position(timestamp,count/8,start) || !enabled.load()) return;
        const uint64_t g=epoch.load();
        auto* dest=static_cast<unsigned char*>(bytes);
        for(size_t i=0;i<count/8;++i) {
            if(start+i<Delay) continue;
            uint64_t frame=start+i-Delay;
            auto& slot=slots[frame%Capacity];
            uint64_t a=slot.sequence.load();
            if(a&1) continue;
            auto bits=slot.stereo.load(), tag=slot.frame.load(), e=slot.generation.load();
            if(a==slot.sequence.load() && tag==frame && e==g)
                std::memcpy(dest+i*8,&bits,8);
        }
        if(!enabled.load() || g!=epoch.load()) std::memset(bytes,0,count);
    }
};
