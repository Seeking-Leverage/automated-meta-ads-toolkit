#!/usr/bin/env bash
# The launch script creates every object paused, resumes after a failure, and
# does not call Meta on a dry run. A fake uv sits first on PATH.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
CLIENT="launchscript"
BASE="$REPO/clients/$CLIENT"
CAMP="$BASE/campaigns/summer-sale"
FAKE="$(mktemp -d)"
LOG="$FAKE/calls.log"
fail=0

cleanup() { rm -rf "$BASE" "$FAKE"; }
trap cleanup EXIT

mkdir -p "$FAKE" "$CAMP/images" /tmp
cat > "$FAKE/uv" << EOF
#!/bin/bash
shift 2
printf '%s\n' "\$*" >> "$LOG"
if [[ "\$*" == *validate_only* ]]; then
  echo '[{"id":"999","status":"PAUSED"}]'
  exit 0
fi
if [[ "\$*" == *"campaign create"* ]]; then
  echo '[{"id":"111"}]'
  exit 0
fi
if [[ "\$*" == *"adset create"* ]]; then
  echo '[{"id":"222"}]'
  exit 0
fi
if [[ "\$*" == *"creative create"* ]]; then
  n=0
  [[ -f "$FAKE/creatives" ]] && n=\$(wc -l < "$FAKE/creatives" | tr -d ' ')
  echo x >> "$FAKE/creatives"
  echo "[{\"id\":\"c\${n}\"}]"
  exit 0
fi
if [[ "\$*" == *" ad create "* || "\$*" == ad\ create* ]]; then
  if [[ "\$*" == *Ad_V3* && ! -f "$FAKE/allow-v3" ]]; then
    echo "review rejected" >&2
    exit 1
  fi
  n=0
  [[ -f "$FAKE/ads" ]] && n=\$(wc -l < "$FAKE/ads" | tr -d ' ')
  echo x >> "$FAKE/ads"
  echo "[{\"id\":\"a\${n}\"}]"
  exit 0
fi
echo '[]'
exit 0
EOF
chmod +x "$FAKE/uv"
export PATH="$FAKE:$PATH"

python3 - << PY
import struct, zlib
from pathlib import Path
def png(path):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    w = h = 1080
    raw = b"".join(b"\\x00" + b"\\x00\\x00\\x00" * w for _ in range(h))
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    blob = b"\\x89PNG\\r\\n\\x1a\\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    Path(path).write_bytes(blob)
for name in ("feed-v1.png", "feed-v2.png", "feed-v3.png"):
    png("$CAMP/images/" + name)
PY

cat > "$BASE/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_PAGE_ID=123456789012345
META_MAX_DAILY_BUDGET_CENTS=100000
META_MAX_LIFETIME_BUDGET_CENTS=300000
EOF

cat > "$CAMP/campaign.yaml" << 'EOF'
ad_account_id: act_123
campaign:
  name: "Summer"
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: "Broad"
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: "Feed_V1"
    image: images/feed-v1.png
    page_id: "123456789012345"
    body: |
      Hookline for the first ad.
    title: "One"
    link_url: https://example.com/one
    cta: LEARN_MORE
  - name: "Feed_V2"
    image: images/feed-v2.png
    page_id: "123456789012345"
    body: |
      Second body.
    title: "Two"
    link_url: https://example.com/one
    cta: LEARN_MORE
  - name: "Feed_V3"
    image: images/feed-v3.png
    page_id: "123456789012345"
    body: |
      Third body.
    title: "Three"
    link_url: https://example.com/one
    cta: LEARN_MORE
landing:
  url: https://example.com/one
  mobile_load_ms: 1500
  message_match: true
ads:
  - name: "Ad_V1"
    creative_ref: "Feed_V1"
  - name: "Ad_V2"
    creative_ref: "Feed_V2"
  - name: "Ad_V3"
    creative_ref: "Feed_V3"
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
  printf '%s\n' "$output" > "$FAKE/last.out"
}

expect "usage" 2 "$REPO/scripts/launch-campaign.sh"
expect "dry run" 0 "$REPO/scripts/launch-campaign.sh" --dry-run "$CLIENT" summer-sale
if [[ ! -s "$LOG" ]] \
  && grep -q 'Hookline' "$FAKE/last.out" \
  && grep -q 'utm_campaign={{campaign.name}}' "$FAKE/last.out" \
  && grep -q -- '--status PAUSED' "$FAKE/last.out" \
  && grep -q -- '--special-ad-categories NONE' "$FAKE/last.out" \
  && grep -q -- '--targeting-countries US' "$FAKE/last.out" \
  && ! grep -q ACTIVE "$FAKE/last.out"; then
  echo "PASS dry run prints the chain and does not call Meta"
else
  echo "FAIL dry run output"
  cat "$FAKE/last.out"
  fail=1
fi

expect "first confirm stops on the third ad" 1 "$REPO/scripts/launch-campaign.sh" --confirm "$CLIENT" summer-sale
python3 - << PY || fail=1
import json, sys
from pathlib import Path
state = json.loads(Path("$CAMP/state.json").read_text())
ads = state.get("ads") or []
ok = (
    state["campaign"]["id"] == "111"
    and state["adset"]["id"] == "222"
    and len(state["creatives"]) == 3
    and len(ads) == 2
    and "completed_at" not in state
)
log = Path("$CAMP/launch.log").read_text()
ok = ok and "step_fail" in log and "review rejected" in log and "ACTIVE" not in log
print("PASS partial state" if ok else "FAIL partial state")
sys.exit(0 if ok else 1)
PY

: > "$LOG"
touch "$FAKE/allow-v3"
expect "resume creates the remaining ad" 0 "$REPO/scripts/launch-campaign.sh" --confirm "$CLIENT" summer-sale
python3 - << PY || fail=1
import json, sys
from pathlib import Path
state = json.loads(Path("$CAMP/state.json").read_text())
log = Path("$LOG").read_text()
calls = [line for line in log.splitlines() if line.strip()]
creates = [line for line in calls if "create" in line]
ok = (
    len(state["ads"]) == 3
    and state.get("completed_at")
    and len(creates) == 1
    and "ad create" in creates[0]
    and "Ad_V3" in creates[0]
    and "ACTIVE" not in log
    and "--status PAUSED" in creates[0]
    and "pixel-id" not in "\n".join(creates)
)
text = Path("$CAMP/launch.log").read_text()
ok = ok and "all_paused" in text
print("PASS resume" if ok else "FAIL resume")
if not ok:
    print(log)
    print(json.dumps(state, indent=2))
sys.exit(0 if ok else 1)
PY

: > "$LOG"
expect "second complete run creates nothing" 0 "$REPO/scripts/launch-campaign.sh" --confirm "$CLIENT" summer-sale
if [[ ! -s "$LOG" ]] && grep -q 'Already launched' "$FAKE/last.out"; then
  echo "PASS already launched skips Meta"
else
  echo "FAIL already launched"
  cat "$LOG" "$FAKE/last.out"
  fail=1
fi

SCALE="$BASE/campaigns/winner-scale"
mkdir -p "$SCALE"
cat > "$SCALE/campaign.yaml" << 'EOF'
ad_account_id: act_123
campaign:
  name: "Winner Scale"
  role: scaling
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: "Winners"
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: "Winner_Post"
    post_id: "123456789012345_987654321098765"
landing:
  url: https://example.com/one
  mobile_load_ms: 1500
  message_match: true
ads:
  - name: "Ad_Winner"
    creative_ref: "Winner_Post"
EOF
: > "$LOG"
expect "scaling dry run" 0 "$REPO/scripts/launch-campaign.sh" --dry-run "$CLIENT" winner-scale
if [[ ! -s "$LOG" ]] \
  && grep -q -- '--object-story-id 123456789012345_987654321098765' "$FAKE/last.out" \
  && grep -q -- '--status PAUSED' "$FAKE/last.out" \
  && ! grep -q ACTIVE "$FAKE/last.out"; then
  echo "PASS scaling dry run promotes the post id and stays paused"
else
  echo "FAIL scaling dry run"
  cat "$FAKE/last.out"
  fail=1
fi

CITY="$BASE/campaigns/city-radius"
mkdir -p "$CITY/images"
cp "$CAMP/images/feed-v1.png" "$CITY/images/feed-v1.png"
cat > "$CITY/campaign.yaml" << 'EOF'
ad_account_id: act_123
campaign:
  name: "City"
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
  special_ad_categories: [HOUSING]
adset:
  name: "City"
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
  cities:
    - key: "2420379"
      radius: 15
      distance_unit: mile
creatives:
  - name: "Feed_V1"
    image: images/feed-v1.png
    page_id: "123456789012345"
    body: |
      City copy.
    title: "City"
    link_url: https://example.com/one
    cta: LEARN_MORE
landing:
  url: https://example.com/one
  mobile_load_ms: 1500
  message_match: true
ads:
  - name: "Ad_V1"
    creative_ref: "Feed_V1"
EOF
: > "$LOG"
expect "city dry run" 0 "$REPO/scripts/launch-campaign.sh" --dry-run "$CLIENT" city-radius
if [[ ! -s "$LOG" ]] \
  && grep -q -- '--special-ad-categories HOUSING' "$FAKE/last.out" \
  && grep -q -- '--targeting' "$FAKE/last.out" \
  && grep -q '2420379' "$FAKE/last.out" \
  && ! grep -q -- '--targeting-countries' "$FAKE/last.out" \
  && grep -q -- '--status PAUSED' "$FAKE/last.out"; then
  echo "PASS city dry run sends targeting JSON and the housing category"
else
  echo "FAIL city dry run"
  cat "$FAKE/last.out"
  fail=1
fi

APP="$BASE/campaigns/app-install"
mkdir -p "$APP/images"
cp "$CAMP/images/feed-v1.png" "$APP/images/feed-v1.png"
cat > "$APP/campaign.yaml" << 'EOF'
ad_account_id: act_123
campaign:
  name: "App"
  objective: OUTCOME_APP_PROMOTION
  daily_budget_cents: 5000
adset:
  name: "App"
  optimization_goal: APP_INSTALLS
  billing_event: IMPRESSIONS
  countries: [US]
  promoted_object:
    application_id: "555"
    object_store_url: https://apps.apple.com/app/id555
creatives:
  - name: "Feed_V1"
    image: images/feed-v1.png
    page_id: "123456789012345"
    body: |
      Install copy.
    title: "Install"
    link_url: https://example.com/one
    cta: DOWNLOAD
landing:
  url: https://example.com/one
  mobile_load_ms: 1500
  message_match: true
ads:
  - name: "Ad_V1"
    creative_ref: "Feed_V1"
EOF
: > "$LOG"
expect "app dry run" 0 "$REPO/scripts/launch-campaign.sh" --dry-run "$CLIENT" app-install
if [[ ! -s "$LOG" ]] \
  && grep -q -- '--promoted-object' "$FAKE/last.out" \
  && grep -q 'application_id' "$FAKE/last.out" \
  && grep -q -- '--status PAUSED' "$FAKE/last.out"; then
  echo "PASS app dry run sends the promoted object"
else
  echo "FAIL app dry run"
  cat "$FAKE/last.out"
  fail=1
fi

GROUP="$BASE/campaigns/grouped-offer"
mkdir -p "$GROUP/images"
python3 - << PY
import struct, zlib
from pathlib import Path
def png(path, w, h):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\\x00" + b"\\x00\\x00\\x00" * w for _ in range(h))
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    blob = b"\\x89PNG\\r\\n\\x1a\\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    Path(path).write_bytes(blob)
png("$GROUP/images/offer_1x1.png", 1080, 1080)
png("$GROUP/images/offer_4x5.png", 1080, 1350)
png("$GROUP/images/offer_9x16.png", 1080, 1920)
PY
cat > "$BASE/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_PAGE_ID=123456789012345
META_INSTAGRAM_USER_ID=17841400000000000
META_MAX_DAILY_BUDGET_CENTS=100000
META_MAX_LIFETIME_BUDGET_CENTS=300000
EOF
cat > "$GROUP/image-hashes.json" << 'EOF'
{
  "offer_1x1.png": "hashsquare",
  "offer_4x5.png": "hashfeed",
  "offer_9x16.png": "hashstory"
}
EOF
cat > "$GROUP/campaign.yaml" << 'EOF'
ad_account_id: act_123
campaign:
  name: "Grouped"
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: "Grouped"
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: "Offer"
    images:
      square: images/offer_1x1.png
      feed: images/offer_4x5.png
      story: images/offer_9x16.png
    page_id: "123456789012345"
    body: |
      Grouped copy.
    title: "Grouped"
    link_url: https://example.com/one
    cta: LEARN_MORE
landing:
  url: https://example.com/one
  mobile_load_ms: 1500
  message_match: true
ads:
  - name: "Ad_Offer"
    creative_ref: "Offer"
EOF
: > "$LOG"
expect "grouped dry run" 0 "$REPO/scripts/launch-campaign.sh" --dry-run "$CLIENT" grouped-offer
if [[ ! -s "$LOG" ]] \
  && grep -q -- '--asset-feed-spec' "$FAKE/last.out" \
  && grep -q -- '--instagram-user-id 17841400000000000' "$FAKE/last.out" \
  && grep -q -- '--status PAUSED' "$FAKE/last.out" \
  && ! grep -q ACTIVE "$FAKE/last.out"; then
  echo "PASS grouped dry run builds one placement creative"
else
  echo "FAIL grouped dry run"
  cat "$FAKE/last.out"
  fail=1
fi

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL LAUNCH SCRIPT TESTS PASSED"
else
  echo "SOME LAUNCH SCRIPT TESTS FAILED"
  exit 1
fi
