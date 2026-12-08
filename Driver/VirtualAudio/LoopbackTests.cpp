#include "LoopbackRing.hpp"
#include <array>
#include <cstdlib>
#include <memory>
#include <limits>

static void check(bool pass) { if(!pass) std::abort(); }
int main() {
    auto mic=std::make_unique<LoopbackRing>();
    auto cable=std::make_unique<LoopbackRing>();
    std::array<float,8> data{0.1f,-0.2f,0.3f,-0.4f,2.f,-2.f,
        std::numeric_limits<float>::quiet_NaN(),std::numeric_limits<float>::infinity()};
    std::array<float,8> expected{0.1f,-0.2f,0.3f,-0.4f,1.f,-1.f,0.f,0.f};
    std::array<float,8> out{}, empty{};
    mic->start(); cable->start();
    mic->write(100,data.data(),sizeof(data));
    mic->read(2148,out.data(),sizeof(out)); check(out==expected);
    // Multiple readers see the same data, not destructive FIFO reads.
    mic->read(2148,out.data(),sizeof(out)); check(out==expected);
    cable->read(2148,out.data(),sizeof(out)); check(out==empty);
    mic->read(2152,out.data(),sizeof(out)); check(out==empty);
    mic->write(16484,data.data(),sizeof(data));
    mic->read(2148,out.data(),sizeof(out)); check(out==empty);
    mic->read(18532,out.data(),sizeof(out)); check(out==expected);
    mic->stop(); mic->read(18532,out.data(),sizeof(out)); check(out==empty);
    mic->start(); mic->read(18532,out.data(),sizeof(out)); check(out==empty);
    mic->write(-1,data.data(),sizeof(data)); mic->read(0,out.data(),sizeof(out)); check(out==empty);
    mic->write(0.5,data.data(),sizeof(data)); mic->read(2048,out.data(),sizeof(out)); check(out==empty);
    mic->write(100,data.data(),sizeof(data)-1); mic->read(2148,out.data(),sizeof(out)); check(out==empty);
    mic->write(100,data.data(),sizeof(data)); mic->read(2148,out.data(),sizeof(out)); check(out==expected);
}
