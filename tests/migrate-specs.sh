#!/usr/bin/env bash
# The converter uppercases objective, cta, and custom_event_type.
# A second --write run reports no changes and leaves the file alone.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
TOOL="$REPO/bin/migrate-specs"
ROOT="$(mktemp -d)"
fail=0

cleanup() { rm -rf "$ROOT"; }
trap cleanup EXIT

SPEC="$ROOT/clients/acme-co/campaigns/summer-sale/campaign.yaml"
mkdir -p "$(dirname "$SPEC")"
cat > "$SPEC" << 'EOF'
ad_account_id: act_123

campaign:
  objective: outcome_traffic
  daily_budget_cents: 5000

adset:
  custom_event_type: purchase

creatives:
  - name: "Feed_V1"
    cta: learn_more
    # objective: outcome_sales stays a comment
EOF

# Already-valid file must be left alone.
KEEP="$ROOT/clients/acme-co/campaigns/other/campaign.yaml"
mkdir -p "$(dirname "$KEEP")"
printf '%s\n' 'campaign:' '  objective: OUTCOME_SALES' > "$KEEP"
keep_before="$(cat "$KEEP")"

dry="$("$TOOL" --root "$ROOT")"
if grep -q 'outcome_traffic' <<< "$dry" && grep -q 'OUTCOME_TRAFFIC' <<< "$dry" \
  && grep -q 'Dry run' <<< "$dry" && grep -q 'learn_more' <<< "$dry"; then
  echo "PASS dry run prints a diff"
else
  echo "FAIL dry run diff"
  echo "$dry"
  fail=1
fi

if grep -q 'objective: outcome_traffic' "$SPEC"; then
  echo "PASS dry run does not write"
else
  echo "FAIL dry run wrote the file"
  fail=1
fi

"$TOOL" --root "$ROOT" --write >/dev/null
if grep -q 'objective: OUTCOME_TRAFFIC' "$SPEC" \
  && grep -q 'custom_event_type: PURCHASE' "$SPEC" \
  && grep -q 'cta: LEARN_MORE' "$SPEC" \
  && grep -q 'objective: outcome_sales stays a comment' "$SPEC"; then
  echo "PASS write uppercases the three fields and keeps comments"
else
  echo "FAIL write result"
  cat "$SPEC"
  fail=1
fi

if [[ "$(cat "$KEEP")" == "$keep_before" ]]; then
  echo "PASS already-uppercase file is untouched"
else
  echo "FAIL already-uppercase file changed"
  fail=1
fi

second="$("$TOOL" --root "$ROOT" --write)"
if grep -q 'No changes.' <<< "$second"; then
  echo "PASS second run reports no changes"
else
  echo "FAIL second run"
  echo "$second"
  fail=1
fi

# Idempotent bytes.
before="$(cksum "$SPEC")"
"$TOOL" --root "$ROOT" --write >/dev/null
after="$(cksum "$SPEC")"
if [[ "$before" == "$after" ]]; then
  echo "PASS second run does not rewrite the file"
else
  echo "FAIL file bytes changed on second run"
  fail=1
fi

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL TESTS PASSED"
else
  echo "SOME TESTS FAILED"
  exit 1
fi
