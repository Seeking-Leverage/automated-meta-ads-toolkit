#!/usr/bin/env bash
# Pause is refused without a terminal. With a terminal, it pauses only
# after the typed campaign name matches.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
PAUSE="$REPO/scripts/pause-campaign.sh"
CLIENT="pausetest"
BASE="$REPO/clients/$CLIENT"
FAKE="$(mktemp -d)"
LOG="$FAKE/uv.log"
fail=0

cleanup() { rm -rf "$BASE" "$FAKE"; }
trap cleanup EXIT

mkdir -p "$FAKE" "$BASE/campaigns/summer/images" /tmp
cat > "$FAKE/uv" << EOF
#!/bin/bash
echo "UV_CALLED: \$*" >> "$LOG"
exit 0
EOF
chmod +x "$FAKE/uv"
export PATH="$FAKE:$PATH"

cat > "$BASE/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_MAX_DAILY_BUDGET_CENTS=10000
META_MAX_LIFETIME_BUDGET_CENTS=300000
EOF

cat > "$BASE/campaigns/summer/state.json" << 'EOF'
{
  "ad_account_id": "act_123",
  "campaign": {"name": "Summer Sale", "id": "111"},
  "adset": {"name": "Broad", "id": "222"},
  "ads": [{"name": "Ad One", "id": "333"}]
}
EOF

set +e
out="$("$PAUSE" "$CLIENT" summer </dev/null 2>&1)"
code=$?
set -e
if [[ "$code" -eq 3 ]] && grep -q 'person' <<< "$out" && [[ ! -s "$LOG" ]]; then
  echo "PASS non-interactive pause is refused"
else
  echo "FAIL non-interactive pause (exit $code)"
  echo "$out"
  fail=1
fi

set +e
out="$("$PAUSE" --dry-run "$CLIENT" summer </dev/null 2>&1)"
code=$?
set -e
if [[ "$code" -eq 3 ]] && grep -q 'person' <<< "$out"; then
  echo "PASS non-interactive dry run is refused"
else
  echo "FAIL non-interactive dry run (exit $code)"
  echo "$out"
  fail=1
fi

set +e
python3 - "$PAUSE" "$CLIENT" "Wrong Name" >/dev/null << 'PY'
import os, select, sys
import pty

script, client, typed = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    os.execv(script, [script, client, "summer"])
buf = b""
while True:
    ready, _, _ = select.select([fd], [], [], 5)
    if not ready:
        break
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    buf += chunk
    if b"Type the campaign name" in buf:
        break
os.write(fd, typed.encode() + b"\n")
while True:
    ready, _, _ = select.select([fd], [], [], 5)
    if not ready:
        break
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    buf += chunk
_, status = os.waitpid(pid, 0)
code = os.waitstatus_to_exitcode(status)
sys.stdout.buffer.write(buf)
sys.exit(code)
PY
wrong_code=$?
set -e
if [[ "$wrong_code" -eq 3 ]] && [[ ! -s "$LOG" ]]; then
  echo "PASS wrong name pauses nothing"
else
  echo "FAIL wrong name (exit $wrong_code, log follows)"
  cat "$LOG" 2>/dev/null || true
  fail=1
fi

: > "$LOG"
set +e
out="$(python3 - "$PAUSE" "$CLIENT" "Summer Sale" << 'PY'
import os, select, sys
import pty

script, client, typed = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    os.execv(script, [script, client, "summer"])
buf = b""
while True:
    ready, _, _ = select.select([fd], [], [], 5)
    if not ready:
        break
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    buf += chunk
    if b"Type the campaign name" in buf:
        break
os.write(fd, typed.encode() + b"\n")
while True:
    ready, _, _ = select.select([fd], [], [], 5)
    if not ready:
        break
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    buf += chunk
_, status = os.waitpid(pid, 0)
code = os.waitstatus_to_exitcode(status)
sys.stdout.buffer.write(buf)
sys.exit(code)
PY
)"
ok_code=$?
set -e
if [[ "$ok_code" -eq 0 ]] && grep -q 'status PAUSED' "$LOG" && ! grep -q 'ACTIVE' "$LOG" && grep -c 'UV_CALLED' "$LOG" | grep -q '^3$'; then
  echo "PASS matching name pauses ad, ad set, and campaign"
else
  echo "FAIL matching name (exit $ok_code)"
  echo "$out"
  echo "--- log ---"
  cat "$LOG" 2>/dev/null || true
  fail=1
fi

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL TESTS PASSED"
else
  echo "SOME TESTS FAILED"
  exit 1
fi
