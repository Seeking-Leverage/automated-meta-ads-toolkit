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
  role: sandbox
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
mode: dtc
target_cpa: 2.50
gross_margin: 0.60          # break-even ROAS = 1 / gross_margin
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
write(snap / "decision-summary.json", row("40.00", "4", "10.00", "1.6", "40"))
write(snap / "decision-7d-summary.json", row("4.00", "0", "0", "1.6", "4"))
write(snap / "lag-72h-summary.json", row("20.00", "2", "10.00", "1.5", "20"))
write(snap / "lifetime-summary.json", row("500.00", "200", "2.50", "1.6", "900"))
write(snap / "ftir.json", {"ftir": 0.52})
write(snap / "per-ad" / "Ad_V1-decision.json", row("30.00", "2", "15.00", "3.4", "20"))
write(snap / "per-ad" / "Ad_V2-decision.json", row("8.00", "2", "4.00", "1.4", "20"))
write(snap / "per-ad" / "Ad_V3-decision.json", row("0.00", "0", "0", "0", "0", impressions="0"))
write(snap / "per-ad" / "Ad_V1-decision-7d.json", row("5.00", "5", "1.00", "1.1", "20"))
write(snap / "per-ad" / "Ad_V2-decision-7d.json", row("5.00", "5", "1.00", "1.1", "20"))
write(snap / "per-ad" / "Ad_V3-decision-7d.json", row("5.00", "5", "1.00", "1.1", "20"))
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
    "Decision spend through 2026-06-28 (last 72 hours excluded): spend $40.00, 4 results",
    "KEEP -> PROMOTE TO SCALING",
    "Breakdown effect: Ad_V1 spent the most",
    "Do not pause Ad_V1",
    "FTIR: 52%",
    "LPV/click: 80%",
    "Break-even ROAS: 1.67",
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
if missing or not order_ok or "$99.00" in text or "WAIT:" in text or "7-day decision file" in text:
    print("FAIL readout text", missing, "order", order_ok)
    print(text)
    raise SystemExit(1)
print("PASS readout text and ad order")
PY

python3 - << PY
import json
from pathlib import Path
snap = Path("$SNAP")

def row(spend, results, cost):
    return [{
        "spend": spend,
        "impressions": "10000",
        "frequency": "1.6",
        "ctr": "1.20",
        "actions": [
            {"action_type": "landing_page_view", "value": results},
            {"action_type": "link_click", "value": "40"},
            {"action_type": "lead", "value": "8"},
            {"action_type": "qualified_lead", "value": "2"},
        ],
        "cost_per_action_type": [
            {"action_type": "landing_page_view", "value": cost},
            {"action_type": "lead", "value": "5.00"},
            {"action_type": "qualified_lead", "value": "20.00"},
        ],
    }]

Path(snap / "decision-summary.json").write_text(json.dumps(row("5.00", "4", "1.25")), encoding="utf-8")
PY
expect "wait under 3x" 0 "$REPO/bin/report" "$CLIENT" summer-sale 2026-07-02
grep -q 'WAIT: spend $5.00 is under 3x target CPA' "$BASE/last.out" || { echo "FAIL wait call"; cat "$BASE/last.out"; fail=1; }

python3 - << PY
import json
from pathlib import Path
Path("$SNAP/decision-summary.json").write_text(json.dumps([{
    "spend": "8.00",
    "impressions": "10000",
    "frequency": "1.6",
    "ctr": "1.20",
    "actions": [{"action_type": "landing_page_view", "value": "2"}],
    "cost_per_action_type": [{"action_type": "landing_page_view", "value": "4.00"}],
}]), encoding="utf-8")
PY
expect "extend at 2 results" 0 "$REPO/bin/report" "$CLIENT" summer-sale 2026-07-02
grep -q 'EXTEND +1x CPA' "$BASE/last.out" || { echo "FAIL extend call"; cat "$BASE/last.out"; fail=1; }

python3 - << PY
import json
from pathlib import Path
Path("$SNAP/decision-summary.json").write_text(json.dumps([{
    "spend": "8.00",
    "impressions": "10000",
    "frequency": "1.6",
    "ctr": "1.20",
    "actions": [{"action_type": "landing_page_view", "value": "1"}],
    "cost_per_action_type": [{"action_type": "landing_page_view", "value": "8.00"}],
}]), encoding="utf-8")
PY
expect "cut at 1 result" 0 "$REPO/bin/report" "$CLIENT" summer-sale 2026-07-02
grep -q 'Ad set call: CUT' "$BASE/last.out" || { echo "FAIL cut call"; cat "$BASE/last.out"; fail=1; }

python3 - << PY
import json
from pathlib import Path
Path("$SNAP/decision-summary.json").write_text(json.dumps([{
    "spend": "10.00",
    "impressions": "10000",
    "frequency": "1.6",
    "ctr": "1.20",
    "actions": [{"action_type": "landing_page_view", "value": "2"}],
    "cost_per_action_type": [{"action_type": "landing_page_view", "value": "5.00"}],
}]), encoding="utf-8")
PY
expect "cut after the extra spend" 0 "$REPO/bin/report" "$CLIENT" summer-sale 2026-07-02
grep -q 'Ad set call: CUT' "$BASE/last.out" || { echo "FAIL cut after extend"; cat "$BASE/last.out"; fail=1; }

python3 - << 'PY'
from pathlib import Path
path = Path("clients/reporttest/campaigns/summer-sale/campaign.yaml")
text = path.read_text().replace("role: sandbox", "role: scaling")
path.write_text(text)
path = Path("clients/reporttest/campaigns/summer-sale/insights/2026-07-02/decision-summary.json")
path.write_text('''[{
    "spend": "40.00",
    "impressions": "10000",
    "frequency": "1.6",
    "ctr": "1.20",
    "actions": [{"action_type": "landing_page_view", "value": "4"}],
    "cost_per_action_type": [{"action_type": "landing_page_view", "value": "10.00"}]
}]''')
PY
expect "scaling skips the sandbox call" 0 "$REPO/bin/report" "$CLIENT" summer-sale 2026-07-02
if grep -q 'already holds winners' "$BASE/last.out" && ! grep -q 'KEEP -> PROMOTE TO SCALING' "$BASE/last.out"; then
  echo "PASS scaling readout"
else
  echo "FAIL scaling readout"
  cat "$BASE/last.out"
  fail=1
fi

python3 - << 'PY'
from pathlib import Path
path = Path("clients/reporttest/campaigns/summer-sale/campaign.yaml")
path.write_text(path.read_text().replace("role: scaling", "role: tof"))
PY
expect "tof skips the sandbox call" 0 "$REPO/bin/report" "$CLIENT" summer-sale 2026-07-02
if grep -q 'Top of funnel: judge FTIR' "$BASE/last.out" && ! grep -q 'Ad set call:' "$BASE/last.out"; then
  echo "PASS tof readout"
else
  echo "FAIL tof readout"
  cat "$BASE/last.out"
  fail=1
fi

cat > "$CAMP/goals.yaml" << 'EOF'
mode: b2b
target_cpa: 20
lead:
  name: Lead
  action_type: lead
qualified:
  name: Qualified lead
  action_type: qualified_lead
success:
  name: Cost per qualified lead
  action_type: qualified_lead
  target_cost: 20
EOF
python3 - << 'PY'
from pathlib import Path
Path("clients/reporttest/campaigns/summer-sale/campaign.yaml").write_text(
    Path("clients/reporttest/campaigns/summer-sale/campaign.yaml").read_text().replace("role: tof", "role: sandbox")
)
Path("clients/reporttest/campaigns/summer-sale/insights/2026-07-02/decision-summary.json").write_text('''[{
    "spend": "40.00",
    "impressions": "10000",
    "frequency": "1.6",
    "ctr": "1.20",
    "actions": [
        {"action_type": "qualified_lead", "value": "2"},
        {"action_type": "lead", "value": "8"},
        {"action_type": "landing_page_view", "value": "4"}
    ],
    "cost_per_action_type": [
        {"action_type": "qualified_lead", "value": "20.00"},
        {"action_type": "lead", "value": "5.00"}
    ]
}]''')
PY
expect "b2b qualified leads" 0 "$REPO/bin/report" "$CLIENT" summer-sale 2026-07-02
if grep -q '8 raw leads, $5.00 each' "$BASE/last.out" && grep -q '2 qualified leads, $20.00 each' "$BASE/last.out"; then
  echo "PASS b2b readout"
else
  echo "FAIL b2b readout"
  cat "$BASE/last.out"
  fail=1
fi

cat > "$CAMP/goals.yaml" << 'EOF'
mode: saas
success:
  name: Cost per landing page view
  action_type: landing_page_view
  target_cost: 2.50
EOF
expect "unknown mode" 1 "$REPO/bin/report" "$CLIENT" summer-sale 2026-07-02
grep -q "not dtc, b2b, or marketplace" "$BASE/last.out" || { echo "FAIL unknown mode text"; cat "$BASE/last.out"; fail=1; }

python3 - << 'PY'
from pathlib import Path
path = Path("clients/reporttest/campaigns/summer-sale/campaign.yaml")
text = path.read_text()
if "side:" not in text:
    text = text.replace("role: sandbox", "role: sandbox\n  side: demand")
path.write_text(text)
PY
cat > "$CAMP/goals.yaml" << 'EOF'
mode: marketplace
take_rate: 0.15
fill_rate: 0.72
fill_rate_floor: 0.80
target_cpa: 25
success:
  name: Cost per completed transaction
  action_type: purchase
  target_cost: 25
EOF
python3 - << 'PY'
import json
from pathlib import Path
Path("clients/reporttest/campaigns/summer-sale/insights/2026-07-02/decision-summary.json").write_text(json.dumps([{
    "spend": "100.00",
    "impressions": "10000",
    "frequency": "1.6",
    "ctr": "1.20",
    "actions": [{"action_type": "purchase", "value": "4"}],
    "action_values": [{"action_type": "purchase", "value": "800.00"}],
    "cost_per_action_type": [{"action_type": "purchase", "value": "25.00"}],
}]), encoding="utf-8")
Path("clients/reporttest/campaigns/summer-sale/insights/2026-07-02/recent-7d-summary.json").write_text(json.dumps([{
    "spend": "140.00",
    "impressions": "10000",
    "frequency": "1.8",
    "ctr": "1.20",
    "actions": [
        {"action_type": "purchase", "value": "8"},
        {"action_type": "landing_page_view", "value": "80"},
        {"action_type": "link_click", "value": "100"},
    ],
    "action_values": [{"action_type": "purchase", "value": "800.00"}],
    "cost_per_action_type": [{"action_type": "purchase", "value": "17.50"}],
}]), encoding="utf-8")
PY
expect "marketplace readout" 0 "$REPO/bin/report" "$CLIENT" summer-sale 2026-07-02
if grep -q 'Side: demand' "$BASE/last.out" \
  && grep -q '4 completed transactions' "$BASE/last.out" \
  && grep -q 'GMV this window: $800.00' "$BASE/last.out" \
  && grep -q 'Contribution: $120.00' "$BASE/last.out" \
  && grep -q 'Fill rate: 72%' "$BASE/last.out" \
  && grep -q 'Judge density per market' "$BASE/last.out"; then
  echo "PASS marketplace readout"
else
  echo "FAIL marketplace readout"
  cat "$BASE/last.out"
  fail=1
fi

for invalid in 'take_rate: 15' 'fill_rate: 1.01' 'fill_rate_floor: 0' 'take_rate: -0.1' 'fill_rate: bad'; do
  cat > "$CAMP/goals.yaml" << EOF
mode: marketplace
$invalid
success:
  action_type: purchase
EOF
  expect "reject $invalid" 1 "$REPO/bin/report" "$CLIENT" summer-sale 2026-07-02
  if ! grep -Fq "${invalid%%:*} must be a decimal in (0, 1]" "$BASE/last.out"; then
    echo "FAIL rate error should name the field and range"
    cat "$BASE/last.out"
    fail=1
  fi
done

cat > "$CAMP/campaign.yaml" << 'EOF'
campaign:
  side: supply
adset:
  countries: [US]
  cities:
    - key: "101"
      name: Austin
    - key: "102"
  targeting:
    geo_locations:
      countries: [US, DE]
      cities:
        - key: "201"
          name: Berlin
        - key: "202"
EOF
cat > "$CAMP/goals.yaml" << 'EOF'
mode: marketplace
take_rate: 0.15
fill_rate: 1
fill_rate_floor: 1.0
success:
  name: Activated providers
  action_type: provider_activation
EOF
cat > "$SNAP/decision-summary.json" << 'EOF'
[{"spend":"60.00","actions":[{"action_type":"provider_activation","value":"3"}]}]
EOF
expect "supply without GMV at inclusive rate limit" 0 "$REPO/bin/report" "$CLIENT" summer-sale
if grep -Fq 'Marketplace supply: 3 Activated providers, $20.00 each.' "$BASE/last.out" \
  && grep -Fq 'Fill rate: 100%. Floor is 100%.' "$BASE/last.out" \
  && ! grep -Eq 'completed transactions|GMV|[Cc]ontribution' "$BASE/last.out"; then
  echo "PASS supply uses the success name without transaction warnings"
else
  echo "FAIL supply result label or GMV warning"
  cat "$BASE/last.out"
  fail=1
fi
if grep -Fq 'Markets in this campaign: US, DE, Austin (101), 102, Berlin (201), 202.' "$BASE/last.out"; then
  echo "PASS top-level and nested markets include city names and keys without repeated countries"
else
  echo "FAIL marketplace markets"
  cat "$BASE/last.out"
  fail=1
fi

cat > "$CAMP/goals.yaml" << 'EOF'
mode: marketplace
take_rate: 1
success:
  action_type: provider_activation
EOF
cat > "$SNAP/decision-summary.json" << 'EOF'
[{"spend":"60.00","actions":[{"action_type":"provider_activation","value":"3"}],
  "action_values":[{"action_type":"purchase","value":"90.00"}]}]
EOF
expect "supply with GMV and no success name" 0 "$REPO/bin/report" "$CLIENT" summer-sale
if grep -Fq 'Marketplace supply: 3 provider_activation' "$BASE/last.out" \
  && grep -Fq 'GMV this window: $90.00' "$BASE/last.out" \
  && grep -Fq 'Contribution: $90.00' "$BASE/last.out"; then
  echo "PASS supply falls back to the action and shows available GMV"
else
  echo "FAIL supply fallback or optional economics"
  cat "$BASE/last.out"
  fail=1
fi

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
