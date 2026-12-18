#!/usr/bin/env bash
# Graph, validate, and insights checks. Pause must be a person at a terminal.
# A fake uv and curl sit first on PATH, so nothing reaches Meta.
# A fake uv and curl sit first on PATH, so nothing reaches Meta.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
CLIENT="harnessfix"
ROOT="$REPO/clients/$CLIENT"
FAKE="$(mktemp -d)"
LOG="$FAKE/calls.log"
CURL_LOG="$FAKE/curl.log"
fail=0

cleanup() {
  rm -rf "$ROOT" "$FAKE"
}
trap cleanup EXIT

mkdir -p "$FAKE"
REAL_UV="$(command -v uv || true)"
CLI_DIR="$FAKE/cli"
mkdir -p "$CLI_DIR/.venv/lib/python3.12/site-packages/meta_ads-1.1.0.dist-info"
printf 'Version: 1.1.0\nName: meta-ads\n' > "$CLI_DIR/.venv/lib/python3.12/site-packages/meta_ads-1.1.0.dist-info/METADATA"

cat > "$FAKE/uv" << EOF
#!/bin/bash
# Spec checks call uv only to fetch PyYAML. Everything else stays fake.
if [[ "\$1" == "run" && "\$2" == "--no-project" ]]; then
  exec ${REAL_UV:-uv} "\$@"
fi
echo "\$*" >> "$LOG"
if [[ "\$*" == *insights* ]]; then
  echo "warning: preamble"
  echo '[{"spend":"1"}]'
  exit 0
fi
if [[ "\$*" == *a-fail* && "\$*" == *PAUSED* ]]; then
  echo "boom" >&2
  exit 1
fi
echo "UV_CALLED: \$*"
exit 0
EOF
cat > "$FAKE/curl" << EOF
#!/bin/bash
{
  echo "ARGV:\$*"
  prev=""
  for a in "\$@"; do
    if [[ "\$prev" == "--config" && -f "\$a" ]]; then
      echo "CONFIG:"
      cat "\$a"
    fi
    prev="\$a"
  done
} >> "$CURL_LOG"
exit 0
EOF
chmod +x "$FAKE/uv" "$FAKE/curl"
export PATH="$FAKE:$PATH"

mkdir -p "$ROOT/campaigns/sample/images" "$ROOT/campaigns/bad-event" "$ROOT/campaigns/tiny/images"
cat > "$ROOT/.env" << EOF
META_ADS_ACCESS_TOKEN=test-token
META_ADS_ACCOUNT_ID=act_123
META_ADS_CLI_PROJECT=$CLI_DIR
META_MAX_DAILY_BUDGET_CENTS=10000
META_MAX_LIFETIME_BUDGET_CENTS=300000
EOF

cat > "$ROOT/campaigns/sample/state.json" << 'EOF'
{
  "ad_account_id": "act_123",
  "campaign": {"id": "c1", "name": "Camp"},
  "adset": {"id": "s1", "name": "Set"},
  "ads": [
    {"id": "a1", "name": "Ad One"},
    {"id": "a-fail", "name": "Ad Fail"},
    {"id": "a3", "name": "Ad Three"}
  ]
}
EOF

python3 - << PY
import struct, zlib
from pathlib import Path
def png(w, h, path):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + b"\x00\x00\x00" * w for _ in range(h))
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    Path(path).write_bytes(data)
png(1080, 1080, "$ROOT/campaigns/sample/images/feed.png")
png(10, 10, "$ROOT/campaigns/tiny/images/feed.png")
PY

cat > "$ROOT/campaigns/sample/campaign.yaml" << 'EOF'
ad_account_id: act_123
campaign:
  name: Test
  objective: outcome_traffic
  daily_budget_cents: 5000
adset:
  name: Set
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
creatives:
  - name: Feed_V1
    image: images/feed.png
    page_id: "123"
    body: Hello
    title: Headline
    link_url: https://example.com/landing
    cta: learn_more
ads:
  - name: Ad_V1
    creative_ref: Feed_V1
EOF

cp "$ROOT/campaigns/sample/campaign.yaml" "$ROOT/campaigns/tiny/campaign.yaml"
mkdir -p "$ROOT/campaigns/bad-event/images"
cp "$ROOT/campaigns/sample/images/feed.png" "$ROOT/campaigns/bad-event/images/feed.png"
python3 - << PY
from pathlib import Path
p = Path("$ROOT/campaigns/bad-event/campaign.yaml")
text = Path("$ROOT/campaigns/sample/campaign.yaml").read_text()
text = text.replace("countries: [US]\n", "countries: [US]\n  custom_event_type: purchase\n")
p.write_text(text)
PY

check() {
  local name="$1" expect="$2"
  shift 2
  set +e
  out="$("$@" 2>&1)"
  code=$?
  set -e
  if [[ "$code" -eq "$expect" ]]; then
    echo "PASS $name (exit $code)"
  else
    echo "FAIL $name (expected $expect, got $code)"
    echo "$out" | sed 's/^/    /'
    fail=1
  fi
}

set +e
out="$("$REPO/scripts/pause-campaign.sh" harnessfix sample </dev/null 2>&1)"
code=$?
set -e
if [[ "$code" -eq 3 ]] && grep -q "person" <<< "$out" && [[ ! -s "$LOG" ]]; then
  echo "PASS non-interactive pause is refused"
else
  echo "FAIL non-interactive pause (exit $code)"
  echo "$out"
  cat "$LOG" 2>/dev/null || true
  fail=1
fi

: > "$CURL_LOG"
check "graph refuses budget" 3 "$REPO/scripts/graph.sh" harnessfix POST 120249 daily_budget=5000
if [[ ! -s "$CURL_LOG" ]]; then
  echo "PASS graph budget refusal does not call curl"
else
  echo "FAIL graph called curl for a budget field"
  cat "$CURL_LOG"
  fail=1
fi

check "graph post keeps token off argv" 0 "$REPO/scripts/graph.sh" harnessfix POST 120249 bid_strategy=LOWEST_COST_WITHOUT_CAP
if grep -q 'ARGV:' "$CURL_LOG" && ! grep -q 'test-token' <(grep '^ARGV:' "$CURL_LOG") && grep -q 'Authorization: Bearer test-token' "$CURL_LOG"; then
  echo "PASS graph token is in the curl config, not argv"
else
  echo "FAIL graph token handling"
  cat "$CURL_LOG"
  fail=1
fi

check "validate sample" 0 "$REPO/scripts/validate-campaign.sh" harnessfix sample
check "validate rejects purchase on traffic" 1 "$REPO/scripts/validate-campaign.sh" harnessfix bad-event
check "validate rejects tiny image" 1 "$REPO/scripts/validate-campaign.sh" harnessfix tiny
check "validate rejects traversal" 2 "$REPO/scripts/validate-campaign.sh" "../x" sample

check "insights rejects path label" 2 "$REPO/scripts/pull-insights.sh" harnessfix sample "../evil"
check "insights rejects impossible date" 2 "$REPO/scripts/pull-insights.sh" harnessfix sample 2026-02-31
: > "$LOG"
check "insights snapshot" 0 "$REPO/scripts/pull-insights.sh" harnessfix sample 2026-07-02
SNAP="$ROOT/campaigns/sample/insights/2026-07-02"
if python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$SNAP/lifetime-summary.json" \
  && grep -q '"spend": "1"' "$SNAP/lifetime-summary.json" \
  && [[ -f "$SNAP/manifest.json" ]] \
  && [[ -f "$SNAP/per-ad/Ad_One-last-7d.json" ]] \
  && [[ -f "$SNAP/recent-7d-summary.json" ]] \
  && [[ -f "$SNAP/prior-7d-summary.json" ]] \
  && [[ -f "$SNAP/decision-summary.json" ]] \
  && [[ -f "$SNAP/lag-72h-summary.json" ]] \
  && [[ -f "$SNAP/per-ad/Ad_One-recent-7d.json" ]] \
  && [[ -f "$SNAP/per-ad/Ad_One-decision.json" ]] \
  && grep -q -- '--since 2026-06-25' "$LOG" \
  && grep -q -- '--until 2026-06-24' "$LOG" \
  && grep -q -- '--since 2010-01-01 --until 2026-06-28' "$LOG" \
  && grep -q -- '--since 2026-06-29 --until 2026-07-01' "$LOG"; then
  echo "PASS insights JSON ignores the warning preamble"
else
  echo "FAIL insights output"
  find "$SNAP" -type f -print 2>/dev/null || true
  fail=1
fi

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL HARNESS TESTS PASSED"
else
  echo "SOME HARNESS TESTS FAILED"
  exit 1
fi
