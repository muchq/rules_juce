"""Compare unsigned bundle trees without following symlinks or comparing mtimes."""

import difflib
import hashlib
import os
from pathlib import Path
import stat
import sys


def manifest(root):
    entries = []

    def visit(path):
        mode = path.lstat().st_mode
        if stat.S_ISLNK(mode):
            content = os.readlink(path)
        elif stat.S_ISREG(mode):
            content = hashlib.sha256(path.read_bytes()).hexdigest()
        elif stat.S_ISDIR(mode):
            content = ""
            for child in path.iterdir():
                visit(child)
        else:
            raise ValueError(f"Unsupported file type: {path}")
        entries.append(f"{path.relative_to(root)} {mode:06o} {content}\n")

    for bundle in root.iterdir():
        if bundle.suffix in {".vst3", ".component", ".app"}:
            visit(bundle)
    if not entries:
        raise ValueError(f"No bundles found in {root}")
    return sorted(entries)


if __name__ == "__main__":
    original, rebuilt = map(Path, sys.argv[1:])
    before, after = manifest(original), manifest(rebuilt)
    if before != after:
        sys.stderr.writelines(difflib.unified_diff(before, after, str(original), str(rebuilt)))
        sys.exit(1)
    print(f"Reproduced all {len(before)} bundle entries")
    sys.stdout.writelines(before)
