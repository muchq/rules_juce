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
output_base=$(bazel --nosystem_rc --nohome_rc info output_base)
cache=$(bazel --nosystem_rc --nohome_rc info repository_cache)
cp -R "$cache/content_addressable" "$work/cache/"

# Resolve Bazel before going offline. Neither rebuild needs a Bazelisk cache.
original=$(pwd -P)
version=$(cat .bazelversion)
if [[ $(uname) == Linux ]]; then
    platform=linux-x86_64
    digest=2e14c55c298752d71e8a0bbd762665ffce5966c9ad00ec5d1a8b82a58e7bfa06
else
    platform=darwin-arm64
    digest=33fc3b489d159a86be0b465e9d1a58e5d03d2cc55faa87d8a19cd4de0a65f569
fi
curl -fsSL --retry 3 "https://releases.bazel.build/$version/release/bazel-$version-$platform" -o "$work/bazel"
echo "$digest  $work/bazel" | shasum -a 256 -c -
chmod +x "$work/bazel"

if [[ $(uname) == Linux ]]; then
    image=$(docker build --quiet - < ci/linux.Dockerfile)
    # Keep absolute paths identical inside and outside the container so the
    # bazel-bin symlink still resolves when the host compares both builds.
    docker run --rm --network none --user "$(id -u):$(id -g)" \
        -e ORIGINAL_CHECKOUT="$original" -e USER=builder -e HOME="$work" -e REBUILD_ROOT="$work" \
        -e HERMETIC_CC_TOOLCHAIN_CACHE_PREFIX=/tmp/zig-cache \
        -v "$work:$work" -v "$work/bazel:/usr/bin/bazel:ro" -w "$work/source" \
        "$image" bash ci/build.sh
else
    mkdir "$work/home" "$work/tmp"
    (cd "$work/source" && env -i PATH="$work:/usr/bin:/bin:/usr/sbin:/sbin" \
        HOME="$work/home" TMPDIR="$work/tmp/" USER="$(id -un)" \
        ORIGINAL_CHECKOUT="$original" REBUILD_ROOT="$work" /bin/bash ci/build.sh)
fi

# A successful denial only counts if the same checks work on the host.
ORIGINAL_README="$original/README.md" "$work/source/bazel-bin/ci/isolation/probe" --control

cmp MODULE.bazel.lock "$work/source/MODULE.bazel.lock"
for example in examples/{gain,delay,synth} tests/host; do
    checks=(--reject-path "$original" --reject-path "$output_base" --reject-path "$work")
    case "$(uname) $example" in
        "Linux examples/synth") program=Synth ;;
        "Linux tests/host") program=app ;;
        *) program= ;;
    esac
    if [[ -n $program ]]; then
        test -x "$work/source/bazel-bin/$example/$program"
        checks+=(--standalone "$program")
    fi
    python3 ci/compare_bundles.py "bazel-bin/$example" \
        "$work/source/bazel-bin/$example" "${checks[@]}"
done
