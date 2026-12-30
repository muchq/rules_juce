import os
from pathlib import Path
import tempfile
import unittest

from compare_bundles import manifest


class ManifestTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.bundle = self.root / "Test.vst3"
        self.bundle.mkdir()
        self.binary = self.bundle / "Test"
        self.binary.write_bytes(b"audio")
        self.binary.chmod(0o755)
        self.link = self.bundle / "link"
        self.link.symlink_to("Test")
        self.original = manifest(self.root)

    def test_ignores_mtimes_and_unbundled_files(self):
        os.utime(self.binary, (1, 1))
        (self.root / "other").touch()
        self.assertEqual(self.original, manifest(self.root))

    def test_rejects_embedded_path_even_when_both_builds_match(self):
        self.binary.write_bytes(b"\x00\xff/build/source/file.cpp\x00")
        with self.assertRaisesRegex(ValueError, "contains build path"):
            manifest(self.root, ["/other", "/build/source"])

    def test_rejects_link_back_to_output_base(self):
        self.link.unlink()
        self.link.symlink_to("/build/out/file")
        with self.assertRaisesRegex(ValueError, "contains build path"):
            manifest(self.root, ["/build/out"])

    def test_standalone_is_checked_only_when_requested(self):
        app = self.root / "Synth"
        app.touch()
        before = manifest(self.root, standalone="Synth")
        app.write_bytes(b"/tmp/rebuild")
        self.assertNotEqual(before, manifest(self.root, standalone="Synth"))
        self.assertEqual(self.original, manifest(self.root, ["/tmp/rebuild"]))
        with self.assertRaisesRegex(ValueError, "contains build path"):
            manifest(self.root, ["/tmp/rebuild"], "Synth")

    def test_an_executable_needs_no_bundle_beside_it(self):
        self.bundle.rename(self.root / "other")
        (self.root / "app").write_bytes(b"app")
        self.assertEqual(len(manifest(self.root, standalone="app")), 1)

    def test_detects_changed_bytes(self):
        self.binary.write_bytes(b"Audio")
        self.assertNotEqual(self.original, manifest(self.root))

    def test_detects_lost_execute_bit(self):
        self.binary.chmod(0o644)
        self.assertNotEqual(self.original, manifest(self.root))

    def test_compares_link_targets_without_following_them(self):
        self.link.unlink()
        self.link.symlink_to("./Test")
        self.assertNotEqual(self.original, manifest(self.root))

    def test_detects_extra_empty_directory(self):
        (self.bundle / "Resources").mkdir()
        self.assertNotEqual(self.original, manifest(self.root))

    def test_rejects_missing_bundles(self):
        self.bundle.rename(self.root / "other")
        with self.assertRaises(ValueError):
            manifest(self.root)


if __name__ == "__main__":
    unittest.main()
