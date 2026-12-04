#!/usr/bin/env bash
# Walk the four creates the launch skill runs, against a fake CLI.
# Every object is created PAUSED. IDs land in state.json via bin/meta-id.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
META="$REPO/bin/meta"
ID="$REPO/bin/meta-id"
CLIENT="launchtest"
BASE="$REPO/clients/$CLIENT/campaigns/example-traffic"
FAKE="$(mktemp -d)"
fail=0

cleanup() { rm -rf "$REPO/clients/$CLIENT" "$FAKE"; }
trap cleanup EXIT

mkdir -p "$FAKE" "$BASE" /tmp
cat > "$FAKE/uv" << 'EOF'
#!/bin/bash
# Invoked as: uv run meta <cli args>
shift 2
printf '%s\n' "$*" >> "${FAKE_LOG:?}"
resource=""
prev=""
for arg in "$@"; do
  if [[ "$arg" == "create" ]]; then
    resource="$prev"
    break
  fi
  prev="$arg"
done
case "$resource" in
  campaign) echo '[{"id":"111","status":"PAUSED"}]' ;;
  adset) echo '[{"id":"222","status":"PAUSED"}]' ;;
  creative) echo '[{"id":"333","status":"PAUSED"}]' ;;
  ad) echo '[{"id":"444","status":"PAUSED"}]' ;;
  *) echo '[]' ;;
esac
exit 0
EOF
chmod +x "$FAKE/uv"
export PATH="$FAKE:$PATH"
export FAKE_LOG="$FAKE/calls.log"

cat > "$REPO/clients/$CLIENT/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_MAX_DAILY_BUDGET_CENTS=10000
META_MAX_LIFETIME_BUDGET_CENTS=300000
EOF

run_id() {
  local output
  set +e
  output="$("$META" "$CLIENT" "$@")"
  local code=$?
  set -e
  if [[ "$code" -ne 0 ]]; then
    echo "command failed: $*" >&2
    echo "$output" >&2
    return 1
  fi
  printf '%s\n' "$output" | "$ID"
}

campaign_id="$(run_id -o json --no-input ads --ad-account-id act_123 campaign create \
  --name "Example" --objective OUTCOME_TRAFFIC --daily-budget 5000 --status PAUSED)"
adset_id="$(run_id -o json --no-input ads --ad-account-id act_123 adset create \
  --campaign-id "$campaign_id" --name "Broad" --optimization-goal LANDING_PAGE_VIEWS \
  --billing-event IMPRESSIONS --targeting-countries US --status PAUSED)"
creative_id="$(run_id -o json --no-input ads --ad-account-id act_123 creative create \
  --name "Feed" --page-id 123 --image /tmp/feed.png --body "Copy" --title "Title" \
  --link-url "https://example.com" --call-to-action LEARN_MORE --status PAUSED)"
ad_id="$(run_id -o json --no-input ads --ad-account-id act_123 ad create \
  --adset-id "$adset_id" --name "Ad" --creative-id "$creative_id" --status PAUSED)"

cat > "$BASE/state.json" << EOF
{
  "ad_account_id": "act_123",
  "campaign": {"name": "Example", "id": "$campaign_id"},
  "adset": {"name": "Broad", "id": "$adset_id"},
  "creatives": [{"name": "Feed", "id": "$creative_id"}],
  "ads": [{"name": "Ad", "creative_id": "$creative_id", "id": "$ad_id"}]
}
EOF

if [[ "$campaign_id" == "111" && "$adset_id" == "222" && "$creative_id" == "333" && "$ad_id" == "444" ]]; then
  echo "PASS ids came from bin/meta-id"
else
  echo "FAIL ids: $campaign_id $adset_id $creative_id $ad_id"
  fail=1
fi

if grep -q '"id": "111"' "$BASE/state.json" && grep -q '"id": "444"' "$BASE/state.json"; then
  echo "PASS state.json records campaign, ad set, creative, and ad"
else
  echo "FAIL state.json"
  cat "$BASE/state.json"
  fail=1
fi

if [[ "$(grep -c -- '--status PAUSED' "$FAKE_LOG")" -eq 4 ]] && ! grep -q 'ACTIVE' "$FAKE_LOG"; then
  echo "PASS all four creates were PAUSED"
else
  echo "FAIL status flags"
  cat "$FAKE_LOG"
  fail=1
fi

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL TESTS PASSED"
else
  echo "SOME TESTS FAILED"
  exit 1
fi
