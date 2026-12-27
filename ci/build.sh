#!/usr/bin/env bash
set -euo pipefail

startup=(--nosystem_rc --nohome_rc)
flags=(-c opt --lockfile_mode=error --jobs=3 --disk_cache= --remote_cache=
       --repo_contents_cache= --sandbox_default_allow_network=false)

case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)
        export DEVELOPER_DIR=/Applications/Xcode_26.6.app/Contents/Developer
        xcodebuild -version | grep -Fx 'Build version 17F113'
        test "$(xcrun --sdk macosx --show-sdk-version)" = 26.5
        flags+=(--xcode_version=26.6 --macos_sdk_version=26.5
                --action_env=JUCE_APPLE_SDK=17F113-26.5 --macos_minimum_os=26.0)
        ;;
    Linux-x86_64) ;;
    *) echo "Unsupported CI platform" >&2; exit 1 ;;
esac

# Rebuild from a fresh output base with only the prefetched download cache.
if [[ -n ${REBUILD_ROOT:-} ]]; then
    startup+=(--batch --output_base="$REBUILD_ROOT/output")
    flags+=(--repository_cache="$REBUILD_ROOT/cache" --repository_disable_download)
    if [[ $(uname) == Darwin ]]; then
        flags+=(--spawn_strategy=darwin-sandbox --sandbox_block_path=/opt/homebrew
                --sandbox_block_path=/usr/local --repo_env=PATH=/usr/bin:/bin:/usr/sbin:/sbin
                --action_env=PATH=/usr/bin:/bin:/usr/sbin:/sbin)
    fi
fi

build_and_test() {
    bazel "${startup[@]}" build "${flags[@]}" --nobuild "$@"
    bazel "${startup[@]}" test "${flags[@]}" --nofetch "$@"
}

build_and_test //... //examples/synth:Synth_standalone

# Only the native build needs to inspect and archive the outputs for validation.
if [[ -n ${REBUILD_ROOT:-} ]]; then exit 0; fi
# The consumer is a separate Bzlmod root. Exercise the documented archive
# first, then run the same test against this checkout to catch API regressions.
(
    root=$PWD
    cd examples/consumer
    targets=(//:polarity_test //:Polarity_vst3 //:Polarity_standalone)
    if [[ $(uname) == Darwin ]]; then targets+=(//:Polarity_au); fi
    flags+=(--nocache_test_results)
    echo "Testing the pinned rules_juce archive"
    build_and_test "${targets[@]}"
    echo "Testing the rules_juce checkout"
    flags+=(--override_module="rules_juce=$root")
    build_and_test "${targets[@]}"
)
git diff --exit-code -- MODULE.bazel.lock examples/consumer/MODULE.bazel.lock
# tar preserves execute bits across the artifact upload/download boundary.
archive="$PWD/plugins.tar"
cd bazel-bin/examples
files=(delay/editor_smoke synth/editor_smoke)
if [[ $(uname) == Darwin ]]; then
    files+=(synth/Synth.app)
    test -x synth/Synth.app/Contents/MacOS/Synth
    test "$(plutil -extract CFBundlePackageType raw synth/Synth.app/Contents/Info.plist)" = APPL
    test "$(plutil -extract AudioComponents.0.type raw synth/Synth.component/Contents/Info.plist)" = aumu
else
    files+=(synth/Synth synth/check_category)
    test -x synth/Synth
fi
for name in Gain Delay Synth; do
    dir=$(echo "$name" | tr '[:upper:]' '[:lower:]')
    files+=("$dir/$name.vst3")
    if [[ $(uname) == Darwin ]]; then
        files+=("$dir/$name.component")
        nm -gU "$dir/$name.component/Contents/MacOS/$name" | grep " _${name}AUFactory$"
        nm -gU "$dir/$name.vst3/Contents/MacOS/$name" | grep ' _GetPluginFactory$'
        for bundle in "$dir/$name.component" "$dir/$name.vst3"; do
            plutil -lint "$bundle/Contents/Info.plist"
            otool -l "$bundle/Contents/MacOS/$name" | grep -E '^ +minos 26\.0$'
        done
    else
        nm -D --defined-only "$dir/$name.vst3/Contents/x86_64-linux/$name.so" | grep ' GetPluginFactory$'
    fi
done
tar -cf "$archive" "${files[@]}"
