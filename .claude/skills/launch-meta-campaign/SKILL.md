---
name: launch-meta-campaign
description: Launch a Meta Ads campaign from campaign.yaml — walks the CLI chain with per-write user confirmation, all objects PAUSED
---

# Launch Meta Campaign Skill

Reads `clients/<client>/campaigns/<slug>/campaign.yaml` and walks the CLI chain: campaign → adset → creatives → ads. Captures IDs in `state.json`. Every write requires explicit user confirmation. Everything is created **PAUSED**.

Agents never start or pause a campaign. They may recommend it. Starting happens in Ads Manager. Pausing is `scripts/pause-campaign.sh`, which only a person can run from their own terminal.

## Inputs

- **Client** (required) — folder under `clients/` (e.g. `acme-co`)
- **Slug** (required) — kebab-case folder under `campaigns/` (e.g. `summer-sale-jul26`)

If `campaign.yaml` is missing, tell the user to run `/scaffold-meta-campaign <client> <slug>` first.

## Reference docs

- Safety: `SAFETY.md`
- Schema: `docs/04-campaign-spec-schema.md`
- Log schema: `docs/05-launch-log-schema.md`
- Invocation rules: `.claude/rules/meta-ads.md`
- Manual workflow: `docs/01-campaign-setup-guide.md`

## Paths

```bash
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
CLIENT="<client>"
SLUG="<slug>"
CAMPAIGN_DIR="$REPO_ROOT/clients/$CLIENT/campaigns/$SLUG"
META="$REPO_ROOT/bin/meta"
CHECK="$REPO_ROOT/bin/check"
META_ID="$REPO_ROOT/bin/meta-id"
LOG="$CAMPAIGN_DIR/launch.log"
STATE="$CAMPAIGN_DIR/state.json"
```

## Execution policy

- **Reads run freely** — validation, dimension checks, auth, dataset lookups
- **Writes require per-step confirmation** — show exact command, wait for "go" or "yes"
- **All creates pass `--status PAUSED`** — `bin/meta` refuses a create that does not
- **Never start or pause** — do not pass `--status ACTIVE`. Do not run `scripts/pause-campaign.sh`. Recommend either action and let the person do it
- **Never `--force`**, never delete
- **Save state after each success** — partial failures must be resumable
- **Log every action** to `launch.log` per `docs/05-launch-log-schema.md`
- **Redact tokens** in logged commands

## Steps

### 1. Preflight

Run the check before the first write. It creates nothing. If it prints any problem, stop. Do not continue to auth, and do not run a create.

```bash
"$CHECK" "$CLIENT" "$SLUG"
```

A non-zero exit means stop. Show the person the lines it printed.

If `state.json` already has ids, still run the check. It skips Meta's validate-only call once a campaign id is saved, and the local rules still have to pass. Skip any step that already has an id.

### 2. Sanity checks (read-only, no confirmation)

```bash
$META $CLIENT auth status
$META $CLIENT -o json --no-input ads --ad-account-id <ad_account_id> campaign list | head -c 200
```

When `pixel_id` is set, also run:

```bash
$META $CLIENT -o json --no-input ads dataset get <pixel_id>
```

Stop if any read fails.

### 3. Show launch plan

Present a summary table (campaign, adset, creatives, ads, account, pixel, page). Ask: "Ready to launch? I'll confirm each write individually. Everything stays paused. You start it in Ads Manager."

On user confirmation, append `launch_start` to `launch.log`.

### 4. Walk the CLI chain

For each step: build command → show user → wait for "go" → log `step_attempt` → run → log `step_success` or `step_fail` → update `state.json`.

**Read the new id with `bin/meta-id`.** Do not parse `.[0].id` by hand. If `bin/meta-id` exits non-zero, the step failed. Do not write an empty id into `state.json`.

```bash
output="$($META $CLIENT -o json --no-input ads --ad-account-id <ad_account_id> campaign create ...)"
object_id="$(printf '%s\n' "$output" | "$META_ID")"
```

#### 4a — Campaign

```bash
$META $CLIENT -o json --no-input ads --ad-account-id <ad_account_id> campaign create \
  --name "<campaign.name>" \
  --objective <campaign.objective> \
  --daily-budget <campaign.daily_budget_cents> \
  --status PAUSED
```

Use `--lifetime-budget` instead of `--daily-budget` when the spec sets `lifetime_budget_cents`. Omit `--bid-strategy`. On a budgeted campaign the CLI defaults it to `LOWEST_COST_WITHOUT_CAP`. Do not POST `bid_strategy` to Graph.

Save `state.campaign.id` from `bin/meta-id`.

#### 4b — Ad set

```bash
$META $CLIENT -o json --no-input ads --ad-account-id <ad_account_id> adset create \
  --campaign-id <CAMPAIGN_ID> \
  --name "<adset.name>" \
  --optimization-goal <adset.optimization_goal> \
  --billing-event <adset.billing_event> \
  --targeting-countries <comma-separated countries> \
  --status PAUSED
```

Add these only when the spec sets them:

- `--pixel-id` and `--custom-event-type` for `OFFSITE_CONVERSIONS` (uppercase, e.g. `PURCHASE`)
- `--dsa-beneficiary` and `--dsa-payor` for EU/EEA delivery

Do not put a budget on the ad set. The campaign already has one (CBO). Save `state.adset.id`.

#### 4c — Creatives (loop)

Pass tracking params with `--url-tags`. Leave `link_url` unchanged. Do NOT URL-encode `{{...}}` macros.

```
utm_source=facebook&utm_medium=paid&utm_campaign={{campaign.name}}&utm_term={{adset.name}}&utm_content={{ad.name}}
```

```bash
$META $CLIENT -o json --no-input ads --ad-account-id <ad_account_id> creative create \
  --name "<creative.name>" \
  --page-id <creative.page_id> \
  --image "<ABSOLUTE_PATH_TO_CAMPAIGN_DIR>/<creative.image>" \
  --body "<creative.body>" \
  --title "<creative.title>" \
  --link-url "<creative.link_url>" \
  --url-tags "<utm params above>" \
  --call-to-action <creative.cta> \
  --status PAUSED
```

Use `--video` instead of `--image` for video creatives. Add `--description` only if set in spec. `page_id` may come from `META_PAGE_ID` when the spec leaves it blank and `bin/check` passed.

Build name→id map for ads step.

#### 4d — Ads (loop)

```bash
$META $CLIENT -o json --no-input ads --ad-account-id <ad_account_id> ad create \
  --adset-id <ADSET_ID> \
  --name "<ad.name>" \
  --creative-id <CREATIVE_ID> \
  --status PAUSED
```

Add `--conversion-domain <hostname>` when `ads[].conversion_domain` is set. It is required for `OUTCOME_SALES` and `OFFSITE_CONVERSIONS`. Hostname only (`example.com`).

New ads may show `effective_status: IN_PROCESS` — normal; `status` is `PAUSED`.

### 5. Final report

Set `state.completed_at`. Append `launch_complete` to `launch.log`. Show:

- All object IDs
- Ads Manager link: `https://business.facebook.com/adsmanager/manage/campaigns?act=<id without act_>&selected_campaign_ids=<campaign_id>`
- Reminder: **everything is PAUSED**. You start it in Ads Manager. An agent cannot start it, and cannot pause it.

## Resume behaviour

If `state.json` has partial data, reuse existing IDs and skip completed steps. Run `bin/check` again before any new write. To force a fresh run, the user deletes `state.json`.

## Don'ts

- No `--status ACTIVE`, and no create without `--status PAUSED`
- No `scripts/pause-campaign.sh`
- No silent retries
- No writes after `bin/check` fails
- No auto-activation, in Ads Manager or anywhere else
