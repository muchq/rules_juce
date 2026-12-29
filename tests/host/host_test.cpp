#include <juce_audio_processors/juce_audio_processors.h>

#include <cstdio>

// Finds, loads and plays a finished VST3 the way an app with tracks would.
int main(int argc, char** argv) {
    const auto check = [](bool passed, const char* what) {
        if (!passed)
            std::fprintf(stderr, "Failed: %s\n", what);
        return passed;
    };
    if (!check(argc == 2, "expected the path of Gain.vst3"))
        return 1;
    const juce::ScopedJuceInitialiser_GUI juce;
    juce::AudioPluginFormatManager formats;
    juce::addHeadlessDefaultFormatsToManager(formats);
    if (!check(formats.getNumFormats() == 1 && formats.getFormat(0)->getName() == "VST3",
               "JUCE hosts VST3"))
        return 1;
    juce::OwnedArray<juce::PluginDescription> found;
    const auto bundle = juce::File::getCurrentWorkingDirectory().getChildFile(argv[1]);
    formats.getFormat(0)->findAllTypesForFile(found, bundle.getFullPathName());
    if (!check(found.size() == 1 && found[0]->name == "Gain" && !found[0]->isInstrument,
               "Gain is found, as an effect"))
        return 1;
    juce::String error;
    const auto plugin = formats.createPluginInstance(*found[0], 48000, 64, error);
    if (!check(plugin != nullptr, error.toRawUTF8()))
        return 1;
    plugin->prepareToPlay(48000, 64);
    juce::AudioProcessorParameter* gain = nullptr;
    for (auto* parameter : plugin->getParameters())
        if (parameter->getName(64) == "Gain")
            gain = parameter;
    if (!check(gain != nullptr, "Gain has its parameter"))
        return 1;
    gain->setValue(0.5f);
    // Different on each side, to tell them apart.
    const float in[] = {0.5f, -0.25f}, out[] = {0.25f, -0.125f};
    juce::AudioBuffer<float> audio(2, 64);
    juce::MidiBuffer midi;
    for (int channel = 0; channel < 2; ++channel)
        juce::FloatVectorOperations::fill(audio.getWritePointer(channel), in[channel], 64);
    plugin->processBlock(audio, midi);
    bool passed = true;
    for (int channel = 0; channel < 2; ++channel)
        for (int i = 0; i < 64; ++i)
            passed = passed && audio.getSample(channel, i) == out[channel];
    check(passed, "both channels come out at half their level");
    plugin->releaseResources();
    return passed ? 0 : 1;
}
