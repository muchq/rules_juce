#include <juce_audio_processors/juce_audio_processors.h>
#include <cmath>
#include <cstdio>

#define CHECK(expr) do { if (!(expr)) { std::fprintf(stderr, "Failed: %s\n", #expr); return 1; } } while (0)

int main() {
    std::unique_ptr<juce::AudioProcessor> p(createPluginFilter());
    CHECK(p->acceptsMidi() && !p->producesMidi() && p->hasEditor());
    CHECK(p->getTotalNumInputChannels() == 0 && p->getTotalNumOutputChannels() == 2);
    auto layout = p->getBusesLayout();
    layout.outputBuses.set(0, juce::AudioChannelSet::mono());
    CHECK(p->checkBusesLayoutSupported(layout));
    layout.outputBuses.set(0, juce::AudioChannelSet::create5point1());
    CHECK(!p->checkBusesLayoutSupported(layout));

    constexpr int frames = 512;
    p->prepareToPlay(48000, frames);
    juce::AudioBuffer<float> audio(2, frames);
    juce::MidiBuffer midi;
    auto render = [&] {
        audio.setSample(0, 0, 1);
        p->processBlock(audio, midi);
        return audio.getMagnitude(0, frames);
    };
    CHECK(render() == 0);
    midi.addEvent(juce::MidiMessage::noteOn(1, 69, 1.0f), 17);
    CHECK(render() > 0.05f && midi.isEmpty());
    CHECK(audio.getMagnitude(0, 17) == 0);
    for (int i = 0; i < frames; ++i)
        CHECK(audio.getSample(0, i) == audio.getSample(1, i));
    // At 48 kHz, sample 27 of A4 is near its first peak. Attack lasts 480 samples.
    CHECK(std::abs(audio.getSample(0, 17 + 27) - 0.11f * 0.7f * 28 / 480) < 0.0001f);
    for (int i = 0; i < 10; ++i)
        render();
    midi.addEvent(juce::MidiMessage::noteOff(1, 69), 0);
    CHECK(render() > 0.03f);
    for (int i = 0; i < 14; ++i)
        render();
    CHECK(render() == 0);

    auto play = [&](std::initializer_list<int> notes) {
        p->reset();
        for (int note : notes)
            midi.addEvent(juce::MidiMessage::noteOn(1, note, 0.5f), 0);
        render();
        return juce::AudioBuffer<float>(audio);
    };
    const auto first = play({60});
    const auto second = play({72});
    const auto both = play({60, 72});
    CHECK(first.getMagnitude(0, frames) > 0 && second.getMagnitude(0, frames) > 0);
    for (int i = 0; i < frames; ++i)
        CHECK(std::abs(both.getSample(0, i) - first.getSample(0, i) - second.getSample(0, i)) < 1e-6f);

    auto* level = p->getParameters()[0];
    level->setValueNotifyingHost(0.25f);
    juce::MemoryBlock state;
    p->getStateInformation(state);
    level->setValueNotifyingHost(0);
    CHECK(render() == 0);
    p->setStateInformation(state.getData(), static_cast<int>(state.getSize()));
    p->setStateInformation(nullptr, 0);
    CHECK(level->getValue() == 0.25f && render() > 0);
    p->reset();
    CHECK(render() == 0);
    p->releaseResources();
}
