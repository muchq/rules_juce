#include <juce_audio_processors/juce_audio_processors.h>

#include <cstdio>
#include <memory>

#define CHECK(condition) do { if (!(condition)) { \
    std::fprintf(stderr, "line %d: %s failed\n", __LINE__, #condition); \
    return 1; \
} } while (false)

int main(int argc, char** argv) {
    // Exercise the actual processor without a DAW, audio device or format wrapper.
    std::unique_ptr<juce::AudioProcessor> processor(createPluginFilter());
    CHECK(argc == 2);
    CHECK(juce::Time::getCompilationDate() == juce::Time(2000, 0, 1, 12, 0));
    CHECK(processor->getName() == juce::String(argv[1]));
    CHECK(processor->getParameters().size() == 1);
    auto* gain = processor->getParameters()[0];
    CHECK(gain->isAutomatable());
    CHECK(gain->getValue() == 1.0f);

    juce::MidiBuffer midi;
    for (int channels : {1, 2}) {
        processor->setPlayConfigDetails(channels, channels, 48000, 512);
        CHECK(processor->getTotalNumInputChannels() == channels);
        CHECK(processor->getTotalNumOutputChannels() == channels);
        processor->prepareToPlay(48000, 512);
        for (int size : {1, 31, 128, 512}) {
            juce::AudioBuffer<float> audio(channels, size);
            for (float value : {0.0f, 1.0f, 0.5f}) {
                gain->setValueNotifyingHost(value);
                for (int c = 0; c < channels; ++c)
                    for (int i = 0; i < size; ++i)
                        audio.setSample(c, i, (c ? -1 : 1) * (i + 1) / 512.0f);
                processor->processBlock(audio, midi);
                for (int c = 0; c < channels; ++c)
                    for (int i = 0; i < size; ++i)
                        CHECK(audio.getSample(c, i) == value * (c ? -1 : 1) * (i + 1) / 512.0f);
                audio.clear();
                processor->processBlock(audio, midi);
                CHECK(audio.getMagnitude(0, size) == 0.0f);
            }
        }
        processor->releaseResources();
    }
    juce::MemoryBlock state;
    processor->getStateInformation(state);
    gain->setValueNotifyingHost(0.0f);
    processor->setStateInformation(state.getData(), 1);
    CHECK(gain->getValue() == 0.0f);
    processor->setStateInformation(state.getData(), static_cast<int>(state.getSize()));
    CHECK(gain->getValue() == 0.5f);
}
