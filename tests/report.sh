#!/usr/bin/env bash
# The readout joins goals.yaml with a saved snapshot. No Meta calls.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
CLIENT="reporttest"
BASE="$REPO/clients/$CLIENT"
CAMP="$BASE/campaigns/summer-sale"
SNAP="$CAMP/insights/2026-07-02"
fail=0

cleanup() { rm -rf "$BASE"; }
trap cleanup EXIT

mkdir -p "$SNAP/per-ad" "$BASE"
cat > "$CAMP/campaign.yaml" << 'EOF'
campaign:
  name: "Summer Traffic"
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: "Broad"
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
EOF
cat > "$CAMP/state.json" << 'EOF'
{
  "started_at": "2026-06-01T00:00:00Z",
  "ads": [
    {"name": "Ad_V1", "id": "1"},
    {"name": "Ad_V2", "id": "2"},
    {"name": "Ad_V3", "id": "3"}
  ]
}
EOF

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
  printf '%s\n' "$output" > "$BASE/last.out"
}

expect "missing goals" 1 "$REPO/bin/report" "$CLIENT" summer-sale
grep -q 'goals.yaml' "$BASE/last.out" || { echo "FAIL missing goals text"; fail=1; }

cat > "$BASE/goals.yaml" << 'EOF'
success:
  name: Cost per landing page view
  action_type: landing_page_view
  target_cost: 99
optimization:
  name: Link click
  action_type: link_click
EOF
cat > "$CAMP/goals.yaml" << 'EOF'
success:
  name: Cost per landing page view
  action_type: landing_page_view
  target_cost: 2.50
optimization:
  name: Link click
  action_type: link_click
EOF

python3 - << PY
import json
from pathlib import Path
snap = Path("$SNAP")

def row(spend, results, cost, frequency, clicks, ctr="1.20", impressions="10000"):
    return [{
        "spend": spend,
        "impressions": impressions,
        "frequency": frequency,
        "ctr": ctr,
        "actions": [
            {"action_type": "landing_page_view", "value": results},
            {"action_type": "link_click", "value": clicks},
        ],
        "cost_per_action_type": [
            {"action_type": "landing_page_view", "value": cost},
            {"action_type": "link_click", "value": "0.35"},
        ],
    }]

def write(path, payload):
    Path(path).write_text(json.dumps(payload), encoding="utf-8")

write(snap / "recent-7d-summary.json", row("140.00", "80", "1.75", "1.8", "100"))
write(snap / "prior-7d-summary.json", row("90.00", "30", "3.00", "1.4", "200"))
write(snap / "decision-7d-summary.json", row("40.00", "4", "10.00", "1.6", "40"))
write(snap / "lag-72h-summary.json", row("20.00", "2", "10.00", "1.5", "20"))
write(snap / "lifetime-summary.json", row("500.00", "200", "2.50", "1.6", "900"))
write(snap / "ftir.json", {"ftir": 0.52})
write(snap / "per-ad" / "Ad_V1-decision-7d.json", row("30.00", "2", "15.00", "3.4", "20"))
write(snap / "per-ad" / "Ad_V2-decision-7d.json", row("8.00", "2", "4.00", "1.4", "20"))
write(snap / "per-ad" / "Ad_V3-decision-7d.json", row("0.00", "0", "0", "0", "0", impressions="0"))
write(snap / "per-ad" / "Ad_V1-recent-7d.json", row("40.00", "10", "4.00", "3.4", "80"))
write(snap / "per-ad" / "Ad_V2-recent-7d.json", row("48.00", "40", "1.20", "1.4", "120"))
write(snap / "per-ad" / "Ad_V3-recent-7d.json", row("0.00", "0", "0", "0", "0", impressions="0"))
PY

expect "readout" 0 "$REPO/bin/report" "$CLIENT" summer-sale 2026-07-02
python3 - << 'PY' "$BASE/last.out" || fail=1
import sys
from pathlib import Path
text = Path(sys.argv[1]).read_text()
needles = [
    "under the $2.50 target",
    "Prior 7 days (2026-06-18 to 2026-06-24)",
    "fell from $3.00 to $1.75",
    "not compared to the success target",
    "Lifetime: spend $500.00",
    "Last 72 hours (2026-06-29 to 2026-07-01) are excluded",
    "Decision window (2026-06-22 to 2026-06-28)",
    "KEEP -> PROMOTE TO SCALING",
    "Breakdown effect: Ad_V1 spent the most",
    "Do not pause Ad_V1",
    "FTIR: 52%",
    "LPV/click: 80%",
    "Frequency alone is not a pause reason",
    "Ad_V1 costs $15.00 per landing_page_view, above the $2.50 target",
    "Ad_V3 spent $0",
    "Recommendations are read-only",
    "./scripts/launch-campaign.sh --confirm reporttest",
]
missing = [item for item in needles if item not in text]
v2 = text.find("Ad_V2:")
v1 = text.find("Ad_V1:")
v3 = text.find("Ad_V3:")
order_ok = 0 <= v2 < v1 < v3
if missing or not order_ok or "$99.00" in text:
    print("FAIL readout text", missing, "order", order_ok)
    print(text)
    raise SystemExit(1)
print("PASS readout text and ad order")
PY

rm "$CAMP/goals.yaml"
expect "client goals remain" 0 "$REPO/bin/report" "$CLIENT" summer-sale
grep -q 'under the $99.00 target' "$BASE/last.out" || { echo "FAIL client goals"; cat "$BASE/last.out"; fail=1; }

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL REPORT TESTS PASSED"
else
  echo "SOME REPORT TESTS FAILED"
  exit 1
fi
