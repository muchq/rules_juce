from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from tools import macos_release as release


class MacReleaseTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.output = self.root / "Synth.dmg"
        self.identity = "Developer ID Application: Example (TEAM)"
        self.bundles = [self.root / ("Synth." + kind) for kind in ("vst3", "component", "app")]
        for bundle in self.bundles:
            contents = bundle / "Contents"
            (contents / "MacOS").mkdir(parents=True)
            (contents / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": "Synth"}))
            binary = contents / "MacOS/Synth"
            binary.write_bytes(b"unsigned")
            binary.chmod(0o555)

        self.commands = []
        self.status = "Accepted"
        self.fail = None
        quiet = patch("builtins.print")
        quiet.start()
        self.addCleanup(quiet.stop)
        mock = patch.object(release.subprocess, "run", side_effect=self.apple_tool)
        mock.start()
        self.addCleanup(mock.stop)

    def apple_tool(self, args, **kwargs):
        self.commands.append(args)
        if self.fail and self.fail in args:
            raise subprocess.CalledProcessError(1, args)
        if args[0] == "codesign" and "--sign" in args and args[-1].is_dir():
            binary = args[-1] / "Contents/MacOS/Synth"
            self.assertEqual(binary.read_bytes(), b"unsigned")
            binary.write_bytes(b"signed")
            if "--entitlements" in args:
                self.assertEqual(args[-1].suffix, ".app")
                self.assertEqual(plistlib.loads(args[-2].read_bytes()),
                                 {"com.apple.security.device.audio-input": True})
        if args[:2] == ("hdiutil", "create"):
            payload = args[-2]
            self.assertEqual(sorted(p.name for p in payload.iterdir()),
                             sorted(p.name for p in self.bundles))
            args[-1].write_bytes(b"image")
        return subprocess.CompletedProcess(args, 0, stdout='{"status":"' + self.status + '"}')

    def test_distribution_signs_copies_before_submitting_one_image(self):
        release.package(self.bundles, self.output, self.identity, "profile", audio_input=True)
        signs = [c for c in self.commands if c[0] == "codesign" and "--sign" in c]
        self.assertEqual([c[-1].suffix for c in signs], [".vst3", ".component", ".app", ".dmg"])
        for cmd in signs:
            self.assertIn(self.identity, cmd)
            self.assertIn("--timestamp", cmd)
            self.assertEqual("runtime" in cmd, cmd[-1].suffix != ".dmg")
            self.assertEqual("--entitlements" in cmd, cmd[-1].suffix == ".app")
        submit, staple, validate, assess = self.commands[-4:]
        self.assertEqual(submit[:4], ["xcrun", "notarytool", "submit", signs[-1][-1]])
        self.assertIn("--wait", submit)
        self.assertIn("profile", submit)
        self.assertEqual(staple[:3], ("xcrun", "stapler", "staple"))
        self.assertEqual(validate[:3], ("xcrun", "stapler", "validate"))
        self.assertEqual(assess[0], "spctl")
        self.assertEqual(self.output.read_bytes(), b"image")
        for bundle in self.bundles:
            binary = bundle / "Contents/MacOS/Synth"
            self.assertEqual(binary.read_bytes(), b"unsigned")
            self.assertEqual(binary.stat().st_mode & 0o777, 0o555)

    def test_rehearsal_never_submits(self):
        release.package(self.bundles, self.output, "-", None)
        self.assertTrue(self.output.exists())
        self.assertTrue(all(c[0] in ("codesign", "hdiutil") for c in self.commands))
        for cmd in self.commands:
            if "--sign" in cmd:
                self.assertIn("--timestamp=none", cmd)
                self.assertNotIn("--entitlements", cmd)

    def test_rejection_stops_before_stapling_and_cleans_up(self):
        self.status = "Invalid"
        with self.assertRaisesRegex(ValueError, "did not accept"):
            release.package(self.bundles, self.output, self.identity, "profile")
        self.assertEqual(self.commands[-1][1], "notarytool")
        self.assertEqual(set(self.root.iterdir()), set(self.bundles))

    def test_tool_failures_leave_no_release(self):
        for failure in ("--sign", "--verify", "create", "submit", "staple", "validate", "spctl"):
            with self.subTest(failure=failure):
                self.fail = failure
                with self.assertRaises(subprocess.CalledProcessError):
                    release.package(self.bundles, self.output, self.identity, "profile")
                self.assertEqual(set(self.root.iterdir()), set(self.bundles))

    def test_no_silent_fallback_or_overwrite(self):
        for identity, profile in [(self.identity, None), ("-", "profile"), ("Apple Development", "profile")]:
            with self.assertRaises(ValueError):
                release.package(self.bundles, self.output, identity, profile)
        with self.assertRaisesRegex(ValueError, "outside the input"):
            release.package(self.bundles, self.bundles[0] / "bad.dmg", "-", None)
        self.output.write_bytes(b"existing")
        with self.assertRaises(FileExistsError):
            release.package(self.bundles, self.output, "-", None)
        self.assertEqual(self.output.read_bytes(), b"existing")
        self.assertFalse(self.commands)

    def test_unexpected_nested_code_or_symlink_prevents_signing(self):
        contents = self.bundles[-1] / "Contents"
        (contents / "Frameworks").mkdir()
        with self.assertRaisesRegex(ValueError, "layout"):
            release.package(self.bundles, self.output, "-", None)
        (contents / "Frameworks").rmdir()
        binary = contents / "MacOS/Synth"
        binary.unlink()
        binary.symlink_to(self.bundles[0] / "Contents/MacOS/Synth")
        with self.assertRaisesRegex(ValueError, "layout"):
            release.package(self.bundles, self.output, "-", None)
        self.assertFalse(self.commands)
