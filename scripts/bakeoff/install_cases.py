#!/usr/bin/env python3
"""Put the on-device AI test cases into the app, on THIS computer only.

    python3 scripts/bakeoff/install_cases.py path/to/cases.json

Writes the cases into lib/backend/ondevice_ai/bakeoff_cases.dart and tells git
to ignore that local change, because this repository is public and the cases
come from (anonymized) live games. Run with --remove to put the empty file back.
"""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TARGET = ROOT / "lib/backend/ondevice_ai/bakeoff_cases.dart"


def git(*args):
    subprocess.run(["git", "-C", str(ROOT), *args], check=True)


if "--remove" in sys.argv:
    git("update-index", "--no-skip-worktree", str(TARGET))
    git("checkout", "--", str(TARGET))
    print("Removed the cases; the file is back to its empty committed version.")
    sys.exit(0)

if len(sys.argv) < 2:
    sys.exit(__doc__)
cases = json.loads(Path(sys.argv[1]).read_text())
assert cases.get("games") and cases.get("players"), "not a cases file"
payload = json.dumps(cases, ensure_ascii=False, separators=(",", ":"))
if "'''" in payload:
    sys.exit("cases contain ''' which cannot go in a Dart raw string")
TARGET.write_text(
    "// LOCAL ONLY, never commit (see install_cases.py).\n"
    f"const String kBakeoffCasesJson = r'''{payload}''';\n"
)
git("update-index", "--skip-worktree", str(TARGET))
print(f"Installed {len(cases['games'])} game and {len(cases['players'])} player cases.")
print("git will ignore this local change. Undo later with --remove.")
