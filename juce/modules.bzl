"""The JUCE modules in every plug-in."""

# Each module has a single main translation unit. On Apple platforms its
# Objective-C++ version includes the C++ version. Compile only one of them.
MODULES = [
    "juce_audio_basics",
    "juce_audio_processors",
    "juce_audio_processors_headless",
    "juce_core",
    "juce_data_structures",
    "juce_events",
    "juce_graphics",
    "juce_gui_basics",
    "juce_gui_extra",
]

# And the module with their wrappers.
PLUGIN_MODULES = MODULES + ["juce_audio_plugin_client"]
