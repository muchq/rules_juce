"""Package rules_juce's single-executable bundles outside the Bazel build."""

import argparse
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile


def stage(source, folder):
    """Accept only the layout produced by juce/bundle.cpp, without following links."""
    if source.suffix not in {".app", ".vst3", ".component"} or source.is_symlink():
        raise ValueError(f"Expected a rules_juce bundle directory: {source}")
    binary = Path("Contents/MacOS") / source.stem
    info = Path("Contents/Info.plist")
    expected = {Path("Contents"), binary.parent, binary, info}
    entries = list(source.rglob("*"))
    if (any(p.is_symlink() for p in entries)
            or {p.relative_to(source) for p in entries} != expected
            or not (source / binary).is_file() or not (source / info).is_file()):
        raise ValueError(f"Unexpected bundle layout: {source}")
    with (source / info).open("rb") as stream:
        metadata = plistlib.load(stream)
    if metadata.get("CFBundleExecutable") != source.stem:
        raise ValueError(f"CFBundleExecutable does not match {source.name}")

    bundle = folder / source.name
    (bundle / binary.parent).mkdir(parents=True)
    for path, mode in ((binary, 0o755), (info, 0o644)):
        shutil.copyfile(source / path, bundle / path)
        (bundle / path).chmod(mode)
    return bundle


def run(*args):
    subprocess.run(args, check=True)


def sign(path, identity, *options):
    timestamp = "--timestamp=none" if identity == "-" else "--timestamp"
    run("codesign", "--force", "--sign", identity, timestamp, *options, path)
    run("codesign", "--verify", "--strict", "--verbose=2", path)


def notarize(image, profile):
    result = subprocess.run(
        ["xcrun", "notarytool", "submit", image, "--keychain-profile", profile,
         "--wait", "--output-format", "json"],
        stdout=subprocess.PIPE, text=True,
    )
    # Keep the submission ID available for notarytool log, even on rejection.
    print(result.stdout, flush=True)
    result.check_returncode()
    if json.loads(result.stdout).get("status") != "Accepted":
        raise ValueError("Apple did not accept this submission")
    run("xcrun", "stapler", "staple", image)
    run("xcrun", "stapler", "validate", image)
    run("spctl", "--assess", "--type", "open", "--context", "context:primary-signature",
        "--verbose=2", image)


def package(sources, output, identity, profile, audio_input=False):
    if identity == "-":
        if profile is not None:
            raise ValueError("Ad hoc signing cannot use a notary profile")
    elif not identity.startswith("Developer ID Application: ") or not profile:
        raise ValueError("Distribution requires a Developer ID Application identity and a Keychain profile")
    if audio_input and not any(p.suffix == ".app" for p in sources):
        raise ValueError("--audio-input requires a standalone app")
    parent = output.parent.resolve(strict=True)
    if output.suffix != ".dmg" or "bazel-out" in parent.parts:
        raise ValueError("Choose a .dmg destination outside Bazel outputs")
    if any(source.resolve() in (parent, *parent.parents) for source in sources):
        raise ValueError("Choose a destination outside the input bundles")
    if os.path.lexists(output):
        raise FileExistsError(output)

    with tempfile.TemporaryDirectory(dir=parent) as tmp:
        work = Path(tmp)
        folder = work / "payload"
        folder.mkdir()
        bundles = [stage(source, folder) for source in sources]
        for bundle in bundles:
            options = ["--options", "runtime"]
            if audio_input and bundle.suffix == ".app":
                entitlements = work / "audio.plist"
                entitlements.write_bytes(plistlib.dumps({"com.apple.security.device.audio-input": True}))
                options.extend(["--entitlements", entitlements])
            sign(bundle, identity, *options)

        image = work / "release.dmg"
        run("hdiutil", "create", "-format", "UDZO", "-fs", "HFS+", "-volname",
            "Audio Plug-ins", "-srcfolder", folder, image)
        sign(image, identity)
        run("hdiutil", "verify", image)
        if profile:
            notarize(image, profile)
        # Publish only a complete image. Never replace an existing release.
        os.link(image, output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--ad-hoc", action="store_true", help="Local rehearsal without Apple submission")
    mode.add_argument("--identity", help="Full Developer ID Application certificate name")
    parser.add_argument("--keychain-profile", help="Stored notarytool credential profile")
    parser.add_argument("--audio-input", action="store_true", help="Enable audio input in standalone apps")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("bundles", type=Path, nargs="+")
    args = parser.parse_args()
    if sys.platform != "darwin":
        parser.error("Run on macOS with Xcode installed")
    if args.identity == "-":
        parser.error("Use --ad-hoc for a local rehearsal")
    try:
        package(args.bundles, args.output, "-" if args.ad_hoc else args.identity,
                args.keychain_profile, args.audio_input)
    except (OSError, ValueError, plistlib.InvalidFileException, subprocess.CalledProcessError) as exc:
        sys.exit(f"Packaging failed: {exc}")
    print(f"Created {args.output}")


if __name__ == "__main__":
    main()
