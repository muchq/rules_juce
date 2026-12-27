#include "examples/vst3_host.h"

#include <pluginterfaces/vst/ivstaudioprocessor.h>
#include <pluginterfaces/vst/ivstparameterchanges.h>

namespace {
using namespace Steinberg;
using namespace Steinberg::Vst;

// A single read-only automation point, borrowed for the duration of process().
struct HalfGain final : IParameterChanges, IParamValueQueue {
    tresult queryInterface(const TUID iid, void** out) override {
        if (!std::memcmp(iid, IParamValueQueue_iid, sizeof(TUID)))
            *out = static_cast<IParamValueQueue*>(this);
        else if (!std::memcmp(iid, IParameterChanges_iid, sizeof(TUID)) ||
                 !std::memcmp(iid, FUnknown_iid, sizeof(TUID)))
            *out = static_cast<IParameterChanges*>(this);
        else {
            *out = nullptr;
            return kNoInterface;
        }
        addRef();
        return kResultOk;
    }
    uint32 addRef() override { return 1; }
    uint32 release() override { return 1; }

    int32 getParameterCount() override { return 1; }
    IParamValueQueue* getParameterData(int32 i) override { return i == 0 ? this : nullptr; }
    IParamValueQueue* addParameterData(const ParamID&, int32&) override { return nullptr; }

    // JUCE's VST3 hash of "gain". Existing sessions depend on this ID.
    ParamID getParameterId() override { return 3165055; }
    int32 getPointCount() override { return 1; }
    tresult getPoint(int32 i, int32& offset, ParamValue& value) override {
        if (i != 0)
            return kInvalidArgument;
        offset = 0;
        value = 0.5;
        return kResultOk;
    }
    tresult addPoint(int32, ParamValue, int32&) override { return kNotImplemented; }
};

bool succeeded(tresult result, const char* operation) {
    if (result != kResultOk)
        std::fprintf(stderr, "%s failed with VST3 result %d\n", operation, result);
    return result == kResultOk;
}

constexpr int blockSize = 64;

bool checkBlock(IAudioProcessor& processor, int frames, IParameterChanges* changes, float gain) {
    float left[blockSize], right[blockSize], outLeft[blockSize]{}, outRight[blockSize]{};
    for (int i = 0; i < frames; ++i) {
        left[i] = (i + 1) / 64.0f;
        right[i] = -(i + 1) / 128.0f;
    }
    float* src[] = {left, right};
    float* dst[] = {outLeft, outRight};
    AudioBusBuffers input, output;
    input.numChannels = output.numChannels = 2;
    input.channelBuffers32 = src;
    output.channelBuffers32 = dst;
    ProcessData data;
    data.processMode = kRealtime;
    data.symbolicSampleSize = kSample32;
    data.numSamples = frames;
    data.numInputs = data.numOutputs = 1;
    data.inputs = &input;
    data.outputs = &output;
    data.inputParameterChanges = changes;
    if (!succeeded(processor.process(data), "process"))
        return false;
    if (output.silenceFlags & 3) {
        std::fprintf(stderr, "Gain marked a non-silent output channel silent\n");
        return false;
    }
    for (int i = 0; i < frames; ++i) {
        if (outLeft[i] != gain * (i + 1) / 64.0f || outRight[i] != -gain * (i + 1) / 128.0f) {
            std::fprintf(stderr, "Gain %g at frame %d produced %g, %g\n", gain, i, outLeft[i], outRight[i]);
            return false;
        }
    }
    return true;
}

bool run(IComponent& component) {
    void* raw = nullptr;
    if (!succeeded(component.queryInterface(IAudioProcessor_iid, &raw), "queryInterface"))
        return false;
    auto processor = owned(static_cast<IAudioProcessor*>(raw));
    ProcessSetup setup{kRealtime, kSample32, blockSize, 48000.0};
    SpeakerArrangement input = SpeakerArr::kStereo, output = SpeakerArr::kStereo;
    if (!succeeded(processor->setBusArrangements(&input, 1, &output, 1), "setBusArrangements") ||
        !succeeded(component.activateBus(kAudio, kInput, 0, true), "activateBus") ||
        !succeeded(component.activateBus(kAudio, kOutput, 0, true), "activateBus") ||
        !succeeded(processor->setupProcessing(setup), "setupProcessing") ||
        !succeeded(component.setActive(true), "setActive"))
        return false;

    bool ok = false;
    if (succeeded(processor->setProcessing(true), "setProcessing")) {
        HalfGain change;
        ok = checkBlock(*processor, blockSize, nullptr, 1.0f) &&
             checkBlock(*processor, blockSize, &change, 0.5f) &&
             checkBlock(*processor, 17, nullptr, 0.5f);
        ok = succeeded(processor->setProcessing(false), "setProcessing") && ok;
    }
    return succeeded(component.setActive(false), "setActive") && ok;
}

bool exercise(IPluginFactory& factory, const TUID cid) {
    void* raw = nullptr;
    if (!succeeded(factory.createInstance(cid, IComponent_iid, &raw), "createInstance"))
        return false;
    auto component = owned(static_cast<IComponent*>(raw));
    if (!succeeded(component->initialize(nullptr), "initialize"))
        return false;
    const bool ok = run(*component);
    return succeeded(component->terminate(), "terminate") && ok;
}
}  // namespace

int main(int argc, char** argv) {
    return argc == 2 ? checkBundle(argv[1], "Fx", exercise) : 1;
}
