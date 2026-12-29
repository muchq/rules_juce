"""Prepare a source ZIP and a first BCR entry from the committed tree."""

import argparse
import base64
import hashlib
import io
import json
from pathlib import Path
import re
import subprocess
import tarfile
import zipfile


ROOT = Path(__file__).resolve().parents[1]
CONSUMER = "examples/consumer/MODULE.bazel"


def sources():
    raw = subprocess.check_output(["git", "archive", "--format=tar", "HEAD"], cwd=ROOT)
    with tarfile.open(fileobj=io.BytesIO(raw)) as tree:
        for item in tree:
            if item.isdir():
                continue
            if not item.isfile():
                raise ValueError(f"Unsupported release entry: {item.name}")
            yield item.name, tree.extractfile(item).read()


def prepare(files, output):
    if not files.get("LICENSE", b"").strip():
        raise ValueError("Missing or empty project LICENSE")
    module = files["MODULE.bazel"]
    match = re.search(rb'module\(\s*name = "rules_juce",\s*version = "(\d+\.\d+\.\d+)",', module)
    if not match:
        raise ValueError("Expected a rules_juce module with a numeric release version")
    version = match[1].decode()
    if version == "0.0.0":
        raise ValueError("Set a release version in MODULE.bazel")
    prefix = "rules_juce-" + version
    consumer, count = re.subn(
        rb"(?ms)^# BEGIN development pin$.*?^# END development pin$",
        f'bazel_dep(name = "rules_juce", version = "{version}")'.encode(),
        files[CONSUMER],
    )
    if count != 1 or b"_override(" in consumer:
        raise ValueError("Expected one development pin and no other overrides")

    output.mkdir(parents=True, exist_ok=False)
    archive = output / (prefix + ".zip")
    # Stored ZIP entries have fixed timestamps and no dependency on a compression library.
    with zipfile.ZipFile(archive, "x") as z:
        for name in sorted(files):
            entry = zipfile.ZipInfo(f"{prefix}/{name}")
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            z.writestr(entry, consumer if name == CONSUMER else files[name])

    digest = hashlib.sha256(archive.read_bytes()).digest()
    integrity = "sha256-" + base64.b64encode(digest).decode()
    (output / "SHA256SUMS").write_text(f"{digest.hex()}  {archive.name}\n")

    registry = output / "registry"
    base = registry / "modules" / "rules_juce"
    entry = base / version
    entry.mkdir(parents=True)
    (registry / "bazel_registry.json").write_text("{}\n")
    metadata = json.loads(files[".bcr/metadata.template.json"])
    metadata["versions"].append(version)
    (base / "metadata.json").write_text(json.dumps(metadata, indent=4) + "\n")
    source = files[".bcr/source.template.json"].decode().replace("{VERSION}", version)
    (entry / "source.json").write_text(source.replace("{INTEGRITY}", integrity))
    (entry / "MODULE.bazel").write_bytes(module)
    (entry / "presubmit.yml").write_bytes(files[".bcr/presubmit.yml"])
    return archive


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New output directory")
    print(prepare(dict(sources()), parser.parse_args().output))
