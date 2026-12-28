#include <juce_core/juce_core.h>

#include <iostream>

// The notices come from JUCE's bill of materials. This asks the source tree
// instead: every license file in what a plug-in compiles has to be in them.
int main(int argc, char** argv) {
  const auto folder = juce::File::getCurrentWorkingDirectory();
  const auto notices = juce::JSON::parse(folder.getChildFile(argv[1]));
  juce::String all;
  juce::StringArray names;
  int failures = 0;
  if (notices.isArray()) {
    for (const auto& notice : *notices.getArray()) {
      const auto text = notice["text"].toString();
      if (text.trim().isEmpty() || notice["license"].toString().isEmpty()) {
        std::cerr << notice["name"].toString() << " has no terms\n";
        ++failures;
      }
      names.add(notice["name"].toString());
      all << text << "\n";
    }
  }
  for (const auto* name : {"JUCE", "zlib", "libpng", "jpeglib", "HarfBuzz", "VST3 SDK",
                           "AudioUnitSDK"})
    if (!names.contains(name)) {
      std::cerr << "No notice for " << name << "\n";
      ++failures;
    }
  // Only the VST3 and Audio Unit wrappers are built, and none of it hosts LV2.
  for (const auto* name : {"AAX SDK", "LV2", "lilv", "serd", "sord", "sratom"})
    if (names.contains(name)) {
      std::cerr << name << " isn't compiled in\n";
      ++failures;
    }
  for (const auto* text : {"GNU AFFERO GENERAL PUBLIC LICENSE", "Independent JPEG Group",
                           "Copyright \u00a9", "Copyright (C) 2012 Grigori Goronzy",
                           "Copyright (C) 2012 Zilong Tan"})
    if (!all.contains(juce::String::fromUTF8(text))) {
      std::cerr << "The notices don't say " << text << "\n";
      ++failures;
    }
  if (argc < 10) {
    std::cerr << "Only " << argc - 2 << " license files to look for\n";
    ++failures;
  }
  for (int i = 2; i < argc; ++i)
    if (!all.contains(folder.getChildFile(argv[i]).loadFileAsString().trim())) {
      std::cerr << argv[i] << " is in no notice\n";
      ++failures;
    }
  return failures == 0 ? 0 : 1;
}
