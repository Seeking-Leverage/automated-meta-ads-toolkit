---
name: launch-meta-campaign
description: Launch a Meta Ads campaign from campaign.yaml. Show the plan, wait for one yes, then run scripts/launch-campaign.sh --confirm. Every object stays PAUSED.
---

# Launch Meta Campaign Skill

Reads `clients/<client>/campaigns/<slug>/campaign.yaml`, shows the plan, and on one yes runs `scripts/launch-campaign.sh --confirm`. The script creates the campaign, one ad set, the creatives, and the ads. It resumes from `state.json`. Everything stays **PAUSED**.

Agents never start or pause a campaign. They may recommend it. Starting happens in Ads Manager. Pausing is `scripts/pause-campaign.sh`, which only a person can run from their own terminal.

Do not build the create commands yourself. The script owns the chain.

## Inputs

- **Client** (required) — folder under `clients/` (e.g. `acme-co`)
- **Slug** (required) — kebab-case folder under `campaigns/` (e.g. `summer-sale-jul26`)

If `campaign.yaml` is missing, tell the user to run `/scaffold-meta-campaign <client> <slug>` first.

## Reference docs

- Safety: `SAFETY.md`
- Schema: `docs/04-campaign-spec-schema.md`
- Log schema: `docs/05-launch-log-schema.md`
- Invocation rules: `.claude/rules/meta-ads.md`

## Paths

```bash
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
CLIENT="<client>"
SLUG="<slug>"
CAMPAIGN_DIR="$REPO_ROOT/clients/$CLIENT/campaigns/$SLUG"
```

## Steps

### 1. Read the spec

Read `campaign.yaml` and `state.json` if it exists. Note the campaign name, objective, budget in dollars (the spec stores cents), countries, and each creative and ad name.

### 2. Show the plan and wait

Show that summary. Ask once: "Ready to launch? One confirmation creates every missing object, all paused. You start it in Ads Manager."

Stop until the person says yes. Do not run a create before that.

### 3. Run the launch script

```bash
"$REPO_ROOT/scripts/launch-campaign.sh" --confirm "$CLIENT" "$SLUG"
```

The script runs `bin/check` first and creates nothing if the check fails. It then creates only the objects that do not already have an id. A second run continues a partial launch. To start over, the person deletes `state.json`.

A dry run, which prints the commands and does not call Meta:

```bash
"$REPO_ROOT/scripts/launch-campaign.sh" --dry-run "$CLIENT" "$SLUG"
```

### 4. Report the ids

Read `state.json`. Show the ids and the Ads Manager link the script printed. Remind the person that **everything is PAUSED**. They start it in Ads Manager. An agent cannot start it and cannot pause it.

## What the script sends

These are the rules the script already follows. Do not reimplement them.

- Every create includes `--status PAUSED`. There is no `--status ACTIVE`.
- Budget is on the campaign. The ad set does not get a budget. `--bid-strategy` is omitted.
- Ad set create uses `--campaign-id`. Ad create uses `--adset-id`.
- New ids come from `bin/meta-id`.
- Image and video paths are absolute.
- A creative with `images.square`, `images.feed`, and `images.story` is uploaded, then created with `--asset-feed-spec` and `--instagram-user-id`. One ad carries all three sizes.
- A creative with `post_id` is created with `--object-story-id`, so the existing post keeps its social proof.
- UTM params are `--url-tags`, not part of `link_url`, and `{{...}}` macros are not encoded:

```
utm_source=facebook&utm_medium=paid&utm_campaign={{campaign.name}}&utm_term={{adset.name}}&utm_content={{ad.name}}
```

- `--pixel-id` and `--custom-event-type` only for `OFFSITE_CONVERSIONS`.
- `--dsa-beneficiary` and `--dsa-payor` when the spec sets them.
- `--conversion-domain` on the ad when the spec sets it. Hostname only.
- `page_id` may come from `META_PAGE_ID` when the creative leaves it blank.
- `launch.log` is append-only JSONL. Tokens are redacted.

## Don'ts

- No `--status ACTIVE`, and no create without `--status PAUSED`
- No hand-built create chain after the person has said yes
- No `scripts/pause-campaign.sh`
- No writes after `bin/check` fails
- No auto-activation, in Ads Manager or anywhere else
