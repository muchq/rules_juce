#!/usr/bin/env bash
# For use only on disposable CI runners. AU validation requires registration.
set -euo pipefail
smoke="$PWD/ci/launch.py"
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
    ./synth/editor_smoke
    chmod -R u+w host/app.app synth/Synth.app
    codesign --force --sign - host/app.app
    ./host/app.app/Contents/MacOS/app
    codesign --force --sign - synth/Synth.app
    python3 "$smoke" ./synth/Synth.app/Contents/MacOS/Synth
    components="$HOME/Library/Audio/Plug-Ins/Components"
    mkdir -p "$components"
    validate_plugin() {
        local path=$1 code=$2 type=${3:-aufx} group=${4:-Effects}
        # Sign only the extracted, disposable copies.
        chmod -R u+w "$path.vst3" "$path.component"
        codesign --force --sign - "$path.vst3"
        codesign --force --sign - "$path.component"
        "$validator" --strictness-level 5 --validate "$PWD/$path.vst3"
        test ! -e "$components/${path##*/}.component"
        cp -R "$path.component" "$components/"
        # Allow the system registrar to discover the new component.
        for attempt in {1..12}; do
            if auval -a | grep -E "$type +$code +MchQ"; then break; fi
            sleep 2
        done
        auval -v "$type" "$code" MchQ
        "$validator" --strictness-level 5 --validate "AudioUnit:$group/$type,$code,MchQ"
    }
    validate_plugin gain/Gain Gain
    validate_plugin delay/Delay Dlay
    validate_plugin synth/Synth Sy01 aumu Synths
else
    curl -fsSL --retry 3 "$base/pluginval_Linux.zip" -o pluginval.zip
    echo 'c01c49d8063965c4c2dea8324468336768f5c9139e0b1caebde14c2400b55352  pluginval.zip' | sha256sum -c -
    unzip -q pluginval.zip
    xvfb-run -a ./delay/editor_smoke
    xvfb-run -a ./synth/editor_smoke
    xvfb-run -a ./host/app
    xvfb-run -a ./synth/check_category gain/Gain.vst3/Contents/x86_64-linux/Gain.so Fx
    xvfb-run -a ./synth/check_category synth/Synth.vst3/Contents/x86_64-linux/Synth.so "Instrument|Synth"
    xvfb-run -a python3 "$smoke" ./synth/Synth
    for plugin in gain/Gain.vst3 delay/Delay.vst3 synth/Synth.vst3; do
        xvfb-run -a ./pluginval --strictness-level 5 --validate "$PWD/$plugin"
    done
fi
