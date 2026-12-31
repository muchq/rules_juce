# rules_juce

Experimental Bazel rules for [JUCE 9](https://github.com/juce-framework/JUCE/releases/tag/9.0.7)
audio plug-ins. The first example builds a mono/stereo gain effect with one
automatable parameter. See the [roadmap](https://github.com/muchq/rules_juce/issues/1)
for the release criteria.

[Release preparation](.bcr/README.md) covers the 0.1.0 source archive and
the local Bazel Central Registry test. The candidate is not published yet.

## Try the example

rules_juce requires **Bazel 9.0.0 or newer**. Use Bazelisk from the repository
root to select the pinned Bazel 9.3.2. CI also builds and tests the external
Polarity consumer on Linux with Bazel 9.0.0.
The first run fetches the toolchain and source archives.

```sh
bazel test -c opt //examples/gain:gain_test
bazel build -c opt //examples/gain:Gain_vst3
# On macOS only
bazel build -c opt //examples/gain:Gain_au
```

| Native host | Output under `bazel-bin/examples/gain/` |
| --- | --- |
| Linux x86_64 | `Gain.vst3/Contents/x86_64-linux/Gain.so` |
| macOS arm64 | `Gain.vst3/Contents/MacOS/Gain` and `Gain.component/Contents/MacOS/Gain` |

### Install Gain for local testing

Close the host first. These commands copy whole bundles into your user
account and stop if a destination already exists. Move any previous Gain
bundle aside before reinstalling. Bazel leaves its outputs unsigned.

**Linux x86_64**

```sh
(
  set -e
  dest="$HOME/.vst3/Gain.vst3"
  mkdir -p "$HOME/.vst3"
  test ! -e "$dest" && test ! -L "$dest" || exit 1
  cp -R bazel-bin/examples/gain/Gain.vst3 "$dest"
  chmod -R u+w "$dest"
)
```

Rescan VST3 plug-ins in your host. If Gain is missing, check that the host
scans `~/.vst3`, then run `ldd ~/.vst3/Gain.vst3/Contents/x86_64-linux/Gain.so`
and look for missing runtime libraries. Run
`bazel test -c opt //examples/gain:bundle_test` to check the built bundle
independently of the host.

A wildcard build such as `bazel build //examples/gain:all` skips Apple-only
targets on Linux. If you request `//examples/gain:Gain_au` explicitly, Bazel
reports an unsatisfied macOS constraint (`@platforms//os:osx`). Use
`//examples/gain:Gain_vst3` on Linux or build the AU on macOS.

**macOS arm64**

Build both targets above. Ad hoc sign temporary copies before installing
them so the Audio Unit registrar discovers a signed component.

```sh
(
  set -e
  root="$HOME/Library/Audio/Plug-Ins"
  mkdir -p "$root/VST3" "$root/Components"
  test ! -e "$root/VST3/Gain.vst3" && test ! -L "$root/VST3/Gain.vst3" || exit 1
  test ! -e "$root/Components/Gain.component" && test ! -L "$root/Components/Gain.component" || exit 1
  stage="$(mktemp -d)"
  for bundle in Gain.vst3 Gain.component; do
    cp -R "bazel-bin/examples/gain/$bundle" "$stage/"
    chmod -R u+w "$stage/$bundle"
    codesign --force --sign - "$stage/$bundle"
  done
  mv "$stage/Gain.vst3" "$root/VST3/"
  mv "$stage/Gain.component" "$root/Components/"
  rmdir "$stage"
)
```

Allow a few seconds for registration, then run `auval -v aufx Gain MchQ`.
If the component is missing, check `auval -a | grep MchQ` and restart the
host. For VST3 discovery failures, verify the copy with
`codesign --verify --strict "$HOME/Library/Audio/Plug-Ins/VST3/Gain.vst3"`
and rescan in a native arm64 host. Ad hoc signing is for local testing only.

## Declare a plug-in in this repository

See [examples/gain](examples/gain) for the complete processor and tests.

```starlark
load("//juce:defs.bzl", "juce_plugin")

juce_plugin(
    name = "Gain",
    srcs = ["gain.cpp"],
    bundle_id = "com.muchq.gain",
    manufacturer = "MuchQ",
    manufacturer_code = "MchQ",
    plugin_code = "Gain",
)
```

Provide a `createPluginFilter()` factory and include
`<juce_audio_processors/juce_audio_processors.h>`. Link a `cc_test` against
`:Gain_processor` to exercise it without either wrapper. Each wrapper has
its own entry point and shares the processor. A second VST3 target, Trim,
builds the same source with different metadata to test isolation.

## Play the synth

[Synth](examples/synth) uses eight sine voices with attack, decay, sustain
and release envelopes. Hold a pad to play a note or select a MIDI input and
audio output in the standalone app's audio settings. The Level control is
automatable and saved with the processor state.

```sh
bazel test -c opt //examples/synth:synth_test
bazel build -c opt //examples/synth:Synth_vst3 //examples/synth:Synth_standalone
# Linux x86_64
bazel-bin/examples/synth/Synth
# macOS arm64
bazel build -c opt //examples/synth:Synth_au
app="$(mktemp -d)/Synth.app"
cp -R bazel-bin/examples/synth/Synth.app "$app"
chmod -R u+w "$app"
codesign --force --sign - "$app"
open "$app"
```

In [the build declaration](examples/synth/BUILD.bazel), `is_synth = True`
sets the VST3 category to `Instrument|Synth` and the AU type to `aumu`.
Set `midi_input = True` to receive notes. Use
`formats = ["vst3", "au", "standalone"]` to add a `<name>_standalone` target.
The default remains `["vst3", "au"]`. The standalone wrapper links JUCE's audio
device manager and MIDI routing to the same processor as the plug-ins.

CI presses and releases the pads, checks for stuck notes on editor close,
and starts the packaged app for five seconds. Physical audio and MIDI devices
require a separate local check.

## Embed assets in a plug-in

[Delay](examples/delay) is a mono/stereo eighth-note delay with an automatable
Mix control. It follows host tempo from 30 to 300 BPM and defaults to 120 BPM
without a valid host tempo. Its editor draws the pulse icon and echo trail
from two SVGs compiled into each plug-in.

```sh
bazel test -c opt //examples/delay:delay_test //tests/binary_data:bytes_test
bazel build -c opt //examples/delay:Delay_vst3
# On macOS only
bazel build -c opt //examples/delay:Delay_au
```

Use `juce_binary_data` to create a C++ library and pass it to `juce_plugin`
in `deps`, as in [the Delay build](examples/delay/BUILD.bazel).

```starlark
load("//juce:defs.bzl", "juce_binary_data", "juce_plugin")

juce_binary_data(
    name = "DelayArt",
    srcs = ["art/echo-trail.svg", "art/pulse.svg"],
)

juce_plugin(
    name = "Delay",
    srcs = ["delay.cpp"],
    bundle_id = "com.muchq.delay",
    manufacturer = "MuchQ",
    manufacturer_code = "MchQ",
    plugin_code = "Dlay",
    deps = [":DelayArt"],
)
```

The target name supplies the header stem and C++ namespace. Choose a unique
C++ identifier starting with a letter. Each symbol starts with `data_` and
uses the file's basename, replacing runs of punctuation with an underscore
and dropping leading and trailing punctuation. Bazel rejects collisions
including names that overlap a generated size constant.

```cpp
#include "examples/delay/DelayArt.h"

auto icon = juce::Drawable::createFromImageData(
    DelayArt::data_pulse_svg, DelayArt::data_pulse_svgSize);
```

Each pointer refers to immutable bytes with a trailing zero. The `std::size_t`
count excludes that zero. Always use the count for binary data. The generated
library requires no JUCE runtime or asset files at load time. The separate
[Polarity test](examples/consumer/polarity_test.cpp) embeds stereo test vectors
in the test executable only.

CI runs the [editor check](examples/delay/editor_smoke.cpp) on a validation
worker without the example source tree. It renders both SVGs, changes Mix,
then recreates the processor and editor and checks the recalled value and art.

## Use rules_juce in another module

The [Polarity example](examples/consumer) is a separate Bazel project. You
can copy that directory outside this repository and run these commands from
the copy with Bazelisk.

```sh
bazel test -c opt //:polarity_test
bazel build -c opt //:Polarity_vst3 //:Polarity_standalone
# On macOS only
bazel build -c opt //:Polarity_au
```

The bundles are `bazel-bin/Polarity.vst3` and `bazel-bin/Polarity.component`.
The standalone output is `bazel-bin/Polarity` on Linux or `bazel-bin/Polarity.app` on macOS.
To add the rules to an existing project, put the following in `MODULE.bazel`.

```starlark
bazel_dep(name = "rules_cc", version = "0.2.28")
bazel_dep(name = "platforms", version = "1.0.0")
bazel_dep(name = "rules_juce", version = "0.0.0")

# rules_juce is not published in the Bazel Central Registry yet.
REVISION = "1a771fb68c0e40781ab668045bf0e5892e7b49bd"

archive_override(
    module_name = "rules_juce",
    integrity = "sha256-cWxnyLHV2bE8ZyNoUpOaeGAR+IC3T2zmr11g1URlAmk=",
    strip_prefix = "rules_juce-" + REVISION,
    urls = ["https://github.com/muchq/rules_juce/archive/" + REVISION + ".tar.gz"],
)
```

Use C++17 or newer. The root module selects the toolchain. The rules'
development toolchain does not propagate to consumers. For the pinned Linux
setup, copy the Zig registration from [MODULE.bazel](examples/consumer/MODULE.bazel)
and the build flags from [.bazelrc](examples/consumer/.bazelrc). Native macOS
CI uses Xcode.

For a minimal external `BUILD.bazel`, use the [Gain declaration](#declare-a-plug-in-in-this-repository)
and [gain.cpp](examples/gain/gain.cpp) with this load statement in place of the local one.

```starlark
load("@rules_juce//juce:defs.bzl", "juce_plugin")
```

From that module's root, run `bazel build -c opt //:Gain_vst3` or, on macOS,
`bazel build -c opt //:Gain_au`. The bundles appear directly in `bazel-bin/`.

As shown in [Polarity's BUILD.bazel](examples/consumer/BUILD.bazel), a `cc_library` can depend
on `@rules_juce//juce:processors` to use JUCE types without any plug-in-specific
defines. Pass the library to `juce_plugin` via `deps`. Put public processor
headers in `hdrs` so tests depending on `:Polarity_processor` can include them
directly. Keep private headers in `srcs`.

### Build an app of your own

Use `juce_app` for an app with its own `main()` or `START_JUCE_APPLICATION`: one that isn't
a plug-in, or a plug-in's own window in place of JUCE's standalone one.

```starlark
load("@rules_juce//juce:defs.bzl", "juce_app")

juce_app(
    name = "Pad",
    srcs = ["main.cpp"],
    bundle_id = "com.muchq.pad",
    icon = "icon.icns",
    info = {"NSMicrophoneUsageDescription": "Record what you play."},
    version = "1.2.3",
    deps = [":Synth_processor"],
)
```

`Pad` is the executable, and on macOS `Pad_app` is `Pad.app`. The icon and `info`, which adds
strings to `Info.plist`, are optional and apply to macOS only. Leave out the microphone text
if the app never opens an audio input. See the [example](tests/host/BUILD.bazel).

It links `@rules_juce//juce:app`: sound and MIDI devices and audio files, with ALSA on Linux
and the frameworks [below](#using-a-reduced-macos-sdk) on macOS. A library or test can depend
on that directly. To load VST3 plug-ins, use JUCE's `AudioPluginFormatManager`, as the
[host test](tests/host/host_test.cpp) does with Gain.

CI builds the example with the pinned archive and again with the current
checkout. To test local rule changes, run this from the repository root.

```sh
(cd examples/consumer && bazel test -c opt --override_module=rules_juce=../.. //...)
```

### Test a Linux VST3 under sanitizers

Linux VST3 links use `-Wl,-z,defs` by default to catch missing dependencies.
If your sanitizer runtime lives in the host executable, add
`--@rules_juce//juce:host_sanitizer_runtime` to your sanitizer configuration.
This drops the undefined-symbol check for **all** Linux VST3 imports, so keep
it out of release builds. The flag alone does not enable instrumentation.
Build the host and plug-in with matching sanitizers and load with `RTLD_NOW`
so any missing imports fail at load time.

In this checkout on Linux x86_64, install Clang and its matching compiler-rt
package (CI uses `clang-18` and `libclang-rt-18-dev`), then run

```sh
bazel test --config=sanitize --repo_env=CC=clang-18 //examples/gain:bundle_test
```

This configuration uses local Clang for ASan and UBSan. The test opens the
packaged Gain module, checks its factory category and creates a VST3
component. It verifies stereo output at unity, sends a half-gain automation
point and checks that the gain persists into a shorter block. It then stops
processing, releases the component and factory, calls `ModuleExit` and
verifies that `dlclose` unloaded the module.

### Using a reduced macOS SDK

The `llvm` 0.8.25 toolchain's default framework set is too small for JUCE.
The `osx.frameworks` list replaces the defaults, so include both the defaults
and the frameworks needed by transitive headers. See [MoonBase's framework list](https://github.com/muchq/MoonBase/blob/e7091ef6dfd7bb3d48625e1c1c10407f561453fa/bazel/tools.MODULE.bazel#L10-L56).
If headers are missing, check that the SDK includes `FontServices` for
`ApplicationServices` symlinks and `PrintCore` for CUPS headers. Include the
headers in the SDK without linking private frameworks.

For standalone builds, also include `CoreAudioKit` and `DiscRecording` in
`osx.frameworks`. The linked MoonBase list omits both. JUCE's
[`juce_audio_utils` module](https://github.com/juce-framework/JUCE/blob/9.0.7/modules/juce_audio_utils/juce_audio_utils.h#L55)
declares both frameworks on macOS. To verify the reduced SDK, include
`"standalone"` in your plug-in's `formats` and build its `<name>_standalone`
target. For example, run `bazel build -c opt //:Polarity_standalone` from
the [Polarity module](examples/consumer).

## Distribute macOS bundles

[tools/macos_release.py](tools/macos_release.py) runs on a trusted Mac with
Python 3 and Xcode. It takes built bundles as inputs and creates a disk
image outside Bazel. Signing keys, credentials and notarized outputs stay
out of Bazel actions and remote caches. Use only inputs you trust and are
licensed to distribute.

### Rehearse locally

Build the three Synth formats and create an ad hoc signed image. This
mode needs no developer account and never submits anything to Apple.

```sh
bazel build -c opt //examples/synth:Synth_vst3 //examples/synth:Synth_au //examples/synth:Synth_standalone
mkdir -p dist
python3 tools/macos_release.py --ad-hoc --output dist/Synth-local.dmg \
  bazel-bin/examples/synth/Synth.vst3 \
  bazel-bin/examples/synth/Synth.component \
  bazel-bin/examples/synth/Synth.app
```

Only pass the formats you need. The tool accepts the single-executable
layout generated by these rules. It rejects extra files, nested code and
symlinks inside a bundle. Choose a new output name each time. CI signs
copies, verifies the disk image, mounts it read-only and checks each
signature. The local image is for testing only.

### Sign and notarize for distribution

Use a **Developer ID Application** certificate with its private key in
your Keychain. Find the full identity with
`security find-identity -v -p codesigning`. Store credentials once with
`xcrun notarytool store-credentials rules-juce-release` and follow Apple's
prompts. Keep passwords and private keys out of the repository.

Replace the sample identity below with yours. This command submits the
signed disk image to Apple and waits for the result.

```sh
python3 tools/macos_release.py \
  --identity 'Developer ID Application: Example Company (TEAMID1234)' \
  --keychain-profile rules-juce-release --output dist/Synth.dmg \
  bazel-bin/examples/synth/Synth.vst3 \
  bazel-bin/examples/synth/Synth.component \
  bazel-bin/examples/synth/Synth.app
```

The tool signs each staged bundle with hardened runtime and a secure
timestamp, verifies its signature, then creates and signs the disk image.
For a standalone app that captures microphone input, add `--audio-input`.
This grants the audio-input entitlement to apps only. The host controls
audio capture for plug-ins.

Only an `Accepted` submission proceeds to stapling, ticket validation and
Gatekeeper assessment. Distribute the **final DMG**. The ticket is stapled
to that container. Copy the app to Applications and install the plug-ins
from the mounted image using the [local search paths](#install-gain-for-local-testing).
Keep the Developer ID signatures intact by skipping the local signing commands.

If Apple rejects a submission, use the printed submission ID with
`xcrun notarytool log SUBMISSION_ID --keychain-profile rules-juce-release`.
The tool removes staging files on failure. Before publishing, test the
downloaded image on a separate Mac, including host discovery, audio,
automation and session recall. See Apple's
[notarization guidance](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

## Build boundaries

- Linux uses the pinned Zig/Clang toolchain, libc++ and glibc ABI, with
  [checksummed Debian headers and link libraries](juce/linux.bzl).
  Hosts need the normal X11, FreeType and Fontconfig runtimes. Standalone apps
  also need ALSA (`libasound.so.2`). No local
  JUCE checkout, Projucer, CMake or system development packages are needed.
- macOS CI selects Xcode 26.6 (17F113) and SDK 26.5, and builds bundles that
  need macOS 26 or later. The Xcode and SDK remain external platform inputs.
  Compilation uses JUCE's Objective-C++ module variants.
- [CI](.github/workflows/ci.yml) resolves dependencies before running the
  sandboxed build with repository fetching disabled. Separate disposable
  runners validate copies with pluginval at strictness 5 and macOS auval.
  The required build jobs also compare independent builds before signing.
  Each validation job also checks cache reuse on a fresh worker.

### Licensing

The original rules, tools and examples in this repository are licensed under
the [Apache License, Version 2.0](LICENSE) (SPDX `Apache-2.0`).

JUCE is fetched separately under its [own license terms](https://github.com/juce-framework/JUCE/blob/9.0.7/LICENSE.md).
Review its AGPLv3 and commercial licensing options before distributing a plug-in.

`@rules_juce//juce:notices` is what a distributed plug-in has to say about JUCE and the
libraries inside it. It is a JSON list, where each entry has a `name`, `version`,
`license` and `text`. [notices.bzl](juce/notices.bzl) makes it from JUCE's own
bill of materials for the modules these rules compile, and the fetch fails if a
library there has no license file. Embed it with `juce_binary_data`, and add
notices for whatever else you compile in.

### Unsigned build inputs

The following actions run without a shell. The [analysis tests](tests/actions.bzl)
inspect the tools, arguments, declared files and fixed environment on example targets.

| Action | Inputs | Outputs |
| --- | --- | --- |
| Resource declarations | Namespace and asset basenames, sorted by basename | C++ header written by Bazel |
| `JuceBinaryData` | Exec-platform `embed` tool, asset files, symbols, header name and namespace | C++ source with embedded bytes |
| Apple metadata | Template in [plist.bzl](juce/plist.bzl) and attributes in [defs.bzl](juce/defs.bzl) | Plist written by Bazel |
| `JuceBundle` | Exec-platform `bundle` tool, linked binary, bundle layout, and Apple plist and icon where applicable | One directory containing the finished unsigned bundle |

The generated plug-in and standalone links disable Bazel stamping. JUCE's
`Time::getCompilationDate()` reports local noon on January 1, 2000. This
fixed value keeps the date parseable across toolchains. A generated source
replaces JUCE 9.0.7's `juce_core_CompilationTime.cpp` and supplies its two
date and time strings without changing compiler macros. Consumer sources
that embed their own dates or absolute paths can still make a
build depend on the machine or the clock.

#### Why keep the current macOS packager?

[`rules_apple` 5.5.0's `macos_bundle`](https://github.com/bazelbuild/rules_apple/blob/5.5.0/doc/rules-macos.md#macos_bundle)
supports custom extensions, plist merging and resources. Its
[implementation](https://github.com/bazelbuild/rules_apple/blob/5.5.0/apple/internal/macos_rules.bzl#L581-L604)
links a loadable bundle from dependencies and manages an archive and
[signing options](https://github.com/bazelbuild/rules_apple/blob/5.5.0/apple/internal/macos_rules.bzl#L724-L744).
Adopting it would change the wrapper link and require checking the output
layout and signing behavior again. Keep the existing shared staging tool
for the current single-binary bundles. Revisit this choice if the examples
need embedded frameworks, asset catalogs or Apple-specific resource processing.

### Reproduce the CI comparison

From a clean checkout run `bash ci/build.sh`, then `bash ci/reproduce.sh`.
Both platforms need Bazelisk and Python 3. Linux also needs Docker, and
macOS needs the pinned Xcode.
The second script extracts `HEAD` to a new path, uses a fresh Bazel output
base and copies only cached downloads. It rebuilds and reruns the processor
tests with repository downloads disabled.

Both rebuilds use a checksummed Bazel binary and rerun the tests without
cached results. Linux runs in a Debian container with networking disabled,
runtime libraries and no host development headers or pkg-config. macOS
starts with an empty home and a minimal environment. A sandbox profile
restricts repository setup, then Bazel's Darwin sandbox restricts build and
test actions with fetching disabled. Both block external network access,
the original checkout, `/opt/homebrew` and `/usr/local`. Xcode, the SDK
and system tools remain host inputs.

The [isolation test](ci/isolation/probe.cpp) tries to open the original
README and select an external UDP route without sending any packets. Both
operations must fail inside the rebuild and succeed on the host. On macOS
the test also runs under the repository setup profile. The probe requires
the CI setup and is excluded from ordinary `bazel test //...` runs.

The isolated build enables `--stamp` to exercise the rules' stamping policy.
CI compares bundle paths, modes, SHA-256 hashes and symlink targets, plus
the Linux standalone and app executables. It also rejects literal checkout, Bazel
output base and rebuild directory paths in file contents and symlink targets.
Filesystem modification times, archive timestamps and signatures added
by host validation are outside this comparison.

### Cross-worker remote cache test

The build job starts a checksummed [bazel-remote 2.6.4](https://github.com/buchgr/bazel-remote/releases/tag/v2.6.4)
HTTP server on loopback with an empty store. The native root build uploads
results. The independent offline rebuild keeps caching disabled. A one-day
artifact transfers the store within the same workflow run and platform.
No shared service credentials or persistent cache are needed.

After host validation, the second worker checks out the sources and starts
a new server from that snapshot. Bazel disables uploads and the local disk
cache. [The log checker](ci/check_cache.py) requires remote hits for each
example processor, format link and bundle action. CI compares the restored
unsigned outputs with the originals, including the Linux standalone and app executables.

Finally, the worker rebuilds Gain VST3 with a changed toolchain input.
Linux selects Zig's glibc 2.31 target in place of 2.28. macOS changes the
declared `JUCE_APPLE_SDK` identity to simulate an SDK upgrade with the same
installed Xcode. The processor compile and VST3 link must both miss.
Packaging can reuse a result when its input bytes are unchanged.

## Required checks

[ci/required-checks.json](ci/required-checks.json) is the GitHub branch
ruleset for the two builds and two host validation jobs. The file alone
does not enable enforcement. A repository administrator can install it once
from this checkout with the following command.

```sh
gh api --method POST repos/muchq/rules_juce/rulesets --input ci/required-checks.json
```

Check existing rulesets before installing. The macOS job names
are `build (macos)` and `validate (macos)`. Keep those names stable when
updating the runner image. For an existing ruleset, edit the two macOS
checks in place and leave both Ubuntu checks selected.
