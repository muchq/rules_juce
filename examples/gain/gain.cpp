#include <juce_audio_processors/juce_audio_processors.h>

#include <cmath>

namespace {
class Gain final : public juce::AudioProcessor {
public:
    Gain() : AudioProcessor(BusesProperties()
                               .withInput("Input", juce::AudioChannelSet::stereo(), true)
                               .withOutput("Output", juce::AudioChannelSet::stereo(), true)) {
        addParameter(gain);  // AudioProcessor owns the parameter.
    }

    const juce::String getName() const override { return JucePlugin_Name; }
    bool isBusesLayoutSupported(const BusesLayout& layout) const override {
        const auto out = layout.getMainOutputChannelSet();
        return layout.getMainInputChannelSet() == out &&
               (out == juce::AudioChannelSet::mono() || out == juce::AudioChannelSet::stereo());
    }

    void prepareToPlay(double, int) override {}
    void releaseResources() override {}
    void processBlock(juce::AudioBuffer<float>& audio, juce::MidiBuffer&) override {
        audio.applyGain(gain->get());
    }

    void getStateInformation(juce::MemoryBlock& dest) override {
        juce::MemoryOutputStream stream(dest, false);
        stream.writeFloat(gain->get());
    }

    void setStateInformation(const void* data, int size) override {
        if (data == nullptr || size != sizeof(float))
            return;
        const auto value = juce::MemoryInputStream(data, size, false).readFloat();
        if (std::isfinite(value) && value >= 0 && value <= 1)
            *gain = value;
    }

    double getTailLengthSeconds() const override { return 0; }
    bool acceptsMidi() const override { return false; }
    bool producesMidi() const override { return false; }
    bool hasEditor() const override { return false; }
    juce::AudioProcessorEditor* createEditor() override { return nullptr; }
    int getNumPrograms() override { return 1; }
    int getCurrentProgram() override { return 0; }
    void setCurrentProgram(int) override {}
    const juce::String getProgramName(int) override { return {}; }
    void changeProgramName(int, const juce::String&) override {}

private:
    juce::AudioParameterFloat* const gain =
        new juce::AudioParameterFloat({"gain", 1}, "Gain", 0.0f, 1.0f, 1.0f);
};
}  // namespace

juce::AudioProcessor* JUCE_CALLTYPE createPluginFilter() { return new Gain; }
