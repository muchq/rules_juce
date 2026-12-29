#include <juce_audio_utils/juce_audio_utils.h>

// Opens a device to play through, and names a file format to render to.
int main() {
    const juce::ScopedJuceInitialiser_GUI juce;
    juce::AudioDeviceManager devices;
    const auto error = devices.initialiseWithDefaultDevices(0, 2);
    return error.isEmpty() && juce::WavAudioFormat().canHandleFile(juce::File("/song.wav")) ? 0 : 1;
}
