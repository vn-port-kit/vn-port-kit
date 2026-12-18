"""Reject Godot engine/script errors and premature exits even if Godot returns status zero."""

import os
import re
import subprocess
import sys

MARKERS = {
    "import": None,
    "suite": r"^[1-9]\d* tests, [1-9]\d* passed, 0 failed ",
    "smoke": r"^PortKit smoke: OK \(",
    "export": None,
}


def check(stage, command):
    timeout = 1200 if stage in ("import", "export") else 240
    if stage == "smoke":
        raw_timeout = os.environ.get("PORT_SMOKE_TIMEOUT") or os.environ.get("VN_SMOKE_TIMEOUT") or "1200"
        timeout = int(raw_timeout)
        if timeout <= 0:
            raise ValueError("PORT_SMOKE_TIMEOUT must be positive")
    try:
        run = subprocess.run(
            command,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired as exc:
        print((exc.stdout or b"").decode("utf-8", "replace"))
        print(f"Godot {stage} timed out", file=sys.stderr)
        return 1
    output = run.stdout.decode("utf-8", "replace")
    print(output, end="")
    if run.returncode or re.search(r"(?:SCRIPT ERROR:|^ERROR:)", output, re.MULTILINE):
        return 1
    marker = MARKERS[stage]
    if marker and not re.search(marker, output, re.MULTILINE):
        print(f"Missing Godot {stage} success marker", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] not in MARKERS:
        print(f"usage: {sys.argv[0]} <{'|'.join(MARKERS)}> <command...>", file=sys.stderr)
        sys.exit(2)
    sys.exit(check(sys.argv[1], sys.argv[2:]))
