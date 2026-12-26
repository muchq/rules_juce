#!/usr/bin/env bash
set -euo pipefail

flags=(-c opt --lockfile_mode=error --jobs=3)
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

# Resolve the same target graph before disabling repository fetches.
bazel build "${flags[@]}" --nobuild //...
bazel test "${flags[@]}" --nofetch --sandbox_default_allow_network=false //...
git diff --exit-code -- MODULE.bazel.lock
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
