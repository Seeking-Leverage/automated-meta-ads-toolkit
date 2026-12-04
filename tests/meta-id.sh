#!/usr/bin/env bash
# bin/meta-id prints the new object id and fails when it is missing.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
TOOL="$REPO/bin/meta-id"
fail=0

check_ok() {
  local name="$1" expect="$2"
  shift 2
  set +e
  out="$("$@" 2>/dev/null)"
  code=$?
  set -e
  if [[ "$code" -eq 0 && "$out" == "$expect" ]]; then
    echo "PASS $name"
  else
    echo "FAIL $name (exit $code, output '$out', expected '$expect')"
    fail=1
  fi
}

check_missing() {
  local name="$1"
  shift
  set +e
  out="$("$@" 2>&1)"
  code=$?
  set -e
  if [[ "$code" -ne 0 ]] && grep -q 'No object id' <<< "$out"; then
    echo "PASS $name"
  else
    echo "FAIL $name (exit $code)"
    echo "$out"
    fail=1
  fi
}

check_ok "array with preamble" "120249" bash -c "printf '%s\n' 'Created campaign.' '[{\"id\":\"120249\",\"name\":\"Example\"}]' | '$TOOL'"
check_ok "object id" "99" bash -c "printf '%s\n' '{\"id\": \"99\"}' | '$TOOL'"
check_ok "first id in array" "7" bash -c "printf '%s\n' '[{\"id\":7}]' | '$TOOL'"
check_missing "missing id" bash -c "printf '%s\n' '[{\"name\":\"x\"}]' | '$TOOL'"
check_missing "no json" bash -c "printf '%s\n' 'something went wrong' | '$TOOL'"
check_missing "empty" bash -c "printf '' | '$TOOL'"

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL TESTS PASSED"
else
  echo "SOME TESTS FAILED"
  exit 1
fi
