#include <juce_audio_processors/juce_audio_processors.h>
#include <cstdio>

// Run on a validation worker with a display but no checkout of the example.
int main() {
    juce::ScopedJuceInitialiser_GUI gui;
    std::unique_ptr<juce::AudioProcessor> processor(createPluginFilter());
    juce::MemoryBlock state;
    for (int pass = 0; pass < 2; ++pass) {
        if (pass == 1) {
            processor.reset(createPluginFilter());
            processor->setStateInformation(state.getData(), static_cast<int>(state.getSize()));
        }
        const auto close = [&](juce::AudioProcessorEditor* active) {
            processor->editorBeingDeleted(active);
            delete active;
        };
        std::unique_ptr<juce::AudioProcessorEditor, decltype(close)> editor(
            processor->createEditorAndMakeActive(), close);
        if (!editor)
            return 1;
        auto image = editor->createComponentSnapshot(editor->getLocalBounds());
        // Sample inside each embedded SVG, away from anti-aliased edges.
        if (image.getPixelAt(40, 26) != juce::Colour(0xffffb75b) ||
            image.getPixelAt(56, 116) != juce::Colour(0xffffb75b)) {
            std::fprintf(stderr, "Missing embedded icon or echo trail on pass %d\n", pass);
            return 1;
        }
        auto* slider = dynamic_cast<juce::Slider*>(editor->getChildComponent(0));
        if (!slider || slider->getValue() != (pass == 0 ? 50.0 : 75.0)) {
            std::fprintf(stderr, "Unexpected Mix control on pass %d\n", pass);
            return 1;
        }
        slider->setValue(75.0, juce::sendNotificationSync);
        processor->getStateInformation(state);
    }
    std::puts("Delay rendered both SVGs and restored Mix after reopening");
}
