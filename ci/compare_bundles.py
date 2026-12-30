"""Compare unsigned bundle trees without following symlinks or comparing mtimes."""

import argparse
import difflib
import hashlib
import mmap
import os
from pathlib import Path
import stat
import sys


def check_paths(path, data, forbidden):
    for prefix in forbidden:
        if data.find(os.fsencode(prefix)) >= 0:
            raise ValueError(f"{path} contains build path {prefix}")


def file_digest(path, forbidden):
    with path.open("rb") as stream:
        if not os.fstat(stream.fileno()).st_size:
            return hashlib.sha256(b"").hexdigest()
        with mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as data:
            check_paths(path, data, forbidden)
            return hashlib.sha256(data).hexdigest()


def manifest(root, forbidden=(), standalone=None):
    entries = []

    def visit(path):
        mode = path.lstat().st_mode
        if stat.S_ISLNK(mode):
            content = os.readlink(path)
            check_paths(path, os.fsencode(content), forbidden)
        elif stat.S_ISREG(mode):
            content = file_digest(path, forbidden)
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
    if standalone:
        visit(root / standalone)
    if not entries:
        raise ValueError(f"No bundles found in {root}")
    return sorted(entries)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path)
    parser.add_argument("rebuilt", type=Path)
    parser.add_argument("--reject-path", action="append", default=[])
    parser.add_argument("--standalone")
    args = parser.parse_args()
    original, rebuilt = args.original, args.rebuilt
    before = manifest(original, args.reject_path, args.standalone)
    after = manifest(rebuilt, args.reject_path, args.standalone)
    if before != after:
        sys.stderr.writelines(difflib.unified_diff(before, after, str(original), str(rebuilt)))
        sys.exit(1)
    print(f"Reproduced all {len(before)} output entries")
    sys.stdout.writelines(before)
