# rules_juce

Bazel rules for building [JUCE](https://juce.com/) audio effects and instruments on macOS.

## Status

This repository contains the initial Bazel module. The plug-in rules are still in development.

## First milestone

Build one gain effect as both an Audio Unit v2 (`.component`) and a VST3 (`.vst3`) from the same processor source. Use JUCE's [CMake example](https://github.com/juce-framework/JUCE/blob/master/examples/CMake/AudioPlugin/CMakeLists.txt) as a reference for the plug-in metadata and format wrappers.

- Test the gain processor independently of the plug-in host.
- Package both bundles with Bazel and verify their exported entry points.
- Validate the Audio Unit with `auval` and both formats with [pluginval](https://github.com/Tracktion/pluginval) on macOS.

## Getting started

With [Bazelisk](https://github.com/bazelbuild/bazelisk) installed, run `bazel query //...` to check that Bazel can load the workspace.
