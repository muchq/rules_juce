# rules_juce

Experimental Bazel rules for [JUCE 9](https://github.com/juce-framework/JUCE/releases/tag/9.0.7)
audio plug-ins. The first example builds a mono/stereo gain effect with one
automatable parameter. See the [roadmap](https://github.com/muchq/rules_juce/issues/1)
for the release criteria.

## Try the example

Use Bazelisk from the repository root. The repository pins Bazel 9.3.2.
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

Copy the whole bundle to a host search path for local testing. The build never
installs or registers plug-ins. On macOS, make the copy writable and sign
it before loading it locally. For example, run `chmod -R u+w /path/to/Gain.component`
and then `codesign --force --sign - /path/to/Gain.component`.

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

## Use rules_juce in another module

The [Polarity example](examples/consumer) is a separate Bazel project. You
can copy that directory outside this repository and run these commands from
the copy with Bazelisk.

```sh
bazel test -c opt //:polarity_test
bazel build -c opt //:Polarity_vst3
# On macOS only
bazel build -c opt //:Polarity_au
```

The bundles are `bazel-bin/Polarity.vst3` and `bazel-bin/Polarity.component`.
To add the rules to an existing project, put the following in `MODULE.bazel`.

```starlark
bazel_dep(name = "rules_cc", version = "0.2.28")
bazel_dep(name = "platforms", version = "1.0.0")
bazel_dep(name = "rules_juce", version = "0.0.0")

# rules_juce is not published in the Bazel Central Registry yet.
REVISION = "ae42e83d7c200cc05da2ed68c5c523063df92e3d"

archive_override(
    module_name = "rules_juce",
    integrity = "sha256-UCMuaYpgNIjejFwWkZLHOPTp/adsA0bxi/1i0Epz9pU=",
    strip_prefix = "rules_juce-" + REVISION,
    urls = ["https://github.com/muchq/rules_juce/archive/" + REVISION + ".tar.gz"],
)
```

Use C++17 or newer. The root module selects the toolchain. The rules'
development toolchain does not propagate to consumers. For the pinned Linux
setup, copy the Zig registration from [MODULE.bazel](examples/consumer/MODULE.bazel)
and the build flags from [.bazelrc](examples/consumer/.bazelrc). Native macOS
CI uses Xcode.

In your [BUILD.bazel](examples/consumer/BUILD.bazel), load the macro with
`load("@rules_juce//juce:defs.bzl", "juce_plugin")`. A `cc_library` can depend
on `@rules_juce//juce:processors` to use JUCE types without any plug-in-specific
defines. Pass the library to `juce_plugin` via `deps`. Put public processor
headers in `hdrs` so tests depending on `:Polarity_processor` can include them
directly. Keep private headers in `srcs`.

CI builds the example with the pinned archive and again with the current
checkout. To test local rule changes, run this from the repository root.

```sh
(cd examples/consumer && bazel test -c opt --override_module=rules_juce=../.. //...)
```

### Using a reduced macOS SDK

The `llvm` 0.8.25 toolchain's default framework set is too small for JUCE.
The `osx.frameworks` list replaces the defaults, so include both the defaults
and the frameworks needed by transitive headers. See [MoonBase's framework list](https://github.com/muchq/MoonBase/blob/e7091ef6dfd7bb3d48625e1c1c10407f561453fa/bazel/tools.MODULE.bazel#L10-L56).
If headers are missing, check that the SDK includes `FontServices` for
`ApplicationServices` symlinks and `PrintCore` for CUPS headers. Include the
headers in the SDK without linking private frameworks.

## Build boundaries

- Linux uses the pinned Zig/Clang toolchain, libc++ and glibc ABI, with
  [checksummed Debian 13 headers and link libraries](juce/linux.bzl).
  Hosts need the normal X11, FreeType and Fontconfig runtimes. No local
  JUCE checkout, Projucer, CMake or system development packages are needed.
- macOS CI selects Xcode 26.6 (17F113) and SDK 26.5, and builds bundles that
  need macOS 26 or later. The Xcode and SDK remain external platform inputs.
  Compilation uses JUCE's Objective-C++ module variants.
- [CI](.github/workflows/ci.yml) resolves dependencies before running the
  sandboxed build with repository fetching disabled. Separate disposable
  runners validate copies with pluginval at strictness 5 and macOS auval.
  The required build jobs also compare independent builds before signing.
  Cross-worker remote cache reuse remains open.
- The examples cover VST3 and AUv2. Standalone apps and editor assets
  are tracked in the roadmap.

JUCE is fetched separately under its [own license terms](https://github.com/juce-framework/JUCE/blob/9.0.7/LICENSE.md).
Review its AGPLv3 and commercial licensing options before distributing a plug-in.

### Reproduce the CI comparison

From a clean checkout run `bash ci/build.sh`, then `bash ci/reproduce.sh`.
Both platforms need Bazelisk and Python 3. Linux also needs Docker, and
macOS needs the pinned Xcode.
The second script extracts `HEAD` to a new path, uses a fresh Bazel output
base and copies only cached downloads. It rebuilds and reruns the processor
tests with repository downloads disabled.

On Linux the rebuild runs without networking in a Debian container with
runtime libraries and no host headers or pkg-config. On macOS the Darwin
sandbox blocks reads from `/opt/homebrew` and `/usr/local` during build
actions. Xcode and the SDK are still host inputs. A diff reports any change
in bundle paths, modes, SHA-256 hashes or symlink targets. Archive timestamps
and signatures added by host validation are outside this comparison.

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
