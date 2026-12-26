"""Catch loader failures and early crashes without requiring an audio device."""

import subprocess
import sys

with subprocess.Popen([sys.argv[1]]) as app:
    try:
        status = app.wait(timeout=5)
    except subprocess.TimeoutExpired:
        app.terminate()
        try:
            app.wait(timeout=5)
        except subprocess.TimeoutExpired:
            app.kill()
            raise
    else:
        sys.exit(f"Standalone exited during startup with status {status}")
print("Standalone stayed running for five seconds")
