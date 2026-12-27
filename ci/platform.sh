# Common Bazel settings for the native, isolated and cache verification builds.
startup=(--nosystem_rc --nohome_rc)
flags=(-c opt --lockfile_mode=error --jobs=3 --disk_cache= --remote_cache=
       --repo_contents_cache= --sandbox_default_allow_network=false)

case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)
        export DEVELOPER_DIR=/Applications/Xcode_26.6.app/Contents/Developer
        xcodebuild -version | grep -Fx 'Build version 17F113'
        test "$(xcrun --sdk macosx --show-sdk-version)" = 26.5
        flags+=(--xcode_version=26.6 --macos_sdk_version=26.5
                --action_env=JUCE_APPLE_SDK=17F113-26.5 --macos_minimum_os=26.0)
        ;;
    Linux-x86_64) ;;
    *) echo "Unsupported CI platform" >&2; exit 1 ;;
esac
