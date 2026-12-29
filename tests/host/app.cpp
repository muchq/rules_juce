#include <juce_audio_utils/juce_audio_utils.h>

#include <cmath>
#include <cstdio>
#include <memory>

// What an app needs beyond a plug-in: audio files, and somewhere to play.
int main() {
    const juce::ScopedJuceInitialiser_GUI juce;
    constexpr int frames = 64;
    const float levels[] = {0.5f, -0.25f};
    juce::AudioBuffer<float> song(2, frames);
    for (int channel = 0; channel < 2; ++channel)
        juce::FloatVectorOperations::fill(song.getWritePointer(channel), levels[channel], frames);

    juce::MemoryBlock file;
    juce::WavAudioFormat wav;
    {
        std::unique_ptr<juce::OutputStream> stream =
            std::make_unique<juce::MemoryOutputStream>(file, false);
        const auto writer = wav.createWriterFor(stream, juce::AudioFormatWriterOptions()
                                                            .withSampleRate(48000)
                                                            .withNumChannels(2)
                                                            .withBitsPerSample(24));
        if (writer == nullptr || !writer->writeFromAudioSampleBuffer(song, 0, frames)) {
            std::fprintf(stderr, "Could not write a WAV\n");
            return 1;
        }
    }
    const std::unique_ptr<juce::AudioFormatReader> reader(
        wav.createReaderFor(new juce::MemoryInputStream(file, false), true));
    if (reader == nullptr || reader->numChannels != 2 || reader->lengthInSamples != frames ||
        reader->sampleRate != 48000) {
        std::fprintf(stderr, "Could not read the WAV back\n");
        return 1;
    }
    song.clear();
    reader->read(&song, 0, frames, 0, true, true);
    for (int channel = 0; channel < 2; ++channel)
        for (int i = 0; i < frames; ++i)
            if (std::abs(song.getSample(channel, i) - levels[channel]) > 1e-5f) {
                std::fprintf(stderr, "Channel %d differs at %d\n", channel, i);
                return 1;
            }

    // A machine without a sound card is no failure.
    juce::AudioDeviceManager devices;
    const auto error = devices.initialiseWithDefaultDevices(0, 2);
    std::printf("WAV round trip passed. Audio device: %s\n",
                error.isEmpty() ? "opened" : error.toRawUTF8());
    return 0;
}
