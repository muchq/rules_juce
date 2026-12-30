#!/usr/bin/env bash
# The two modes run on separate workers. Only bazel-remote's store crosses
# the job boundary, never a Bazel output base or a local action cache.
set -euo pipefail
mode=${1:?expected publish or verify}
archive=${2:?expected cache archive path}
work=$(mktemp -d)
server=
stop_server() {
    if [[ -n $server ]]; then
        kill "$server" 2>/dev/null || true
        wait "$server" || true
        server=
    fi
}
cleanup() {
    stop_server
    # The reference archive preserves read-only Bazel bundle directories.
    if [[ -d $work/reference ]]; then
        find "$work/reference" -type d -exec chmod u+w {} +
    fi
    rm -rf -- "$work"
}
trap cleanup EXIT

source ci/platform.sh
case "$(uname)" in
    Linux)
        platform=linux-amd64
        digest=6a6b64666c2238ec6b49b7b29f5e41e4149de09417a0028897c9bffe40376876
        ;;
    Darwin)
        platform=darwin-arm64
        digest=ebde44a9dd6fd645b1ee36b6bf5fe141c3e5aa193ae59f031b50cc390cd1a0a2
        ;;
esac
url=https://github.com/buchgr/bazel-remote/releases/download/v2.6.4
curl -fsSL --retry 3 "$url/bazel-remote-2.6.4-$platform" -o "$work/bazel-remote"
echo "$digest  $work/bazel-remote" | shasum -a 256 -c -
chmod +x "$work/bazel-remote"
mkdir "$work/store"
case "$mode" in
    publish) ;;
    verify) tar xf "$archive" -C "$work/store" ;;
    *) echo "Expected publish or verify" >&2; exit 1 ;;
esac

address=127.0.0.1:8379
"$work/bazel-remote" --dir "$work/store" --max_size 3 --http_address "$address" \
    --grpc_address none --access_log_level none &
server=$!
for attempt in {1..30}; do
    kill -0 "$server"
    if curl -fs "http://$address/status" >/dev/null; then break; fi
    sleep 1
done
curl -fsS "http://$address/status"
if [[ $mode == publish ]]; then
    CI_CACHE_URL="http://$address" bash ci/build.sh
    stop_server
    tar cf "$archive" -C "$work/store" .
    exit 0
fi

# No local disk cache, uploads or shared output base on the reader.
flags+=(--remote_cache="http://$address" --noremote_upload_local_results --remote_download_all)
targets=(//examples/synth:Synth_standalone //tests/host:app)
if [[ $(uname) == Darwin ]]; then targets+=(//tests/host:app_app); fi
for name in Gain Delay Synth; do
    dir=$(echo "$name" | tr '[:upper:]' '[:lower:]')
    targets+=("//examples/$dir:${name}_vst3")
    if [[ $(uname) == Darwin ]]; then targets+=("//examples/$dir:${name}_au"); fi
done
bazel "${startup[@]}" build "${flags[@]}" --nobuild "${targets[@]}"
bazel "${startup[@]}" build "${flags[@]}" --nofetch \
    --execution_log_json_file="$work/reuse.json" "${targets[@]}"
python3 ci/check_cache.py reuse "$work/reuse.json"

# Check the downloaded bytes against the producer's unsigned artifacts.
mkdir "$work/reference"
tar xf "${3:?expected plugins.tar}" -C "$work/reference"
for example in gain delay synth; do
    python3 ci/compare_bundles.py "$work/reference/$example" "bazel-bin/examples/$example"
done
if [[ $(uname) == Linux ]]; then
    cmp "$work/reference/synth/Synth" bazel-bin/examples/synth/Synth
    cmp "$work/reference/host/app" bazel-bin/tests/host/app
    # Change the actual Zig target from glibc 2.28 to 2.31.
    change=--extra_toolchains=@zig_sdk//toolchain:linux_amd64_gnu.2.31
else
    python3 ci/compare_bundles.py "$work/reference/host" bazel-bin/tests/host
    # Simulate an SDK identity change without installing a second Xcode.
    change=--action_env=JUCE_APPLE_SDK=changed-for-cache-test
fi
bazel "${startup[@]}" build "${flags[@]}" --nofetch "$change" \
    --execution_log_json_file="$work/change.json" //examples/gain:Gain_vst3
python3 ci/check_cache.py change "$work/change.json"
