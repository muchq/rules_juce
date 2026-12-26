#include "polarity.h"
#include "invert.h"

Polarity::Polarity()
    : AudioProcessor(BusesProperties()
                         .withInput("Input", juce::AudioChannelSet::stereo(), true)
                         .withOutput("Output", juce::AudioChannelSet::stereo(), true)) {}

bool Polarity::isBusesLayoutSupported(const BusesLayout& layout) const {
    const auto out = layout.getMainOutputChannelSet();
    return layout.getMainInputChannelSet() == out &&
           (out == juce::AudioChannelSet::mono() || out == juce::AudioChannelSet::stereo());
}

void Polarity::processBlock(juce::AudioBuffer<float>& audio, juce::MidiBuffer&) {
    invertPolarity(audio);
}

juce::AudioProcessor* JUCE_CALLTYPE createPluginFilter() { return new Polarity; }
