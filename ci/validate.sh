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
    ./delay/editor_smoke
    components="$HOME/Library/Audio/Plug-Ins/Components"
    mkdir -p "$components"
    validate_effect() {
        local path=$1 code=$2
        # Sign only the extracted, disposable copies.
        chmod -R u+w "$path.vst3" "$path.component"
        codesign --force --sign - "$path.vst3"
        codesign --force --sign - "$path.component"
        "$validator" --strictness-level 5 --validate "$PWD/$path.vst3"
        test ! -e "$components/${path##*/}.component"
        cp -R "$path.component" "$components/"
        # Allow the system registrar to discover the new component.
        for attempt in {1..12}; do
            if auval -a | grep -E "aufx +$code +MchQ"; then break; fi
            sleep 2
        done
        auval -v aufx "$code" MchQ
        "$validator" --strictness-level 5 --validate "AudioUnit:Effects/aufx,$code,MchQ"
    }
    validate_effect gain/Gain Gain
    validate_effect delay/Delay Dlay
else
    curl -fsSL --retry 3 "$base/pluginval_Linux.zip" -o pluginval.zip
    echo 'c01c49d8063965c4c2dea8324468336768f5c9139e0b1caebde14c2400b55352  pluginval.zip' | sha256sum -c -
    unzip -q pluginval.zip
    xvfb-run -a ./delay/editor_smoke
    for plugin in gain/Gain.vst3 delay/Delay.vst3; do
        xvfb-run -a ./pluginval --strictness-level 5 --validate "$PWD/$plugin"
    done
fi
