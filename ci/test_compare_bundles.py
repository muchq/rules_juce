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
