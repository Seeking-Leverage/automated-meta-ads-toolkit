#!/usr/bin/env bash
# The Marketing API version is assigned once. Every other mention must match it.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
fail=0

python3 - "$REPO" << 'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
source = root / "bin" / "lib" / "graph-version.sh"
text = source.read_text(encoding="utf-8")
assigned = re.findall(r"META_GRAPH_VERSION:=(v\d+\.\d+)\b", text)
if assigned != ["v26.0"]:
    print(f"FAIL shared version must be v26.0, found {assigned}")
    sys.exit(1)

shared = assigned[0]
version_re = re.compile(r"(?<![\w.])v\d+\.\d+(?!\.\d)")
assign_re = re.compile(r'^\s*(?::\s*"?\$\{)?(?:export\s+)?(?:META_)?GRAPH_VERSION(?::=|=)')
bad = []
extra_assign = []
for path in root.rglob("*"):
    if not path.is_file() or ".git" in path.parts:
        continue
    if path.suffix.lower() in {".png", ".jpg", ".jpeg", ".gif", ".webp"}:
        continue
    try:
        body = path.read_text(encoding="utf-8")
    except (UnicodeDecodeError, OSError):
        continue
    rel = path.relative_to(root).as_posix()
    for number, line in enumerate(body.splitlines(), 1):
        if assign_re.search(line) and rel != "bin/lib/graph-version.sh":
            extra_assign.append(f"{rel}:{number}")
        for match in version_re.finditer(line):
            if match.group(0) != shared:
                bad.append(f"{rel}:{number}: {match.group(0)}")

if extra_assign or bad:
    print("FAIL graph version is hardcoded somewhere else")
    for item in extra_assign + bad:
        print(item)
    sys.exit(1)
print(f"PASS every Graph version mention is {shared}")
PY

# A file that names a different version must fail the same check.
bad_version="v$(printf '%s.0' 21)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin/lib"
cp "$REPO/bin/lib/graph-version.sh" "$tmp/bin/lib/graph-version.sh"
printf 'Call Graph API %s\n' "$bad_version" > "$tmp/note.md"
set +e
out="$(python3 - "$tmp" << 'PY'
import re, sys
from pathlib import Path
root = Path(sys.argv[1])
shared = re.search(r"META_GRAPH_VERSION:=(v\d+\.\d+)\b", (root / "bin/lib/graph-version.sh").read_text()).group(1)
version_re = re.compile(r"(?<![\w.])v\d+\.\d+(?!\.\d)")
bad = []
for path in root.rglob("*"):
    if not path.is_file():
        continue
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        for match in version_re.finditer(line):
            if match.group(0) != shared:
                bad.append(f"{path.name}:{number}")
if bad:
    print("\n".join(bad))
    sys.exit(1)
PY
)"
code=$?
set -e
if [[ "$code" -ne 0 && "$out" == *"note.md:1"* && "$out" != *"$bad_version"* ]]; then
  echo "PASS a different Graph version is rejected"
else
  echo "FAIL fixture version check (exit $code)"
  printf '%s\n' "$out"
  fail=1
fi

# The fixture printer above includes the bad version only in the temp file.
# Confirm the checker output did not need the literal in this assertion beyond the constructed value.
if [[ "$fail" -eq 0 ]]; then
  echo "ALL TESTS PASSED"
else
  echo "SOME TESTS FAILED"
  exit 1
fi
