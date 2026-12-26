// Only :Polarity_processor provides this header and the plug-in definitions.
#include "polarity.h"
#include "TestSignals.h"
#include <sstream>

int main() {
    Polarity processor;
    if (processor.getName() != "Polarity")
        return 1;

    // Each row gives left and right inputs followed by the expected outputs.
    std::istringstream rows(std::string(
        reinterpret_cast<const char*>(TestSignals::data_stereo_txt),
        TestSignals::data_stereo_txtSize));
    juce::AudioBuffer<float> audio(2, 32), expected(2, 32);
    audio.clear();
    expected.clear();
    int count = 0;
    while (rows >> std::ws && !rows.eof()) {
        if (count == audio.getNumSamples() ||
            !(rows >> audio.getWritePointer(0)[count] >> audio.getWritePointer(1)[count]
                   >> expected.getWritePointer(0)[count] >> expected.getWritePointer(1)[count]))
            return 1;
        ++count;
    }
    if (count == 0)
        return 1;

    juce::MidiBuffer midi;
    processor.prepareToPlay(48000, 32);
    processor.processBlock(audio, midi);
    processor.releaseResources();
    for (int c = 0; c < 2; ++c)
        for (int i = 0; i < audio.getNumSamples(); ++i)
            if (audio.getSample(c, i) != expected.getSample(c, i))
                return 1;
}
