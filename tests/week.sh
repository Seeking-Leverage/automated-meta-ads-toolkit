#!/usr/bin/env bash
# One week command pulls and writes a readout for every launched campaign.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
CLIENT="weektest"
BASE="$REPO/clients/$CLIENT"
FAKE="$(mktemp -d)"
fail=0

cleanup() { rm -rf "$BASE" "$FAKE"; }
trap cleanup EXIT

mkdir -p "$FAKE" /tmp
cat > "$FAKE/uv" << EOF
#!/bin/bash
if [[ "\$*" == *insights* ]]; then
  echo '[{"spend":"10.00","impressions":"2000","frequency":"3.4","ctr":"1.2","actions":[{"action_type":"landing_page_view","value":"5"}],"cost_per_action_type":[{"action_type":"landing_page_view","value":"2.00"}]}]'
  exit 0
fi
echo '[]'
exit 0
EOF
chmod +x "$FAKE/uv"
export PATH="$FAKE:$PATH"

mkdir -p "$BASE/campaigns/beta" "$BASE/campaigns/alpha" "$BASE/campaigns/draft"
cat > "$BASE/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_MAX_DAILY_BUDGET_CENTS=10000
META_MAX_LIFETIME_BUDGET_CENTS=300000
EOF
cat > "$BASE/goals.yaml" << 'EOF'
success:
  name: Cost per landing page view
  action_type: landing_page_view
  target_cost: 2.50
EOF

write_state() {
  local slug="$1" name="$2"
  cat > "$BASE/campaigns/$slug/state.json" << EOF
{"campaign":{"id":"111","name":"$name"},"ad_account_id":"act_123","ads":[{"name":"Ad_One","id":"444"}]}
EOF
  cat > "$BASE/campaigns/$slug/campaign.yaml" << EOF
campaign:
  name: "$name"
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
EOF
}
write_state alpha "Alpha Traffic"
write_state beta "Beta Traffic"
echo 'campaign: {name: "Draft"}' > "$BASE/campaigns/draft/campaign.yaml"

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

expect "week" 0 "$REPO/scripts/week.sh" "$CLIENT" 2026-07-02
python3 - << 'PY' "$FAKE/last.out" "$BASE" || fail=1
import sys
from pathlib import Path
out = Path(sys.argv[1]).read_text()
base = Path(sys.argv[2])
alpha = (base / "campaigns/alpha/insights/2026-07-02/readout.md").read_text()
beta = (base / "campaigns/beta/insights/2026-07-02/readout.md").read_text()
draft = base / "campaigns/draft/insights"
ok = (
    "Skipping draft: no state.json yet." in out
    and out.find("=== alpha ===") < out.find("=== beta ===")
    and "Alpha Traffic" in alpha
    and "Beta Traffic" in beta
    and "under the $2.50 target" in alpha
    and "KEEP -> PROMOTE TO SCALING" in alpha
    and "Last 72 hours" in alpha
    and "./scripts/launch-campaign.sh --confirm weektest <scaling-slug>" in alpha
    and "Week saved for 2 campaign(s)." in out
    and not draft.exists()
)
print("PASS week readouts" if ok else "FAIL week readouts")
if not ok:
    print(out)
    print("--- alpha ---")
    print(alpha)
    raise SystemExit(1)
PY

rm -rf "$BASE/campaigns/alpha" "$BASE/campaigns/beta"
expect "no launched campaigns" 1 "$REPO/scripts/week.sh" "$CLIENT" 2026-07-02
grep -q 'No launched campaigns' "$FAKE/last.out" || { echo "FAIL empty week text"; fail=1; }

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL WEEK TESTS PASSED"
else
  echo "SOME WEEK TESTS FAILED"
  exit 1
fi
