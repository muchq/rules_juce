#!/usr/bin/env bash
# Test the release as a registry dependency in a clean external module.
set -euo pipefail
source ci/platform.sh
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'find "$work" -type d -exec chmod u+w {} +; rm -rf -- "$work"' EXIT
archive=$(python3 ci/release.py "$work/dist")
if [[ $# -gt 0 ]]; then
    diff -qr "$1" "$work/dist"
fi
(cd "$work/dist" && shasum -a 256 -c SHA256SUMS)
unzip -q "$archive" '*/examples/consumer/*' -d "$work"
cd "$work"/rules_juce-*/examples/consumer
targets=(//:polarity_test //:Polarity_vst3 //:Polarity_standalone)
if [[ $(uname) == Darwin ]]; then targets+=(//:Polarity_au); fi
# The scratch lockfile records the new local registry. Keep checked-in locks intact.
bazel "${startup[@]}" --batch --output_base="$work/base" test "${flags[@]}" \
    --lockfile_mode=update --registry="file://$work/dist/registry" \
    --registry=https://bcr.bazel.build --distdir="$work/dist" "${targets[@]}"
