#!/usr/bin/env bash
set -euo pipefail

analysis=(bazel)
test_flags=(--nofetch)
targets=(//... //examples/synth:Synth_standalone)
source ci/platform.sh

# Rebuild from a fresh output base with only the prefetched download cache.
if [[ -n ${REBUILD_ROOT:-} ]]; then
    startup+=(--batch --output_base="$REBUILD_ROOT/output")
    targets+=(//ci/isolation:probe)
    # Plug-in links must ignore workspace status even when the caller enables stamping.
    flags+=(--stamp)
    flags+=(--repository_cache="$REBUILD_ROOT/cache" --repository_disable_download
            --nocache_test_results --test_env=ORIGINAL_README="$ORIGINAL_CHECKOUT/README.md")
    if [[ $(uname) == Darwin ]]; then
        # Cover repository helpers as well as the later sandboxed actions.
        # Use separate profiles so Bazel never has to nest sandbox-exec.
        profile=(/usr/bin/sandbox-exec -D "ORIGINAL_CHECKOUT=$ORIGINAL_CHECKOUT"
                 -f ci/isolation/analysis.sb)
        analysis=("${profile[@]}" "$REBUILD_ROOT/bazel")
        # Bazel cannot register darwin-sandbox inside the analysis profile,
        # even with --nobuild. Require that strategy only when actions run.
        test_flags+=(--spawn_strategy=darwin-sandbox --sandbox_block_path="$ORIGINAL_CHECKOUT"
                     --sandbox_block_path=/opt/homebrew --sandbox_block_path=/usr/local)
        flags+=(--repo_env=PATH=/usr/bin:/bin:/usr/sbin:/sbin
                --action_env=PATH=/usr/bin:/bin:/usr/sbin:/sbin)
    fi
elif [[ -n ${CI_CACHE_URL:-} ]]; then
    # Only the native root build writes to this run's initially empty cache.
    flags+=(--remote_cache="$CI_CACHE_URL" --noremote_accept_cached --noremote_cache_async)
fi

build_and_test() {
    "${analysis[@]}" "${startup[@]}" build "${flags[@]}" --nobuild "$@"
    bazel "${startup[@]}" test "${flags[@]}" "${test_flags[@]}" "$@"
}

build_and_test "${targets[@]}"

# Only the native build needs to inspect and archive the outputs for validation.
if [[ -n ${REBUILD_ROOT:-} ]]; then
    if [[ $(uname) == Darwin ]]; then
        # Check the repository profile independently of Bazel's action sandbox.
        ORIGINAL_README="$ORIGINAL_CHECKOUT/README.md" "${profile[@]}" bazel-bin/ci/isolation/probe
    fi
    exit 0
fi
if [[ $(uname) == Linux ]]; then
    python3 ci/check_linux_formats.py bazel "${startup[@]}" build "${flags[@]}" --nofetch
fi

# The consumer is a separate Bzlmod root. Exercise the documented archive
# first, then run the same test against this checkout to catch API regressions.
(
    root=$PWD
    cd examples/consumer
    targets=(//:polarity_test //:Polarity_vst3 //:Polarity_standalone)
    if [[ $(uname) == Darwin ]]; then targets+=(//:Polarity_au); fi
    flags+=(--nocache_test_results --remote_cache=)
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
app=host/app
if [[ $(uname) == Darwin ]]; then
    app=host/app.app
    plist=../tests/host/app.app/Contents/Info.plist
    plutil -lint "$plist"
    test "$(plutil -extract CFBundleIdentifier raw "$plist")" = com.muchq.host-app
    test "$(plutil -extract LSApplicationCategoryType raw "$plist")" = public.app-category.music
    icon="$(plutil -extract CFBundleIconFile raw "$plist").icns"
    sips -g pixelWidth "../tests/host/app.app/Contents/Resources/$icon" | grep -E 'pixelWidth: 128$'
fi
tar -cf "$archive" "${files[@]}" -C ../tests "$app"
