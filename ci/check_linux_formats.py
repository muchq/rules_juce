"""Check Linux wildcard results and the diagnostic for an explicit AU request."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile


def check(build):
    # Inspect this invocation's events, since bazel-bin can contain old outputs.
    with tempfile.TemporaryDirectory() as tmp:
        events = Path(tmp) / "events.json"
        subprocess.run(
            [*build, f"--build_event_json_file={events}", "//examples/gain:all"],
            check=True,
        )
        with events.open() as stream:
            results = {
                event["id"]["targetCompleted"]["label"]: event
                for event in map(json.loads, stream)
                if "targetCompleted" in event["id"]
            }

    if not results["//examples/gain:Gain_vst3"].get("completed", {}).get("success"):
        sys.exit("Linux wildcard build did not build Gain_vst3")
    au = "//examples/gain:Gain_au"
    for target in (au, au + ".so", au + "_apple", "//examples/gain:Gain_vst3_apple"):
        if results[target].get("aborted", {}).get("reason") != "SKIPPED":
            sys.exit(f"Linux wildcard build did not skip {target}")

    explicit = subprocess.run([*build, "--nobuild", au], capture_output=True, text=True)
    diagnostic = explicit.stdout + explicit.stderr
    if (explicit.returncode == 0 or f"{au} is incompatible" not in diagnostic or
            not any(f"platforms//os:{os}" in diagnostic for os in ("osx", "macos"))):
        sys.exit(f"Expected an explicit AU request to require macOS. Got:\n{diagnostic}")
    print("Linux built Gain VST3, skipped Apple targets and diagnosed the explicit AU request.")


if __name__ == "__main__":
    check(sys.argv[1:])
