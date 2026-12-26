#include <juce_audio_processors/juce_audio_processors.h>
#include <cstdio>

int main() {
    juce::ScopedJuceInitialiser_GUI gui;
    std::unique_ptr<juce::AudioProcessor> processor(createPluginFilter());
    processor->prepareToPlay(48000, 512);
    juce::AudioBuffer<float> audio(2, 512);
    juce::MidiBuffer midi;
    auto render = [&] {
        processor->processBlock(audio, midi);
        return audio.getMagnitude(0, 512);
    };
    const auto close = [&](juce::AudioProcessorEditor* active) {
        processor->editorBeingDeleted(active);
        delete active;
    };
    std::unique_ptr<juce::AudioProcessorEditor, decltype(close)> editor(
        processor->createEditorAndMakeActive(), close);
    if (!editor)
        return 1;
    int count = 0;
    for (auto* child : editor->getChildren()) {
        auto* pad = dynamic_cast<juce::TextButton*>(child);
        if (!pad)
            continue;
        pad->setState(juce::Button::buttonDown);
        if (render() <= 0)
            return 1;
        // Close with the last pad held to exercise the editor's cleanup.
        if (++count == 12)
            break;
        pad->setState(juce::Button::buttonNormal);
        for (int i = 0; i < 16; ++i)
            render();
        if (render() != 0)
            return 1;
    }
    editor.reset();
    for (int i = 0; i < 16; ++i)
        render();
    if (count != 12 || render() != 0)
        return 1;
    processor->releaseResources();
    std::puts("Synth rendered all pads and released the held note on close");
}
