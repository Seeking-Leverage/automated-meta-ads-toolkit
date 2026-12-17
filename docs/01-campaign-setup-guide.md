# Campaign Setup Guide (Manual CLI)

Manual step-by-step for creating a campaign via the CLI. The usual path is `./scripts/launch-campaign.sh --confirm <client> <slug>`, which stays paused. This page is the same chain, one command at a time. See also the `launch-meta-campaign` skill and [new-campaign-playbook.md](new-campaign-playbook.md).

This produces a fully built campaign (campaign → ad set → creative → ad) in **PAUSED** status.

Before the first create, run `./bin/check your-client <slug>`. If it prints a problem, fix that and run it again. It creates nothing.

Every create below includes `--status PAUSED`. `bin/meta` refuses the command without it. Pipe the output through `bin/meta-id` to print the new id:

```bash
output="$(meta your-client -o json --no-input ads --ad-account-id act_XXXXXXXX campaign create ...)"
campaign_id="$(printf '%s\n' "$output" | bin/meta-id)"
```

## Prerequisites

- Meta Ads CLI installed and working
- System user access token with `ads_management` scope
- Ad account ID (`act_XXXXXXXX`)
- Facebook Page ID (assigned to system user)
- Meta Pixel ID (for conversion campaigns)
- Ad image ≥1080×1080 pixels

## Step 1: Verify access

```bash
meta your-client auth status
meta your-client -o json --no-input ads campaign list
```

Exit code 3 on auth status means the token expired — generate a new one in Business Manager.

## Step 2: Create the campaign

```bash
meta your-client -o json --no-input ads --ad-account-id act_XXXXXXXX campaign create \
  --name "Your Campaign Name" \
  --objective OUTCOME_SALES \
  --daily-budget 5000 \
  --status PAUSED
```

Budget is in cents (5000 = $50/day). `meta` refuses the command when that number is above the client's ceiling, and nothing is sent to Meta. The same ceiling covers `--lifetime-budget`, `--spend-cap`, and `--bid-amount`. See [SAFETY.md](../SAFETY.md). Save the campaign id with `bin/meta-id`.

Omitting `--bid-strategy` on a budgeted campaign defaults to `LOWEST_COST_WITHOUT_CAP`.

Valid objectives: `OUTCOME_SALES`, `OUTCOME_TRAFFIC`, `OUTCOME_AWARENESS`, `OUTCOME_ENGAGEMENT`, `OUTCOME_LEADS`, `OUTCOME_APP_PROMOTION`

## Step 3: Create the ad set

```bash
meta your-client -o json --no-input ads --ad-account-id act_XXXXXXXX \
  adset create \
  --campaign-id CAMPAIGN_ID \
  --name "Your Ad Set Name" \
  --optimization-goal OFFSITE_CONVERSIONS \
  --billing-event IMPRESSIONS \
  --targeting-countries US \
  --pixel-id YOUR_PIXEL_ID \
  --custom-event-type PURCHASE \
  --status PAUSED
```

Do not set an ad set budget here. The campaign already has one. For EU or EEA countries, also pass `--dsa-beneficiary` and `--dsa-payor`.

`optimization_goal` and `custom_event_type` are uppercase (`PURCHASE`, `LEAD`, `START_TRIAL`).

## Step 4: Create the creative

```bash
meta your-client -o json --no-input ads --ad-account-id act_XXXXXXXX \
  creative create \
  --name "Your Creative Name" \
  --page-id YOUR_PAGE_ID \
  --image "/absolute/path/to/repo/clients/your-client/campaigns/my-slug/images/your-image.jpg" \
  --body "Your primary ad text here" \
  --title "Your headline here" \
  --link-url "https://yourwebsite.com/landing-page" \
  --url-tags "utm_source=facebook&utm_medium=paid&utm_campaign={{campaign.name}}&utm_content={{ad.name}}" \
  --call-to-action LEARN_MORE \
  --status PAUSED
```

CTAs are uppercase: `LEARN_MORE`, `SIGN_UP`, `SHOP_NOW`, `BUY_NOW`, `CONTACT_US`, `DOWNLOAD`.

## Step 5: Create the ad

```bash
meta your-client -o json --no-input ads --ad-account-id act_XXXXXXXX \
  ad create \
  --adset-id ADSET_ID \
  --name "Your Ad Name" \
  --creative-id CREATIVE_ID \
  --conversion-domain yourdomain.com \
  --status PAUSED
```

`--conversion-domain` is the hostname only. It is required for `OUTCOME_SALES` and `OFFSITE_CONVERSIONS`.

## Step 6: Verify

```bash
meta your-client -o json --no-input ads campaign list
meta your-client -o json --no-input ads adset list CAMPAIGN_ID
meta your-client -o json --no-input ads ad list ADSET_ID
```

All objects should show `PAUSED` status. Start the campaign yourself in Ads Manager. This toolkit cannot set a campaign to ACTIVE.

## Troubleshooting

| Issue | Fix |
| --- | --- |
| Auth exit code 3 | Regenerate token, update client `.env` |
| Creative create fails | Image too small or wrong format — use JPG/PNG ≥1080×1080 |
| Ad set create fails | Pixel may lack conversion data — try `LINK_CLICKS` for first 1–2 weeks |
| `API error (10)` | Page not assigned to system user in Business Manager |
| Wrong ad account | Pass `--ad-account-id act_XXX` on the `ads` group |
| `No such option: -o` | Move `-o json` before the subcommand |