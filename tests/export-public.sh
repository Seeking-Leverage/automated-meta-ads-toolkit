#!/usr/bin/env bash
# The public export has one commit, no client data, and fails closed on the denylist.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
TOOL="$REPO/bin/export-public"
WORK="$(mktemp -d)"
fail=0
trap 'rm -rf "$WORK"' EXIT

OUT="$WORK/public"
set +e
report="$("$TOOL" "$OUT" 2>&1)"
code=$?
set -e
if [[ "$code" -eq 0 ]] \
  && [[ "$(git -C "$OUT" rev-list --count HEAD)" -eq 1 ]] \
  && [[ -z "$(git -C "$OUT" remote)" ]] \
  && [[ ! -d "$OUT/clients/hitmkr" && ! -d "$OUT/clients/accounts" ]] \
  && [[ -f "$OUT/clients/example-client/campaigns/example-traffic-jul26/campaign.yaml" ]] \
  && [[ -z "$(find "$OUT" -name '.env' -o -name 'state.json' -o -name '*.log' -print)" ]] \
  && grep -q 'Scan: clean' <<< "$report" \
  && grep -q '1\. Create a new public repository' <<< "$report" \
  && grep -q '2\. Turn on secret scanning and push protection' <<< "$report" \
  && grep -q '3\. Push this folder' <<< "$report"; then
  echo "PASS export has one commit and a clean scan"
else
  echo "FAIL export (exit $code)"
  printf '%s\n' "$report"
  fail=1
fi

# A denylist name inside a tracked file stops the export. The name is built
# here so this script does not have to contain a second copy of it as a secret.
name="secret$(printf '%s' client)"
mini="$WORK/mini"
mkdir -p "$mini/bin" "$mini/docs"
cp "$TOOL" "$mini/bin/export-public"
chmod +x "$mini/bin/export-public"
printf 'Notes about %s.\n' "$name" > "$mini/docs/note.md"
printf '%s\n' "$name" > "$mini/.export-denylist"
git -C "$mini" init -b main >/dev/null
git -C "$mini" add bin/export-public docs/note.md
git -C "$mini" -c user.name="Test" -c user.email="test@localhost" commit -m "fixture" >/dev/null

bad="$WORK/bad-public"
set +e
bad_report="$("$mini/bin/export-public" "$bad" 2>&1)"
bad_code=$?
set -e
if [[ "$bad_code" -ne 0 ]] \
  && grep -q 'docs/note.md:1: client name s\*\*\*' <<< "$bad_report" \
  && ! grep -q "$name" <<< "$bad_report" \
  && [[ ! -d "$bad/.git" ]]; then
  echo "PASS denylist match fails and masks the name"
else
  echo "FAIL denylist export (exit $bad_code)"
  printf '%s\n' "$bad_report"
  fail=1
fi

echo
if [[ "$fail" -eq 0 ]]; then
  echo "ALL TESTS PASSED"
else
  echo "SOME TESTS FAILED"
  exit 1
fi
