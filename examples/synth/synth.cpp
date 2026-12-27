#include <juce_audio_processors/juce_audio_processors.h>

#include <array>
#include <cmath>

namespace {
constexpr float releaseSeconds = 0.15f;

struct Tone final : juce::SynthesiserSound {
    bool appliesToNote(int) override { return true; }
    bool appliesToChannel(int) override { return true; }
};

class Voice final : public juce::SynthesiserVoice {
public:
    bool canPlaySound(juce::SynthesiserSound*) override { return true; }
    void startNote(int note, float velocity, juce::SynthesiserSound*, int) override {
        phase = 0;
        increment = period * juce::MidiMessage::getMidiNoteInHertz(note) / getSampleRate();
        amplitude = velocity * 0.11f;
        envelope.setSampleRate(getSampleRate());
        envelope.setParameters({0.01f, 0.08f, 0.65f, releaseSeconds});
        envelope.noteOn();
    }
    void stopNote(float, bool allowTail) override {
        if (allowTail) {
            envelope.noteOff();
        } else {
            envelope.reset();
            clearCurrentNote();
        }
    }
    void pitchWheelMoved(int) override {}
    void controllerMoved(int, int) override {}
    void renderNextBlock(juce::AudioBuffer<float>& out, int start, int count) override {
        for (int i = start; i < start + count; ++i) {
            const float sample = amplitude * envelope.getNextSample() * std::sin(phase);
            for (int ch = 0; ch < out.getNumChannels(); ++ch)
                out.addSample(ch, i, sample);
            phase += increment;
            if (phase >= period)
                phase -= period;
            if (!envelope.isActive()) {
                clearCurrentNote();
                break;
            }
        }
    }

private:
    static constexpr double period = juce::MathConstants<double>::twoPi;
    double phase = 0, increment = 0;
    float amplitude = 0;
    juce::ADSR envelope;
};

class Editor final : public juce::AudioProcessorEditor {
public:
    Editor(juce::AudioProcessor& processor, juce::MidiKeyboardState& state,
           juce::RangedAudioParameter& level)
        : AudioProcessorEditor(processor), keyboard(state), attachment(level, slider) {
        slider.setSliderStyle(juce::Slider::LinearHorizontal);
        slider.setColour(juce::Slider::trackColourId, accent);
        slider.setColour(juce::Slider::thumbColourId, accent);
        addAndMakeVisible(slider);
        for (int i = 0; i < 12; ++i) {
            auto& pad = pads[i];
            const auto name = juce::MidiMessage::getMidiNoteName(60 + i, true, false, 4);
            pad.setButtonText(name);
            pad.setColour(juce::TextButton::buttonColourId,
                          juce::Colour(name.containsChar('#') ? 0xff30344b : 0xff545c7b));
            pad.setColour(juce::TextButton::buttonOnColourId, accent);
            pad.onStateChange = [this, i] { setPressed(i, pads[i].isDown()); };
            addAndMakeVisible(pad);
        }
        setSize(528, 194);
    }
    ~Editor() override {
        for (int i = 0; i < 12; ++i) {
            pads[i].onStateChange = nullptr;
            setPressed(i, false);
        }
    }
    void paint(juce::Graphics& g) override {
        g.fillAll(juce::Colour(0xff16192a));
        g.setColour(accent);
        g.setFont(24.0f);
        g.drawText("SINE", 24, 14, 100, 38, juce::Justification::centredLeft);
        g.setColour(juce::Colours::white);
        g.setFont(15.0f);
        g.drawText("Level", 190, 14, 56, 38, juce::Justification::centredLeft);
    }
    void resized() override {
        slider.setBounds(242, 14, 262, 38);
        for (int i = 0; i < 12; ++i)
            pads[i].setBounds(24 + 81 * (i % 6), 64 + 56 * (i / 6), 75, 50);
    }

private:
    void setPressed(int i, bool down) {
        if (pressed[i] == down)
            return;
        pressed[i] = down;
        if (down)
            keyboard.noteOn(1, 60 + i, 0.8f);
        else
            keyboard.noteOff(1, 60 + i, 0.0f);
    }
    const juce::Colour accent{0xff70ead2};
    juce::MidiKeyboardState& keyboard;
    juce::Slider slider;
    juce::SliderParameterAttachment attachment;
    std::array<juce::TextButton, 12> pads;
    std::array<bool, 12> pressed{};
};

class Synth final : public juce::AudioProcessor {
public:
    Synth() : AudioProcessor(BusesProperties().withOutput("Output", juce::AudioChannelSet::stereo(), true)) {
        addParameter(level);
        synth.addSound(new Tone);
        for (int i = 0; i < 8; ++i)
            synth.addVoice(new Voice);
        synth.setMinimumRenderingSubdivisionSize(1, true);
    }
    const juce::String getName() const override { return JucePlugin_Name; }
    bool isBusesLayoutSupported(const BusesLayout& layout) const override {
        const auto out = layout.getMainOutputChannelSet();
        return out == juce::AudioChannelSet::mono() || out == juce::AudioChannelSet::stereo();
    }
    void prepareToPlay(double rate, int) override {
        reset();
        synth.setCurrentPlaybackSampleRate(rate);
    }
    void reset() override {
        synth.allNotesOff(0, false);
        keyboard.reset();
    }
    void releaseResources() override { reset(); }
    void processBlock(juce::AudioBuffer<float>& audio, juce::MidiBuffer& midi) override {
        audio.clear();
        if (const int frames = audio.getNumSamples()) {
            keyboard.processNextMidiBuffer(midi, 0, frames, true);
            synth.renderNextBlock(audio, midi, 0, frames);
            audio.applyGain(level->get());
        }
        midi.clear();
    }
    void getStateInformation(juce::MemoryBlock& dest) override {
        juce::MemoryOutputStream(dest, false).writeFloat(level->get());
    }
    void setStateInformation(const void* data, int size) override {
        if (data == nullptr || size != sizeof(float))
            return;
        const auto value = juce::MemoryInputStream(data, size, false).readFloat();
        if (std::isfinite(value) && value >= 0 && value <= 1)
            *level = value;
    }
    double getTailLengthSeconds() const override { return releaseSeconds; }
    bool acceptsMidi() const override { return true; }
    bool producesMidi() const override { return false; }
    bool hasEditor() const override { return true; }
    juce::AudioProcessorEditor* createEditor() override { return new Editor(*this, keyboard, *level); }
    int getNumPrograms() override { return 1; }
    int getCurrentProgram() override { return 0; }
    void setCurrentProgram(int) override {}
    const juce::String getProgramName(int) override { return {}; }
    void changeProgramName(int, const juce::String&) override {}

private:
    juce::Synthesiser synth;
    juce::MidiKeyboardState keyboard;
    juce::AudioParameterFloat* const level =
        new juce::AudioParameterFloat({"level", 1}, "Level", 0.0f, 1.0f, 0.7f);
};
}  // namespace

juce::AudioProcessor* JUCE_CALLTYPE createPluginFilter() { return new Synth; }
