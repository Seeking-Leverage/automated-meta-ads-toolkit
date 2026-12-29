#!/usr/bin/env bash
# Each preflight rule fails in plain words and does not call Meta.
# A spec that passes the local rules runs the CLI validate_only option.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
CHECK="$REPO/bin/check"
CLIENT="checktest"
BASE="$REPO/clients/$CLIENT"
FAKE="$(mktemp -d)"
fail=0

cleanup() { rm -rf "$BASE" "$FAKE"; }
trap cleanup EXIT

mkdir -p "$FAKE"
cat > "$FAKE/uv" << EOF
#!/bin/bash
echo "UV_CALLED: \$*" >> "$FAKE/uv.log"
exit 0
EOF
chmod +x "$FAKE/uv"
export PATH="$FAKE:$PATH"
mkdir -p /tmp

python3 - << 'PY' "$BASE"
import struct, sys, zlib
from pathlib import Path

def png(path, w, h):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + b"\x00\x00\x00" * w for _ in range(h))
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    blob = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_bytes(blob)

base = Path(sys.argv[1])
png(base / "images" / "ok.png", 1080, 1080)
png(base / "images" / "small.png", 100, 100)
png(base / "images" / "wide.png", 2160, 1080)
png(base / "images" / "story.png", 1080, 1920)
png(base / "images" / "feed.png", 1080, 1350)
PY

write_env() {
  cat > "$BASE/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_MAX_DAILY_BUDGET_CENTS=10000
META_MAX_LIFETIME_BUDGET_CENTS=300000
META_PAGE_ID=
EOF
}

write_spec() {
  local slug="$1" body="$2"
  local dir="$BASE/campaigns/$slug"
  mkdir -p "$dir/images"
  cp "$BASE/images/ok.png" "$dir/images/ok.png"
  cp "$BASE/images/small.png" "$dir/images/small.png"
  cp "$BASE/images/wide.png" "$dir/images/wide.png"
  cp "$BASE/images/story.png" "$dir/images/story.png"
  cp "$BASE/images/feed.png" "$dir/images/feed.png"
  printf '%s\n' "$body" > "$dir/campaign.yaml"
}

expect_fail() {
  local name="$1" slug="$2" needle="$3"
  rm -f "$FAKE/uv.log"
  set +e
  out="$("$CHECK" "$CLIENT" "$slug" 2>&1)"
  code=$?
  set -e
  if [[ "$code" -ne 0 ]] && grep -q "$needle" <<< "$out" && [[ ! -s "$FAKE/uv.log" ]]; then
    echo "PASS $name"
  else
    echo "FAIL $name (exit $code)"
    echo "$out" | sed 's/^/    /'
    fail=1
  fi
}

write_env

write_spec lowercase "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Lower
  objective: outcome_traffic
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "lowercase objective" lowercase "not a Meta Ads CLI 1.3.1 value"

write_spec missing-media "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Missing
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/feed-v1.jpg
    page_id: "123456789012345"
    cta: LEARN_MORE
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "missing media" missing-media "is missing"

write_spec small-image "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Small
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/small.png
    page_id: "123456789012345"
    cta: LEARN_MORE
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "image too small" small-image "1080"

write_spec wide-image "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Wide
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/wide.png
    page_id: "123456789012345"
    cta: LEARN_MORE
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "image aspect" wide-image "1.91:1"

write_spec story-image "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Story
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Reel
    image: images/story.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    body: |
      Vertical copy.
    title: Story
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1200
  message_match: true
ads:
  - name: Ad
    creative_ref: Reel
EOF
)"
: > "$FAKE/uv.log"
set +e
out="$("$CHECK" "$CLIENT" story-image 2>&1)"
code=$?
set -e
if [[ "$code" -eq 0 ]] && grep -q 'Nothing was created' <<< "$out"; then
  echo "PASS 9:16 image is allowed"
else
  echo "FAIL 9:16 image (exit $code)"
  echo "$out" | sed 's/^/    /'
  fail=1
fi

write_spec slow-landing "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Slow
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 4200
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "slow landing page" slow-landing "3000"

write_spec over-budget "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Over
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 20000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "budget over ceiling" over-budget "ceiling"

write_spec sales-domain "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Sales
  objective: OUTCOME_SALES
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: OFFSITE_CONVERSIONS
  billing_event: IMPRESSIONS
  countries: [US]
  pixel_id: "123456789012345"
  custom_event_type: PURCHASE
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: SHOP_NOW
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "sales without conversion domain" sales-domain "conversion domain"

write_spec sales-no-pixel "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Sales
  objective: OUTCOME_SALES
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: OFFSITE_CONVERSIONS
  billing_event: IMPRESSIONS
  countries: [US]
  custom_event_type: PURCHASE
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: SHOP_NOW
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
    conversion_domain: example.com
EOF
)"
expect_fail "sales without pixel" sales-no-pixel "pixel_id"

write_spec eu-dsa "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Europe
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [DE]
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "EU without DSA" eu-dsa "DSA"

write_spec no-page "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: NoPage
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/ok.png
    cta: LEARN_MORE
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "missing page id" no-page "page id"

write_spec ready "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Ready
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    body: |
      A line of copy.
    title: Headline
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"

: > "$FAKE/uv.log"
set +e
out="$("$CHECK" "$CLIENT" ready 2>&1)"
code=$?
set -e
if [[ "$code" -eq 0 ]] && grep -q 'Nothing was created' <<< "$out" \
  && grep -q 'validate_only' "$FAKE/uv.log" && grep -q -- '--status PAUSED' "$FAKE/uv.log" \
  && grep -q -- '--special-ad-categories NONE' "$FAKE/uv.log"; then
  echo "PASS valid spec runs validate_only and creates nothing"
else
  echo "FAIL valid spec (exit $code)"
  echo "$out" | sed 's/^/    /'
  echo "--- uv log ---"
  cat "$FAKE/uv.log" 2>/dev/null | sed 's/^/    /'
  fail=1
fi

# The file shipped in the repo, plus a real-sized image and a filled-in .env.
EX_SLUG="from-example"
EX_DIR="$BASE/campaigns/$EX_SLUG"
mkdir -p "$EX_DIR/images"
cp "$REPO/clients/example-client/campaigns/example-traffic-jul26/campaign.yaml" "$EX_DIR/campaign.yaml"
python3 - << PY
from pathlib import Path
w = h = 1080
sof = bytes([
    0xFF, 0xC0, 0x00, 0x0B, 0x08,
    (h >> 8) & 0xFF, h & 0xFF,
    (w >> 8) & 0xFF, w & 0xFF,
    0x01, 0x01, 0x11, 0x00,
])
blob = b"\\xff\\xd8" + sof + b"\\xff\\xd9"
for name in ("feed-v1.jpg", "feed-v2.jpg", "reel-v3.jpg"):
    Path("$EX_DIR/images").joinpath(name).write_bytes(blob)
PY
: > "$FAKE/uv.log"
set +e
out="$("$CHECK" "$CLIENT" "$EX_SLUG" 2>&1)"
code=$?
set -e
if [[ "$code" -eq 0 ]] && grep -q 'Nothing was created' <<< "$out" && grep -q 'validate_only' "$FAKE/uv.log"; then
  echo "PASS shipped example spec passes the check once the images and .env exist"
else
  echo "FAIL shipped example spec (exit $code)"
  echo "$out" | sed 's/^/    /'
  echo "--- uv log ---"
  cat "$FAKE/uv.log" 2>/dev/null | sed 's/^/    /'
  fail=1
fi

write_spec sandbox-missing-tag "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Sandbox
  role: sandbox
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  persona: founder
  angle: speed
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "sandbox needs an offer tag" sandbox-missing-tag "adset.offer"

write_spec scaling-missing-post "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Scaling
  role: scaling
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Winner
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Winner
EOF
)"
expect_fail "scaling needs a post id" scaling-missing-post "post_id"

write_spec scaling-ready "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Scaling
  role: scaling
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Winner
    post_id: "123456789012345_987654321098765"
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Winner
EOF
)"
: > "$FAKE/uv.log"
set +e
out="$("$CHECK" "$CLIENT" scaling-ready 2>&1)"
code=$?
set -e
if [[ "$code" -eq 0 ]] && grep -q 'Nothing was created' <<< "$out" && grep -q 'validate_only' "$FAKE/uv.log"; then
  echo "PASS scaling spec with a post id passes the check"
else
  echo "FAIL scaling spec (exit $code)"
  echo "$out" | sed 's/^/    /'
  fail=1
fi

write_spec unknown-category "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Category
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
  special_ad_categories: [CREDIT_CARDS]
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "unknown special category" unknown-category "Unknown special_ad_categories"

write_spec housing-age "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Housing
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
  special_ad_categories: [HOUSING]
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
  targeting:
    geo_locations:
      countries: [US]
    age_min: 25
    age_max: 45
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "housing age restriction" housing-age "ages 18 through 65+"

write_spec housing-radius "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: HousingRadius
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
  special_ad_categories: [HOUSING]
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
  cities:
    - key: "2420379"
      radius: 10
      distance_unit: mile
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "housing radius too small" housing-radius "special-ad-category minimum"

# Start with a complete spec so only the geo checks can block validate_only.
ready=$(<"$BASE/campaigns/ready/campaign.yaml")
geo='  targeting:
    geo_locations:
      countries: [DE]
      cities:
        - key: "12345"
          radius: 15
          distance_unit: kilometer'
eu="${ready/  countries: \[US\]/$geo}"
write_spec nested-eu "$eu"
expect_fail "nested Germany requires both DSA fields" nested-eu "dsa_beneficiary and adset.dsa_payor"
write_spec mixed-eu "${ready/adset:/adset:
$geo}"
expect_fail "top-level US cannot hide nested Germany" mixed-eu "DSA"

housing="${eu/campaign:/campaign:
  special_ad_categories: [HOUSING]}"
housing="${housing/adset:/adset:
  dsa_beneficiary: Example
  dsa_payor: Example}"
write_spec nested-housing "$housing"
if "$CHECK" "$CLIENT" nested-housing && grep -q 'validate_only' "$FAKE/uv.log"; then
  echo "PASS nested Germany allows a 15 km housing radius"
else
  echo "FAIL nested Germany should allow a 15 km housing radius"
  fail=1
fi
write_spec nested-small "${housing/radius: 15/radius: 14}"
expect_fail "nested Germany rejects a 14 km housing radius" nested-small "special-ad-category minimum"
write_spec mixed-housing "${housing/adset:/adset:
  countries: [US]}"
expect_fail "mixed US and Germany keep the higher floor" mixed-housing "special-ad-category minimum"

write_spec city-ready "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: City
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
  special_ad_categories: [NONE]
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
  cities:
    - key: "2420379"
      radius: 15
      distance_unit: mile
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    body: |
      City copy.
    title: City
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
: > "$FAKE/uv.log"
set +e
out="$("$CHECK" "$CLIENT" city-ready 2>&1)"
code=$?
set -e
if [[ "$code" -eq 0 ]] && grep -q 'Nothing was created' <<< "$out"; then
  echo "PASS city targeting passes the check"
else
  echo "FAIL city targeting (exit $code)"
  echo "$out" | sed 's/^/    /'
  fail=1
fi

write_spec app-missing "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: App
  objective: OUTCOME_APP_PROMOTION
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: APP_INSTALLS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: DOWNLOAD
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "app promotion needs a promoted object" app-missing "promoted_object"

write_spec politics "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Politics
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
  special_ad_categories: [ISSUES_ELECTIONS_POLITICS]
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "politics category is refused" politics "special_ad_category_country"

cat > "$BASE/goals.yaml" << 'EOF'
mode: marketplace
success:
  name: Cost per completed transaction
  action_type: purchase
  target_cost: 25
EOF
write_spec marketplace-no-side "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Market
  objective: OUTCOME_SALES
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: OFFSITE_CONVERSIONS
  billing_event: IMPRESSIONS
  countries: [US]
  pixel_id: "123456789012345"
  custom_event_type: PURCHASE
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: SHOP_NOW
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
    conversion_domain: example.com
EOF
)"
expect_fail "marketplace needs a side" marketplace-no-side "campaign.side"

cat > "$BASE/goals.yaml" << 'EOF'
mode: saas
success:
  name: Cost per landing page view
  action_type: landing_page_view
  target_cost: 2.50
EOF
expect_fail "unknown goals mode" ready "not dtc, b2b, or marketplace"
rm -f "$BASE/goals.yaml"

write_spec sandbox-too-few "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: SandboxFew
  role: sandbox
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  persona: founder
  angle: speed
  offer: trial
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/ok.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
expect_fail "sandbox needs 3 to 5 ads" sandbox-too-few "3 to 5 ads"

write_spec ungrouped-sizes "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Sizes
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed
    image: images/offer_4x5.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Feed
EOF
)"
cp "$BASE/images/ok.png" "$BASE/campaigns/ungrouped-sizes/images/offer_1x1.png"
cp "$BASE/images/feed.png" "$BASE/campaigns/ungrouped-sizes/images/offer_4x5.png"
cp "$BASE/images/story.png" "$BASE/campaigns/ungrouped-sizes/images/offer_9x16.png"
expect_fail "size variants must be one ad" ungrouped-sizes "size variants of the same ad"

write_spec grouped-no-ig "$(cat << 'EOF'
ad_account_id: act_123
campaign:
  name: Grouped
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Offer
    images:
      square: images/offer_1x1.png
      feed: images/offer_4x5.png
      story: images/offer_9x16.png
    page_id: "123456789012345"
    cta: LEARN_MORE
    body: |
      Grouped copy.
    title: Grouped
    link_url: https://example.com/landing
landing:
  url: https://example.com/landing
  mobile_load_ms: 1800
  message_match: true
ads:
  - name: Ad
    creative_ref: Offer
EOF
)"
cp "$BASE/images/ok.png" "$BASE/campaigns/grouped-no-ig/images/offer_1x1.png"
cp "$BASE/images/feed.png" "$BASE/campaigns/grouped-no-ig/images/offer_4x5.png"
cp "$BASE/images/story.png" "$BASE/campaigns/grouped-no-ig/images/offer_9x16.png"
expect_fail "grouped creative needs Instagram" grouped-no-ig "META_INSTAGRAM_USER_ID"

cat > "$BASE/.env" << 'EOF'
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=/tmp
META_MAX_DAILY_BUDGET_CENTS=10000
META_MAX_LIFETIME_BUDGET_CENTS=300000
META_PAGE_ID=
META_INSTAGRAM_USER_ID=17841400000000000
EOF
: > "$FAKE/uv.log"
set +e
out="$("$CHECK" "$CLIENT" grouped-no-ig 2>&1)"
code=$?
set -e
if [[ "$code" -eq 0 ]] && grep -q 'Nothing was created' <<< "$out"; then
  echo "PASS grouped creative passes with an Instagram id"
else
  echo "FAIL grouped creative (exit $code)"
  echo "$out" | sed 's/^/    /'
  fail=1
fi
write_env

cat > "$BASE/goals.yaml" << 'EOF'
mode: dtc
optimization:
  name: Purchase
  action_type: purchase
success:
  name: Cost per purchase
  action_type: purchase
  target_cost: 50
EOF
expect_fail "purchase goals need a sales campaign" ready "OUTCOME_SALES"
rm -f "$BASE/goals.yaml"

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL TESTS PASSED"
else
  echo "SOME TESTS FAILED"
  exit 1
fi
