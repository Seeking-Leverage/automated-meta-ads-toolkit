#!/usr/bin/env bash
# Spend-cap, client-name, and 1Password checks for bin/meta.
# A fake uv is placed first on PATH, so nothing reaches Meta.
#
# meta-ads 1.3.1 uses Click. Click rejects --daily-bud before any API call.
# When ~/meta-ads-cli is installed, this script checks that. The wrapper still
# forwards an abbreviated flag; the CLI is what stops it.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
META="$REPO/bin/meta"
TEST="$REPO/clients/captest"
REAL_UV="$(command -v uv || true)"
FAKE="$(mktemp -d)"
fail=0

cleanup() {
  rm -rf "$TEST" "$FAKE"
}
trap cleanup EXIT

mkdir -p "$FAKE"
cat > "$FAKE/uv" << 'EOF'
#!/bin/bash
echo "UV_CALLED: $*"
exit 0
EOF
chmod +x "$FAKE/uv"
export PATH="$FAKE:$PATH"

check() {
  local name="$1" expect="$2"
  shift 2
  set +e
  out="$("$@" 2>&1)"
  code=$?
  set -e
  local uv_note=" [uv not called]"
  if grep -q UV_CALLED <<< "$out"; then
    uv_note=" [uv called]"
  fi
  if [[ "$code" -eq "$expect" ]]; then
    echo "PASS $name (exit $code)$uv_note"
  else
    echo "FAIL $name (expected $expect, got $code)$uv_note"
    echo "$out" | sed 's/^/    /'
    fail=1
  fi
}

check "reject traversal" 2 "$META" "../../etc" auth status
check "reject slash" 2 "$META" "foo/bar" auth status
check "reject leading hyphen" 2 "$META" "-bad" auth status
check "missing client" 2 "$META" "no-such-client" auth status

mkdir -p "$TEST"
cp "$REPO/clients/example-client/.env.example" "$TEST/.env"
check "example comments do not require op" 2 "$META" captest auth status

if grep -E '^META_MAX_(DAILY|LIFETIME)_BUDGET_CENTS=.*#' "$REPO/clients/example-client/.env.example"; then
  echo "FAIL example budget lines still have inline comments"
  fail=1
else
  echo "PASS example budget comments are on their own lines"
fi

cat > "$TEST/.env" << 'EOF'
# META_ADS_ACCESS_TOKEN=op://Agency/acme-co-meta/token
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_MAX_DAILY_BUDGET_CENTS=10000
META_MAX_LIFETIME_BUDGET_CENTS=300000
EOF
mkdir -p /tmp

check "daily at cap" 0 "$META" captest ads campaign create --status PAUSED --daily-budget 10000
check "daily over cap" 3 "$META" captest ads campaign create --status PAUSED --daily-budget 10001
check "daily equals-form over cap" 3 "$META" captest ads campaign create --status PAUSED --daily-budget=10001
check "daily equals-form at cap" 0 "$META" captest ads campaign create --status PAUSED --daily-budget=10000
check "lifetime at cap" 0 "$META" captest ads campaign create --status PAUSED --lifetime-budget 300000
check "lifetime over cap" 3 "$META" captest ads campaign create --status PAUSED --lifetime-budget 300001
check "spend cap at ceiling" 0 "$META" captest ads campaign create --status PAUSED --spend-cap 300000
check "spend cap over ceiling" 3 "$META" captest ads campaign create --status PAUSED --spend-cap 300001
check "bid amount at ceiling" 0 "$META" captest ads adset update 123 --bid-amount 10000
check "bid amount over ceiling" 3 "$META" captest ads adset update 123 --bid-amount 10001
check "bid amount equals-form over ceiling" 3 "$META" captest ads adset update 123 --bid-amount=10001
check "adset update over cap" 3 "$META" captest ads adset update 123 --daily-budget 10001
check "adset update at cap" 0 "$META" captest ads adset update 123 --daily-budget 10000
check "campaign update over lifetime" 3 "$META" captest ads campaign update 123 --lifetime-budget 300001
check "non-numeric blocked" 3 "$META" captest ads campaign create --status PAUSED --daily-budget 50.00
check "list without budget" 0 "$META" captest -o json --no-input ads campaign list
check "abbreviated flag is forwarded" 0 "$META" captest ads campaign create --status PAUSED --daily-bud 999999
check "create without paused refused" 3 "$META" captest ads campaign create --daily-budget 5000
check "status active refused" 3 "$META" captest ads campaign update 123 --status ACTIVE
check "status active lowercase refused" 3 "$META" captest ads campaign update 123 --status active
check "status equals-form active refused" 3 "$META" captest ads ad update 123 --status=ACTIVE
check "update paused allowed" 0 "$META" captest ads campaign update 123 --status PAUSED

set +e
out="$("$META" captest ads campaign create --status PAUSED --daily-budget 999999 2>&1)"
code=$?
set -e
if [[ "$code" -eq 3 ]] && ! grep -q UV_CALLED <<< "$out"; then
  echo "PASS over-cap does not invoke uv"
else
  echo "FAIL over-cap invoked uv or wrong exit ($code)"
  echo "$out"
  fail=1
fi

set +e
out="$("$META" captest ads campaign update 123 --status ACTIVE 2>&1)"
code=$?
set -e
if [[ "$code" -eq 3 ]] && ! grep -q UV_CALLED <<< "$out" && grep -q "Ads Manager" <<< "$out"; then
  echo "PASS active status does not invoke uv"
else
  echo "FAIL active status invoked uv or wrong message ($code)"
  echo "$out"
  fail=1
fi

set +e
out="$("$META" captest ads adset update 123 --bid-amount 10001 2>&1)"
code=$?
set -e
if [[ "$code" -eq 3 ]] && ! grep -q UV_CALLED <<< "$out" && grep -q "/day ceiling" <<< "$out"; then
  echo "PASS bid amount names the ceiling"
else
  echo "FAIL bid amount message ($code)"
  echo "$out"
  fail=1
fi

set +e
out="$("$META" captest ads campaign create --status PAUSED --daily-budget 5000 2>&1)"
set -e
if grep -q "UV_CALLED: run meta ads campaign create --status PAUSED --daily-budget 5000" <<< "$out"; then
  echo "PASS forwards args without client name"
else
  echo "FAIL unexpected forward: $out"
  fail=1
fi

# The parser strips an inline comment, so the cap still applies. op run may not.
cat > "$TEST/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_MAX_DAILY_BUDGET_CENTS=10000 # $100/day
META_MAX_LIFETIME_BUDGET_CENTS=300000
EOF
check "parsed inline comment still caps" 3 "$META" captest ads campaign create --status PAUSED --daily-budget 10001

cat > "$TEST/.env" << EOF
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_MAX_DAILY_BUDGET_CENTS=\$(touch "$FAKE/pwned")
META_MAX_LIFETIME_BUDGET_CENTS=300000
EOF
rm -f "$FAKE/pwned"
check "command substitution in a ceiling is refused" 2 "$META" captest ads campaign create --status PAUSED --daily-budget 100
if [[ -e "$FAKE/pwned" ]]; then
  echo "FAIL .env command substitution ran"
  fail=1
else
  echo "PASS .env command substitution did not run"
fi

cat > "$TEST/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_MAX_DAILY_BUDGET_CENTS=10000
PATH=/tmp/evil
EOF
check "non META key is refused" 2 "$META" captest ads campaign list

cat > "$TEST/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_MAX_DAILY_BUDGET_CENTS=10k
EOF
check "non-digit ceiling is refused" 2 "$META" captest ads campaign create --status PAUSED --daily-budget 100

cat > "$TEST/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=file-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
EOF
export META_ADS_ACCESS_TOKEN=parent-token
export META_MAX_DAILY_BUDGET_CENTS=999999
check "inherited parent ceiling does not apply" 3 "$META" captest ads adset create --status PAUSED --campaign-id 1 --daily-budget 100
unset META_ADS_ACCESS_TOKEN META_MAX_DAILY_BUDGET_CENTS

cat > "$TEST/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
EOF
check "unset cap blocks budget write" 3 "$META" captest ads adset create --status PAUSED --campaign-id 1 --daily-budget 100
check "unset cap blocks spend cap" 3 "$META" captest ads campaign update 123 --spend-cap 100
check "unset cap blocks bid amount" 3 "$META" captest ads adset update 123 --bid-amount 100
check "unset cap allows read" 0 "$META" captest ads campaign list

cat > "$TEST/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=op://Agency/acme-co-meta/token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
EOF
if ! command -v op >/dev/null 2>&1; then
  check "op reference without op cli" 127 "$META" captest auth status
fi

# Inspect the environment before simulating 1Password's injection and re-exec.
cat > "$FAKE/op" << 'EOF'
#!/bin/bash
set -eu
[[ "$1" == run && "$2" == --env-file=* && "$3" == -- ]] || exit 10
[[ -z "${META_ADS_ACCESS_TOKEN+x}" && -z "${META_MAX_DAILY_BUDGET_CENTS+x}" \
   && -z "${META_MAX_LIFETIME_BUDGET_CENTS+x}" ]] || exit 11
shift 3
export META_ADS_ACCESS_TOKEN=resolved-token META_ADS_ACCOUNT_ID=act_123 META_ADS_CLI_PROJECT=/tmp
exec "$@"
EOF
chmod +x "$FAKE/op"
export META_ADS_ACCESS_TOKEN=parent-token META_MAX_DAILY_BUDGET_CENTS=999999 META_MAX_LIFETIME_BUDGET_CENTS=999999
check "op starts without parent token or caps and resolves client credentials" 0 "$META" captest ads campaign list
check "op client without a cap cannot inherit the parent ceiling" 3 "$META" captest ads campaign update 123 --daily-budget 100
check "inherited op marker cannot skip client resolution" 3 env META_OP_RESOLVED=1 META_ADS_ACCOUNT_ID=act_999 \
  "$META" captest ads campaign update 123 --lifetime-budget 100
unset META_ADS_ACCESS_TOKEN META_MAX_DAILY_BUDGET_CENTS META_MAX_LIFETIME_BUDGET_CENTS

if [[ -n "$REAL_UV" && -d "${HOME}/meta-ads-cli" ]]; then
  set +e
  out="$(cd "${HOME}/meta-ads-cli" && "$REAL_UV" run meta ads campaign create --name T --objective OUTCOME_TRAFFIC --daily-bud 999999 2>&1)"
  code=$?
  set -e
  if [[ "$code" -eq 2 ]] && grep -q "No such option '--daily-bud'" <<< "$out"; then
    echo "PASS real cli rejects --daily-bud"
  else
    echo "FAIL real cli did not reject --daily-bud (exit $code)"
    echo "$out" | sed 's/^/    /'
    fail=1
  fi
else
  echo "SKIP real cli abbreviation check (no ~/meta-ads-cli)"
fi

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL TESTS PASSED"
else
  echo "SOME TESTS FAILED"
  exit 1
fi
