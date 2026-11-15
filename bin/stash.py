#!/usr/bin/env python3
"""Safe argv adapter for Ryoku's existing shared window stash command."""
import json
import subprocess
import sys
from pathlib import Path

COMMAND = Path.home() / "user_scripts/hypr/window_stash.py"

def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "list":
        result = subprocess.run([sys.executable, str(COMMAND), "summary-json"], capture_output=True, text=True)
        if result.returncode:
            print(result.stderr, file=sys.stderr); return result.returncode
        try:
            payload = json.loads(result.stdout)
            print(json.dumps(payload, ensure_ascii=False))
        except json.JSONDecodeError:
            print(result.stdout, end="")
        return 0
    action = args[0]
    if action == "restore-latest":
        forwarded = ["pop"]
    elif action == "restore" and len(args) == 2:
        forwarded = ["pop-address", args[1]]
    elif action == "close" and len(args) == 2:
        forwarded = ["close-address", args[1]]
    else:
        print("usage: stash.py [list|restore ADDRESS|restore-latest|close ADDRESS]", file=sys.stderr)
        return 2
    return subprocess.run([sys.executable, str(COMMAND), *forwarded]).returncode

if __name__ == "__main__":
    raise SystemExit(main())
