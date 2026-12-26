// Only :Polarity_processor provides this header and the plug-in definitions.
#include "polarity.h"

int main() {
    Polarity processor;
    if (processor.getName() != "Polarity")
        return 1;

    processor.prepareToPlay(48000, 32);
    juce::AudioBuffer<float> audio(2, 32);
    juce::MidiBuffer midi;
    audio.clear();
    audio.setSample(0, 0, 0.25f);
    audio.setSample(1, 31, -0.5f);
    processor.processBlock(audio, midi);
    processor.releaseResources();
    return audio.getSample(0, 0) == -0.25f && audio.getSample(1, 31) == 0.5f &&
                   audio.getSample(0, 31) == 0.0f
               ? 0
               : 1;
}
