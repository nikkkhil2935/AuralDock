#include <aspl/Driver.hpp>
#include <CoreAudio/AudioServerPlugIn.h>
#include "LoopbackRing.hpp"

// Uses the libASPL public interface; MIT and Apple notices shipped with dependency.
namespace {
class Handler final : public aspl::ControlRequestHandler, public aspl::IORequestHandler {
    LoopbackRing ring;
public:
    OSStatus OnStartIO() override { ring.start(); return kAudioHardwareNoError; }
    void OnStopIO() override { ring.stop(); }
    void OnWriteMixedOutput(const std::shared_ptr<aspl::Stream>&, Float64, Float64 timestamp,
                            const void* bytes, UInt32 count) override {
        ring.write(timestamp,bytes,count);
    }
    void OnReadClientInput(const std::shared_ptr<aspl::Client>&,
                           const std::shared_ptr<aspl::Stream>&, Float64, Float64 timestamp,
                           void* bytes, UInt32 count) override {
        ring.read(timestamp,bytes,count);
    }
};
std::shared_ptr<aspl::Device> makeDevice(std::shared_ptr<aspl::Context> context,
                                        const char* name, const char* uid) {
    aspl::DeviceParameters p;
    p.Name=name; p.DeviceUID=uid; p.ModelUID="com.auraldock.virtual.stereo.v1";
    p.Manufacturer="AuralDock"; p.SampleRate=48000; p.ChannelCount=2;
    p.CanBeDefault=false; p.CanBeDefaultForSystemSounds=false;
    p.EnableMixing=true; p.EnableRealtimeTracing=false;
    p.Latency=2048; p.ZeroTimeStampPeriod=512;
    auto device=std::make_shared<aspl::Device>(context,p);
    for(auto direction : {aspl::Direction::Input,aspl::Direction::Output}) {
        aspl::StreamParameters stream;
        stream.Direction=direction;
        stream.Format={48000,kAudioFormatLinearPCM,
            kAudioFormatFlagIsFloat|kAudioFormatFlagIsPacked|kAudioFormatFlagsNativeEndian,
            8,1,8,2,32,0};
        device->AddStreamAsync(stream);
    }
    auto handler=std::make_shared<Handler>();
    device->SetControlHandler(handler); device->SetIOHandler(handler);
    return device;
}
std::shared_ptr<aspl::Driver> createDriver() {
    auto context=std::make_shared<aspl::Context>();
    auto plugin=std::make_shared<aspl::Plugin>(context);
    plugin->AddDevice(makeDevice(context,"AuralDock Virtual Microphone","com.auraldock.virtual.microphone.v1"));
    plugin->AddDevice(makeDevice(context,"AuralDock Virtual Cable","com.auraldock.virtual.cable.v1"));
    return std::make_shared<aspl::Driver>(context,plugin);
}
}
extern "C" __attribute__((visibility("default"))) void* AuralDockDriverFactory(CFAllocatorRef,CFUUIDRef type) {
    if (!type || !CFEqual(type,kAudioServerPlugInTypeUUID)) return nullptr;
    try { static auto driver=createDriver(); return driver->GetReference(); }
    catch (...) { return nullptr; }
}
