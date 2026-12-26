#!/usr/bin/env bash
set -euo pipefail

startup=(--nosystem_rc --nohome_rc)
flags=(-c opt --lockfile_mode=error --jobs=3 --disk_cache= --remote_cache=
       --repo_contents_cache= --sandbox_default_allow_network=false)
bundles=(Gain.vst3)
case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)
        export DEVELOPER_DIR=/Applications/Xcode_26.6.app/Contents/Developer
        xcodebuild -version | grep -Fx 'Build version 17F113'
        test "$(xcrun --sdk macosx --show-sdk-version)" = 26.5
        flags+=(--xcode_version=26.6 --macos_sdk_version=26.5
                --action_env=JUCE_APPLE_SDK=17F113-26.5 --macos_minimum_os=26.0)
        bundles+=(Gain.component)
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

build_and_test //...

# Only the native build needs to inspect and archive the outputs for validation.
if [[ -n ${REBUILD_ROOT:-} ]]; then exit 0; fi
# The consumer is a separate Bzlmod root. Exercise the documented archive
# first, then run the same test against this checkout to catch API regressions.
(
    root=$PWD
    cd examples/consumer
    targets=(//:polarity_test //:Polarity_vst3)
    if [[ $(uname) == Darwin ]]; then targets+=(//:Polarity_au); fi
    flags+=(--nocache_test_results)
    echo "Testing the pinned rules_juce archive"
    build_and_test "${targets[@]}"
    echo "Testing the rules_juce checkout"
    flags+=(--override_module="rules_juce=$root")
    build_and_test "${targets[@]}"
)
git diff --exit-code -- MODULE.bazel.lock examples/consumer/MODULE.bazel.lock
cd bazel-bin/examples/gain
if [[ $(uname) == Darwin ]]; then
    nm -gU Gain.component/Contents/MacOS/Gain | grep ' _GainAUFactory$'
    nm -gU Gain.vst3/Contents/MacOS/Gain | grep ' _GetPluginFactory$'
    plutil -lint Gain.component/Contents/Info.plist Gain.vst3/Contents/Info.plist
    for bundle in Gain.component Gain.vst3; do
        otool -l "$bundle/Contents/MacOS/Gain" | grep -E '^ +minos 26\.0$'
    done
else
    nm -D --defined-only Gain.vst3/Contents/x86_64-linux/Gain.so | grep ' GetPluginFactory$'
fi
# tar preserves execute bits across the artifact upload/download boundary.
tar -cf "$OLDPWD/plugins.tar" "${bundles[@]}"
