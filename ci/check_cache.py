"""Verify Bazel's per-action results for the example plug-ins."""

import json
from pathlib import Path
import sys


def spawns(path):
    # Bazel writes a sequence of JSON objects, without an enclosing array.
    decoder = json.JSONDecoder()
    data = Path(path).read_text()
    pos = 0
    while pos < len(data):
        if data[pos].isspace():
            pos += 1
            continue
        spawn, pos = decoder.raw_decode(data, pos)
        yield spawn


def expected(mode, mac):
    for name in ("Gain", "Delay", "Synth") if mode == "reuse" else ("Gain",):
        label = f"//examples/{name.lower()}:{name}"
        yield label + "_processor", "CppCompile"
        yield label + "_vst3.so", "CppLink"
        if mode == "reuse":
            yield label + "_vst3", "JuceBundle"
            if mac:
                yield label + "_au.so", "CppLink"
                yield label + "_au", "JuceBundle"
    if mode == "reuse":
        yield "//examples/synth:Synth", "CppLink"
        yield "//tests/host:app", "CppLink"
        if mac:
            yield "//examples/synth:Synth_standalone_app", "JuceBundle"
            yield "//tests/host:app_app", "JuceBundle"


def verify(records, mode, mac):
    required = set(expected(mode, mac))
    seen = set()
    failures = []
    for spawn in records:
        key = (spawn.get("targetLabel", ""), spawn.get("mnemonic", ""))
        if key not in required:
            continue
        seen.add(key)
        runner = spawn.get("runner", "")
        hit = spawn.get("cacheHit", False)
        if mode == "reuse":
            ok = hit and runner == "remote cache hit"
        else:
            ok = not hit and runner and "cache" not in runner
        if not ok or spawn.get("exitCode", 0) or spawn.get("status"):
            failures.append(f"{key}: unexpected {runner!r}, cacheHit={hit}")
    for key in sorted(required - seen):
        failures.append(f"{key}: missing from execution log")
    if failures:
        raise ValueError("\n".join(failures))
    return len(seen)


if __name__ == "__main__":
    mode, path = sys.argv[1:]
    if mode not in ("reuse", "change"):
        sys.exit("Expected reuse or change")
    count = verify(spawns(path), mode, sys.platform == "darwin")
    print(f"Verified {mode} for {count} target/action pairs")
