#include <juce_audio_processors/juce_audio_processors.h>
#include <cstdio>

#define CHECK(condition) do { if (!(condition)) { \
    std::fprintf(stderr, "line %d: %s failed\n", __LINE__, #condition); \
    return 1; \
} } while (false)

struct Host : juce::AudioPlayHead {
    PositionInfo position;
    juce::Optional<PositionInfo> getPosition() const override { return position; }
};

int main() {
    Host host;
    std::unique_ptr<juce::AudioProcessor> processor(createPluginFilter());
    CHECK(processor->hasEditor());
    CHECK(processor->getParameters().size() == 1);
    auto* mix = processor->getParameters()[0];
    CHECK(mix->isAutomatable());
    CHECK(mix->getValue() == 0.5f);

    // At 48 kHz one eighth note lasts 12,000 samples at the fallback 120 BPM.
    // Start a second impulse just before the circular buffer wraps.
    for (int channels : {1, 2}) {
        processor->setPlayConfigDetails(channels, channels, 48000, 127);
        processor->prepareToPlay(48000, 127);
        for (int bpm : {0, 60, 180}) {
            processor->setPlayHead(bpm ? &host : nullptr);
            host.position.setBpm(bpm);
            const int offset = bpm == 0 ? 12000 : 1440000 / bpm;
            for (float wet : {0.0f, 0.5f, 1.0f}) {
                processor->reset();
                mix->setValueNotifyingHost(wet);
                juce::AudioBuffer<float> audio(channels, 127);
                juce::MidiBuffer midi;
                for (int start = 0; start < 48000 + offset + 127; start += 127) {
                    audio.clear();
                    for (int i = 0; i < 127; ++i)
                        if (start + i == 0 || start + i == 47999)
                            audio.setSample(channels - 1, i, 1.0f);
                    processor->processBlock(audio, midi);
                    for (int i = 0; i < 127; ++i) {
                        const auto time = start + i;
                        const bool dry = time == 0 || time == 47999;
                        const bool echo = time == offset || time == 47999 + offset;
                        const float expected = dry ? 1.0f - wet : (echo ? wet : 0.0f);
                        CHECK(audio.getSample(channels - 1, i) == expected);
                        if (channels == 2)
                            CHECK(audio.getSample(0, i) == 0.0f);
                    }
                }
            }
        }
        processor->releaseResources();
    }

    juce::MemoryBlock state;
    mix->setValueNotifyingHost(0.75f);
    processor->getStateInformation(state);
    mix->setValueNotifyingHost(0.0f);
    processor->setStateInformation(state.getData(), 1);
    CHECK(mix->getValue() == 0.0f);
    processor->setStateInformation(state.getData(), static_cast<int>(state.getSize()));
    CHECK(mix->getValue() == 0.75f);
}
