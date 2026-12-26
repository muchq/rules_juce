#include "examples/delay/DelayArt.h"
#include <juce_audio_processors/juce_audio_processors.h>
#include <cmath>

namespace {
using namespace juce;

class DelayEditor final : public AudioProcessorEditor {
public:
    DelayEditor(AudioProcessor& owner, RangedAudioParameter& parameter)
        : AudioProcessorEditor(owner), attachment(parameter, mix) {
        addAndMakeVisible(mix);
        mix.setSliderStyle(Slider::LinearHorizontal);
        mix.setTextBoxStyle(Slider::TextBoxRight, true, 64, 28);
        mix.setTextValueSuffix(" %");
        mix.setNumDecimalPlacesToDisplay(0);
        mix.setColour(Slider::trackColourId, Colour(0xffff806e));
        mix.setColour(Slider::thumbColourId, Colour(0xffffb75b));
        mix.setColour(Slider::textBoxOutlineColourId, Colours::transparentBlack);
        mix.setBounds(88, 184, 352, 32);
        setSize(464, 240);
    }

    void paint(Graphics& g) override {
        g.fillAll(Colour(0xff191829));
        if (icon)
            icon->drawAt(g, 24, 20, 1.0f);
        if (trail)
            trail->drawAt(g, 24, 68, 1.0f);
        g.setColour(Colour(0xfffff5df));
        g.setFont(FontOptions(24.0f, Font::bold));
        g.drawText("Delay", 68, 20, 160, 32, Justification::centredLeft);
        g.setFont(FontOptions(15.0f, Font::bold));
        g.drawText("MIX", 24, 184, 60, 32, Justification::centredLeft);
        g.setColour(Colour(0xffd495ff));
        g.drawText("1/8   SYNC", 300, 20, 140, 32, Justification::centredRight);
    }

private:
    std::unique_ptr<Drawable> icon = Drawable::createFromImageData(
        DelayArt::data_pulse_svg, DelayArt::data_pulse_svgSize);
    std::unique_ptr<Drawable> trail = Drawable::createFromImageData(
        DelayArt::data_echo_trail_svg, DelayArt::data_echo_trail_svgSize);
    Slider mix;
    SliderParameterAttachment attachment;
};

class Delay final : public AudioProcessor {
public:
    Delay() : AudioProcessor(BusesProperties()
                                 .withInput("Input", AudioChannelSet::stereo(), true)
                                 .withOutput("Output", AudioChannelSet::stereo(), true)) {
        addParameter(mix);
    }

    const String getName() const override { return JucePlugin_Name; }
    bool isBusesLayoutSupported(const BusesLayout& layout) const override {
        const auto out = layout.getMainOutputChannelSet();
        return layout.getMainInputChannelSet() == out &&
               (out == AudioChannelSet::mono() || out == AudioChannelSet::stereo());
    }

    void prepareToPlay(double rate, int) override {
        sampleRate = rate;
        history.setSize(2, static_cast<int>(std::ceil(rate)) + 1);
        reset();
    }
    void reset() override {
        history.clear();
        write = 0;
    }
    void releaseResources() override { history.setSize(0, 0); }

    void processBlock(AudioBuffer<float>& audio, MidiBuffer&) override {
        const int length = history.getNumSamples();
        if (length == 0)
            return;
        const int offset = roundToInt(sampleRate * 30.0 / tempo());
        const float wet = mix->get() / 100.0f;
        for (int i = 0; i < audio.getNumSamples(); ++i) {
            const int read = (write + length - offset) % length;
            for (int c = 0; c < audio.getNumChannels(); ++c) {
                auto& sample = audio.getWritePointer(c)[i];
                const auto delayed = history.getSample(c, read);
                history.setSample(c, write, sample);
                sample = (1.0f - wet) * sample + wet * delayed;
            }
            write = (write + 1) % length;
        }
    }

    void getStateInformation(MemoryBlock& dest) override {
        MemoryOutputStream stream(dest, false);
        stream.writeFloat(mix->get() / 100.0f);
    }
    void setStateInformation(const void* data, int size) override {
        if (!data || size != sizeof(float))
            return;
        const auto value = MemoryInputStream(data, size, false).readFloat();
        if (value >= 0 && value <= 1)
            mix->setValueNotifyingHost(value);
    }

    double getTailLengthSeconds() const override { return 1.0; }
    bool acceptsMidi() const override { return false; }
    bool producesMidi() const override { return false; }
    bool hasEditor() const override { return true; }
    AudioProcessorEditor* createEditor() override { return new DelayEditor(*this, *mix); }
    int getNumPrograms() override { return 1; }
    int getCurrentProgram() override { return 0; }
    void setCurrentProgram(int) override {}
    const String getProgramName(int) override { return {}; }
    void changeProgramName(int, const String&) override {}

private:
    double tempo() const {
        if (auto* host = getPlayHead())
            if (auto position = host->getPosition())
                if (auto bpm = position->getBpm())
                    if (std::isfinite(*bpm) && *bpm > 0)
                        return jlimit(30.0, 300.0, *bpm);
        return 120.0;
    }

    AudioParameterFloat* const mix = new AudioParameterFloat({"mix", 1}, "Mix", 0.0f, 100.0f, 50.0f);
    AudioBuffer<float> history;
    double sampleRate = 0;
    int write = 0;
};
}  // namespace

juce::AudioProcessor* JUCE_CALLTYPE createPluginFilter() { return new Delay; }
