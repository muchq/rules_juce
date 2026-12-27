#!/usr/bin/env bash
# Run after ci/build.sh on the same worker. Never copy a Bazel action cache.
set -euo pipefail
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
# Bazel makes its output directories read-only. Leave the main checkout alone.
cleanup() {
    find "$work" -type d -exec chmod u+w {} +
    rm -rf -- "$work"
}
trap cleanup EXIT
mkdir "$work/source" "$work/cache"
git archive HEAD | tar -x -C "$work/source"
cache=$(bazel --nosystem_rc --nohome_rc info repository_cache)
cp -R "$cache/content_addressable" "$work/cache/"

if [[ $(uname) == Linux ]]; then
    # Use the real binary so the offline container doesn't need Bazelisk.
    version=$(cat .bazelversion)
    curl -fsSL --retry 3 "https://releases.bazel.build/$version/release/bazel-$version-linux-x86_64" -o "$work/bazel"
    echo "2e14c55c298752d71e8a0bbd762665ffce5966c9ad00ec5d1a8b82a58e7bfa06  $work/bazel" | sha256sum -c -
    chmod +x "$work/bazel"
    image=$(docker build --quiet - < ci/linux.Dockerfile)
    # Keep absolute paths identical inside and outside the container so the
    # bazel-bin symlink still resolves when the host compares both builds.
    docker run --rm --network none --user "$(id -u):$(id -g)" \
        -e USER=builder -e HOME="$work" -e REBUILD_ROOT="$work" \
        -e HERMETIC_CC_TOOLCHAIN_CACHE_PREFIX=/tmp/zig-cache \
        -v "$work:$work" -v "$work/bazel:/usr/bin/bazel:ro" -w "$work/source" \
        "$image" bash ci/build.sh
else
    (cd "$work/source" && REBUILD_ROOT="$work" bash ci/build.sh)
fi

cmp MODULE.bazel.lock "$work/source/MODULE.bazel.lock"
if [[ $(uname) == Linux ]]; then
    test -x "$work/source/bazel-bin/examples/synth/Synth"
    cmp bazel-bin/examples/synth/Synth "$work/source/bazel-bin/examples/synth/Synth"
fi
for example in gain delay synth; do
    python3 ci/compare_bundles.py "bazel-bin/examples/$example" "$work/source/bazel-bin/examples/$example"
done
