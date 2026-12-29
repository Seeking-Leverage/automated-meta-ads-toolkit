#!/usr/bin/env bash
# Client doctor: local ceilings and version, then live reads through a fake CLI.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
CLIENT="doctortest"
BASE="$REPO/clients/$CLIENT"
FAKE="$(mktemp -d)"
CLI="$FAKE/cli"
fail=0

cleanup() { rm -rf "$BASE" "$FAKE"; }
trap cleanup EXIT

mkdir -p "$FAKE" "$BASE" "$CLI/.venv/lib/python3.12/site-packages/meta_ads-1.3.1.dist-info"
printf 'Name: meta-ads\nVersion: 1.3.1\n' > "$CLI/.venv/lib/python3.12/site-packages/meta_ads-1.3.1.dist-info/METADATA"
cat > "$FAKE/curl" << 'EOF'
#!/bin/bash
echo '{"data":[{"aggregation":"event","data":[{"value":"PageView","count":1}]}]}'
EOF
chmod +x "$FAKE/curl"

cat > "$FAKE/uv" << EOF
#!/bin/bash
printf '%s\n' "\$*" >> "$FAKE/calls.log"
if [[ "\$*" == *"auth status"* && -f "$FAKE/fail-auth" ]]; then
  echo "token expired" >&2
  exit 3
fi
if [[ "\$*" == *"auth status"* ]]; then
  echo "ok"
  exit 0
fi
if [[ "\$*" == *"adaccount list"* ]]; then
  echo '[{"id":"act_123","name":"Example"}]'
  exit 0
fi
if [[ "\$*" == *"page list"* ]]; then
  echo '[{"id":"123456789012345","name":"Page"}]'
  exit 0
fi
if [[ "\$*" == *"dataset get"* ]]; then
  echo '[{"id":"555"}]'
  exit 0
fi
echo '[]'
exit 0
EOF
chmod +x "$FAKE/uv"
export PATH="$FAKE:$PATH"

write_env() {
  cat > "$BASE/.env" << EOF
META_ADS_ACCESS_TOKEN=$1
META_ADS_ACCOUNT_ID=$2
META_ADS_CLI_PROJECT=$CLI
META_PAGE_ID=$3
META_PIXEL_ID=$4
META_MAX_DAILY_BUDGET_CENTS=$5
META_MAX_LIFETIME_BUDGET_CENTS=$6
EOF
}

expect() {
  local name="$1" want="$2"
  shift 2
  set +e
  local output
  output="$("$@" 2>&1)"
  local code=$?
  set -e
  if [[ "$code" -eq "$want" ]]; then
    echo "PASS $name"
  else
    echo "FAIL $name (exit $code, wanted $want)"
    printf '%s\n' "$output"
    fail=1
  fi
  printf '%s\n' "$output" > "$FAKE/last.out"
}

write_env "" act_123 "" "" 10000 300000
expect "missing token" 1 "$REPO/scripts/doctor.sh" "$CLIENT" --offline
grep -q 'META_ADS_ACCESS_TOKEN is empty' "$FAKE/last.out" || { echo "FAIL missing token text"; fail=1; }

write_env test-token act_123 "" "" 10000 300000
expect "good offline client" 0 "$REPO/scripts/doctor.sh" "$CLIENT" --offline
if grep -q 'meta-ads 1.3.1 is installed' "$FAKE/last.out" \
  && grep -q 'Doctor passed' "$FAKE/last.out" \
  && grep -q 'Live checks skipped' "$FAKE/last.out" \
  && grep -q 'META_PAGE_ID is empty' "$FAKE/last.out"; then
  echo "PASS offline readout"
else
  echo "FAIL offline readout"
  cat "$FAKE/last.out"
  fail=1
fi

printf 'Name: meta-ads\nVersion: 1.1.0\n' > "$CLI/.venv/lib/python3.12/site-packages/meta_ads-1.3.1.dist-info/METADATA"
expect "wrong CLI version" 1 "$REPO/scripts/doctor.sh" "$CLIENT" --offline
grep -q 'written for 1.3.1' "$FAKE/last.out" || { echo "FAIL version text"; fail=1; }
printf 'Name: meta-ads\nVersion: 1.3.1\n' > "$CLI/.venv/lib/python3.12/site-packages/meta_ads-1.3.1.dist-info/METADATA"

write_env test-token act_123 123456789012345 555 10000 300000
expect "live checks" 0 "$REPO/scripts/doctor.sh" "$CLIENT"
if grep -q 'Token works' "$FAKE/last.out" \
  && grep -q 'Ad account act_123 is visible' "$FAKE/last.out" \
  && grep -q 'Page 123456789012345 is visible' "$FAKE/last.out" \
  && grep -q 'Pixel 555 is readable' "$FAKE/last.out" \
  && grep -q 'META_INSTAGRAM_USER_ID is empty' "$FAKE/last.out" \
  && grep -q 'have not shown Purchase' "$FAKE/last.out"; then
  echo "PASS live readout"
else
  echo "FAIL live readout"
  cat "$FAKE/last.out"
  fail=1
fi

touch "$FAKE/fail-auth"
expect "expired token" 1 "$REPO/scripts/doctor.sh" "$CLIENT"
grep -q 'exited 3' "$FAKE/last.out" || { echo "FAIL auth failure text"; fail=1; }

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL DOCTOR TESTS PASSED"
else
  echo "SOME DOCTOR TESTS FAILED"
  exit 1
fi
