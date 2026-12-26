#!/usr/bin/env bash
# For use only on disposable CI runners. AU validation requires registration.
set -euo pipefail
archive="$PWD/plugins.tar"
cd "$(mktemp -d)"
tar xf "$archive"
base=https://github.com/Tracktion/pluginval/releases/download/v1.0.4

if [[ $(uname) == Darwin ]]; then
    curl -fsSL --retry 3 "$base/pluginval_macOS.zip" -o pluginval.zip
    echo '3c4c533bda0c5059eea3ddaea752d757ee2025041f0f47e6bcb0e87f6082b29f  pluginval.zip' | shasum -a 256 -c -
    ditto -xk pluginval.zip .
    validator=./pluginval.app/Contents/MacOS/pluginval
    # Bazel outputs are read-only. Sign only the extracted, disposable copies.
    chmod -R u+w Gain.vst3 Gain.component
    codesign --force --sign - Gain.vst3
    codesign --force --sign - Gain.component
    "$validator" --strictness-level 5 --validate "$PWD/Gain.vst3"
    components="$HOME/Library/Audio/Plug-Ins/Components"
    mkdir -p "$components"
    test ! -e "$components/Gain.component"
    cp -R Gain.component "$components/"
    # Allow the system registrar to discover the new component.
    for attempt in {1..12}; do
        if auval -a | grep -E 'aufx +Gain +MchQ'; then break; fi
        sleep 2
    done
    auval -v aufx Gain MchQ
    "$validator" --strictness-level 5 --validate 'AudioUnit:Effects/aufx,Gain,MchQ'
else
    curl -fsSL --retry 3 "$base/pluginval_Linux.zip" -o pluginval.zip
    echo 'c01c49d8063965c4c2dea8324468336768f5c9139e0b1caebde14c2400b55352  pluginval.zip' | sha256sum -c -
    unzip -q pluginval.zip
    xvfb-run -a ./pluginval --strictness-level 5 --validate "$PWD/Gain.vst3"
fi
