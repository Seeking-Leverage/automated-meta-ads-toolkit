# Clients

Do not fork this public repo — forks are public. Keep client data in a private clone and pull toolkit updates from `upstream`.

Each folder under `clients/` represents one ad account (or one business you manage). Credentials and campaign data stay inside that folder.

**First time?** See [docs/self-service-setup.md](../docs/self-service-setup.md) for the full clone-to-launch walkthrough.

## Add a new client

```bash
# 1. Copy the example
cp -r clients/example-client clients/your-client-name

# 2. Create the real config (never commit this file)
cp clients/your-client-name/.env.example clients/your-client-name/.env

# 3. Fill in credentials — see .env.example for field descriptions
```

Required in `.env`:

- `META_ADS_ACCESS_TOKEN` — system user token. Use `ads_read` for a reporting-only client. Add `ads_management` only when this client creates or edits campaigns.
- `META_ADS_ACCOUNT_ID` — ad account ID including the `act_` prefix
- `META_MAX_DAILY_BUDGET_CENTS` — highest daily budget or bid `meta` will send, in cents (`10000` = $100)
- `META_MAX_LIFETIME_BUDGET_CENTS` — highest lifetime budget or spend cap `meta` will send, in cents (`300000` = $3,000)

If `--daily-budget`, `--bid-amount`, `--lifetime-budget`, or `--spend-cap` is above that ceiling, or the ceiling line is missing, `meta` stops and does not call Meta. Reads still run. Run commands as `meta <client> ...` or `./bin/meta <client> ...`. `uv run meta` does not apply the ceiling. Creates also need `--status PAUSED`. See [SAFETY.md](../SAFETY.md).

A 1Password value works in place of a plaintext token: `META_ADS_ACCESS_TOKEN=op://Vault/item/field`. The 1Password CLI (`op`) must be installed.

Optional:

- `META_PAGE_ID` — default Facebook Page for creatives
- `META_PIXEL_ID` — default pixel for conversion campaigns
- `META_ADS_CLI_PROJECT` — path to your Meta Ads CLI uv project (default: `~/meta-ads-cli`)

## Run commands

```bash
meta your-client-name auth status
meta your-client-name -o json --no-input ads campaign list
meta your-client-name -o json --no-input ads --ad-account-id act_XXX campaign create \
  --name "My Campaign" --objective OUTCOME_SALES --daily-budget 5000 --status PAUSED
```

Add `bin/` to your PATH, or call `./bin/meta` from the repo root.

## Example campaign

`clients/example-client/campaigns/example-traffic-jul26/` is an unlaunched example with a valid `campaign.yaml`, folder structure, and a README. Copy and customize it when learning the workflow.

## Campaign folders

Each campaign lives at `clients/<client>/campaigns/<slug>/`:

```
campaigns/my-campaign-slug/
├── campaign.yaml      # spec (you write this)
├── state.json         # IDs (written by launch skill)
├── launch.log         # launch events (written by launch skill)
├── images/            # creative assets
├── videos/
└── insights/          # performance snapshots (written by pull-insights script)
```

Use the `scaffold-meta-campaign` skill to create this structure, or copy an existing campaign folder as a template.

## Goals template

`clients/example-client/goals.md` is a template for defining optimization vs success metrics. Copy it when onboarding a client:

```bash
cp clients/example-client/goals.md clients/your-client/goals.md
```

## Rules

- **Never commit `.env` files** — they are gitignored
- **One folder per client** — use clear, consistent names (`acme-co`, not `client1`)
- **Store repeated IDs in `.env`** — page ID, pixel ID, ad account ID
- **Override the CLI path per client** if needed via `META_ADS_CLI_PROJECT`