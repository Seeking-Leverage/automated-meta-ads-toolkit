#!/usr/bin/env bash
# Pull insights and write a readout for every launched campaign of one client.
#
# A campaign counts as launched when state.json has a campaign id.
# Each readout is saved at insights/<YYYY-MM-DD>/readout.md.
#
# Usage:
#   week.sh <client> [YYYY-MM-DD]

set -euo pipefail

CLIENT="${1:-}"
LABEL="${2:-$(date -u +%Y-%m-%d)}"

if [[ -z "$CLIENT" || "$CLIENT" == -* || "${3:-}" != "" ]]; then
  echo "usage: $(basename "$0") <client> [YYYY-MM-DD]" >&2
  echo "example: $(basename "$0") acme-co" >&2
  exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HARNESS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source-path=SCRIPTDIR
# shellcheck source=../bin/lib/client-env.sh
source "$HARNESS_DIR/bin/lib/client-env.sh"

validate_client_name "$CLIENT" || exit 2

if ! [[ "$LABEL" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
  echo "error: week label must be YYYY-MM-DD. It names the snapshot folder." >&2
  exit 2
fi
python3 -c 'import datetime, sys; datetime.date.fromisoformat(sys.argv[1])' "$LABEL" \
  || { echo "error: week label is not a real date." >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "error: jq required" >&2; exit 1; }

CAMPAIGNS="$HARNESS_DIR/clients/$CLIENT/campaigns"
if [[ ! -d "$CAMPAIGNS" ]]; then
  echo "No campaigns folder for $CLIENT." >&2
  exit 1
fi

echo "Client: $CLIENT | Week: $LABEL"
echo ""

launched=0
failures=0
shopt -s nullglob
slugs=()
for dir in "$CAMPAIGNS"/*/; do
  slugs+=("$(basename "$dir")")
done
if [[ ${#slugs[@]} -eq 0 ]]; then
  echo "No campaign folders for $CLIENT." >&2
  exit 1
fi
mapfile -t slugs_sorted < <(printf '%s\n' "${slugs[@]}" | sort)

for slug in "${slugs_sorted[@]}"; do
  state="$CAMPAIGNS/$slug/state.json"
  if [[ ! -f "$state" ]]; then
    echo "Skipping $slug: no state.json yet."
    echo ""
    continue
  fi
  campaign_id="$(jq -r '.campaign.id // empty' "$state")"
  if [[ -z "$campaign_id" || "$campaign_id" == "null" ]]; then
    echo "Skipping $slug: no campaign id in state.json."
    echo ""
    continue
  fi
  launched=$((launched + 1))
  echo "=== $slug ==="
  if ! "$HARNESS_DIR/scripts/pull-insights.sh" "$CLIENT" "$slug" "$LABEL"; then
    echo "Pull failed for $slug." >&2
    failures=$((failures + 1))
  fi
  if ! "$HARNESS_DIR/bin/report" "$CLIENT" "$slug" "$LABEL"; then
    echo "Report failed for $slug." >&2
    failures=$((failures + 1))
  fi
  echo ""
done

if [[ "$launched" -eq 0 ]]; then
  echo "No launched campaigns for $CLIENT. A campaign counts once state.json has a campaign id." >&2
  exit 1
fi
if [[ "$failures" -ne 0 ]]; then
  echo "Week finished with $failures failure(s)." >&2
  exit 1
fi
echo "Week saved for $launched campaign(s)."
