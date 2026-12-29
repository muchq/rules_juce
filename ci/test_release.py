import base64
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
import zipfile

from release import CONSUMER, ROOT, prepare


class ReleaseTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = Path(tmp.name) / "candidate"
        self.files = {path: (ROOT / path).read_bytes() for path in (
            "LICENSE", "MODULE.bazel", CONSUMER, ".bcr/presubmit.yml", ".bcr/metadata.template.json",
            ".bcr/source.template.json", "juce/defs.bzl",
        )}

    def test_reproducible_archive_and_matching_registry(self):
        archive = prepare(self.files, self.out)
        other = prepare(dict(reversed(self.files.items())), self.out.parent / "other")
        self.assertEqual(archive.read_bytes(), other.read_bytes())
        digest = hashlib.sha256(archive.read_bytes()).digest()
        self.assertEqual((self.out / "SHA256SUMS").read_text(), f"{digest.hex()}  {archive.name}\n")
        module = self.out / "registry/modules/rules_juce"
        metadata = json.loads((module / "metadata.json").read_text())
        version = metadata["versions"][-1]
        entry = module / version
        source = json.loads((entry / "source.json").read_text())
        self.assertEqual(source["integrity"], "sha256-" + base64.b64encode(digest).decode())
        self.assertEqual(source["url"], f"https://github.com/muchq/rules_juce/releases/download/v{version}/{archive.name}")
        registry_module = (entry / "MODULE.bazel").read_bytes()
        self.assertIn(b'bazel_compatibility = [">=9.0.0"]', registry_module)
        self.assertEqual(registry_module, self.files["MODULE.bazel"])
        self.assertEqual((entry / "presubmit.yml").read_bytes(), self.files[".bcr/presubmit.yml"])
        with zipfile.ZipFile(archive) as z:
            prefix = source["strip_prefix"] + "/"
            self.assertEqual(z.namelist(), [prefix + name for name in sorted(self.files)])
            self.assertEqual(z.read(prefix + "MODULE.bazel"), registry_module)
            self.assertEqual(z.read(prefix + "LICENSE"), self.files["LICENSE"])
            consumer = z.read(prefix + CONSUMER).decode()
            self.assertIn(f'bazel_dep(name = "rules_juce", version = "{version}")', consumer)
            self.assertNotIn("_override(", consumer)
            self.assertIn("register_toolchains(", consumer)

    def test_project_license_required(self):
        del self.files["LICENSE"]
        with self.assertRaisesRegex(ValueError, "LICENSE"):
            prepare(self.files, self.out)
        self.assertFalse(self.out.exists())

    def test_missing_pin_or_extra_override_fails(self):
        original = self.files[CONSUMER]
        for bad in (b"", original + b"\nlocal_path_override(\n"):
            self.files[CONSUMER] = bad
            with self.assertRaisesRegex(ValueError, "development pin"):
                prepare(self.files, self.out)

    def test_never_replace_an_existing_candidate(self):
        self.out.mkdir()
        with self.assertRaises(FileExistsError):
            prepare(self.files, self.out)
