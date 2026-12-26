#include "invert.h"

void invertPolarity(juce::AudioBuffer<float>& audio) {
    audio.applyGain(-1.0f);
}
