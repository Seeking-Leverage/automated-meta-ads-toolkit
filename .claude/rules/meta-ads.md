# Meta Ads CLI Rules

Per-invocation rules for agents working with this toolkit. Read this every time you touch Meta Ads.

## Setup (one-time, human-run)

See [docs/getting-started.md](../../docs/getting-started.md) for the full walkthrough. Summary:

1. Install `uv` and the Meta Ads CLI at `~/meta-ads-cli` (or custom path via `META_ADS_CLI_PROJECT`)
2. Clone this repo, add `bin/` to PATH
3. Create a system user in Business Manager with `ads_management` + `ads_read` scopes
4. Assign ad account, Facebook Page, and Pixel to the system user
5. Copy `clients/example-client` → `clients/<client>`, fill in `.env`
6. Verify: `meta <client> auth status`

Credentials live in `clients/<client>/.env` — never in the repo root, never in shell history.

## How to invoke the CLI

Use the repo wrapper from the repo root:

```bash
meta <client> -o json --no-input ads --ad-account-id act_XXX campaign list
```

The wrapper loads `clients/<client>/.env`, exports `ACCESS_TOKEN` and `AD_ACCOUNT_ID`, and execs `uv run meta` from the CLI project directory.

### Flag positions

- `-o json` and `--no-input` are **top-level** — before the subcommand
- `--ad-account-id` is on the **`ads` group**

```bash
# Correct
meta acme-co -o json --no-input ads --ad-account-id act_XXX campaign create --name "..." ...

# Wrong
meta acme-co ads campaign create -o json ...
meta acme-co --ad-account-id act_XXX ads campaign list
```

## Agent invocation rules

- **Reads** (list, get, insights, validate, `bin/report`, `scripts/doctor.sh`): run freely
- **Launch** is one yes, then `scripts/launch-campaign.sh --confirm <client> <slug>`. The script runs `bin/check` and creates every missing object paused. Do not build that chain by hand.
- **Other writes** (update): show the exact command, wait for explicit user "go" or "yes", then run.
- **Run `bin/check <client> <slug>` before a write the launch script is not doing.** If it fails, stop. It creates nothing.
- **All creates pass `--status PAUSED`.** `bin/meta` refuses a create that does not.
- **Agents never start or pause a campaign.** They may recommend it. Do not pass `--status ACTIVE`. Do not run `scripts/pause-campaign.sh`. The person starts a campaign in Ads Manager, and pauses it from their own terminal or in Ads Manager.
- **Never use `--force`**
- **Never delete**
- **After every write**, show the returned JSON to the user
- **Read new ids with `bin/meta-id`** — do not parse `.[0].id` by hand
- **Redact tokens** in logs — `access_token=***REDACTED***`

## Campaign paths

```
clients/<client>/campaigns/<slug>/campaign.yaml   ← spec
clients/<client>/campaigns/<slug>/state.json      ← IDs (resumable)
clients/<client>/campaigns/<slug>/launch.log      ← launch events (JSONL)
```

Creative asset paths in CLI commands must be **absolute** (the CLI runs from `~/meta-ads-cli`, not the repo root):

```bash
--image "/full/path/to/repo/clients/<client>/campaigns/<slug>/images/feed-v1.jpg"
```

## Asset ID discovery

System user tokens often lack `business_management`, so `me/accounts` is empty.

What works:

- Pages: `meta <client> -o json --no-input ads page list`
- If page list fails: `curl "https://graph.facebook.com/v26.0/<sys_user_id>/assigned_pages?access_token=$TOKEN&fields=id,name"`
- Pixel by ID: `meta <client> -o json --no-input ads dataset get <pixel_id>`
- Ad accounts: `meta <client> -o json --no-input ads adaccount list`

## Graph API fallbacks

When the CLI lacks a flag, use `curl` against the Graph version in `bin/lib/graph-version.sh` (currently v26.0) and log as `out_of_band_patch` in `launch.log`. See [docs/HARNESS.md](../../docs/HARNESS.md) for the gap table. Do not call any other version.

## What NOT to do

- Don't invent CLI commands (`campaign launch`, `insights pull` do not exist)
- Don't use lowercase enums (`outcome_sales`, `learn_more`, `purchase`). The CLI choices are `OUTCOME_SALES`, `LEARN_MORE`, `PURCHASE`. `./bin/migrate-specs --write` uppercases old specs.
- Don't start or pause campaigns. Recommend it. The person does it.
- Don't share access tokens between team members

## Decision rules

These are recommendations. An agent may write them down. It may not pause, start, or change a budget on its own.

- Judge a test ad set after it spends **3x target CPA**. Ignore the most recent **72 hours**.
- **3+ conversions:** keep it and promote the Post ID to Scaling.
- **2 conversions:** yellow. Let it spend 1x target CPA more, then decide.
- **0 or 1 conversions:** cut. A person pauses it.
- Never pause the highest-spend ad just because a low-spend ad shows a better CPA or ROAS. That is the breakdown effect.
- Never pause on frequency alone. Fatigue is cost per result climbing toward **2x baseline**, checked with first-time impression ratio.
- Never edit a working winner in place. Add the new creative beside it.
- Scale budget by at most **+20% every 1 to 3 days**. Prefer a new concept over a budget jump.
- Judge the business on blended MER, blended CAC, and incrementality. Platform ROAS is not the success metric.
- B2B and lead gen: judge cost per qualified lead and closed-won deals, not raw form fills.
- Marketplace: keep supply and demand in separate campaigns. Judge completed transactions, contribution after take rate, fill rate, and density per market. Platform ROAS is not the success metric.
- Keep the optimization metric separate from the success metric.

The weekly loop is in [docs/03-performance-analysis.md](../../docs/03-performance-analysis.md). The metric pairs are in [docs/benchmarks-and-diagnostics.md](../../docs/benchmarks-and-diagnostics.md).