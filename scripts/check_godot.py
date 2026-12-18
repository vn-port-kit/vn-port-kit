"""Reject engine errors and premature exits even if Godot returns status zero."""

import re
import subprocess
import sys

MARKERS = {
    "import": None,
    "suite": r"^[1-9]\d* tests, [1-9]\d* passed, 0 failed ",
    "smoke": r"^VNKit smoke test: OK \(",
    "export": None,
}


def check(stage, command):
    try:
        run = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                             timeout=1200 if stage in ("import", "export") else 240)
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
    sys.exit(check(sys.argv[1], sys.argv[2:]))
