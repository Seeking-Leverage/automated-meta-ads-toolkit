# New Campaign Playbook

Step-by-step guide to launching a Meta Ads campaign with this toolkit.

## Before you start

Have ready:

- An ad image (minimum 1080×1080 pixels) or video
- Ad copy (primary text, headline, destination URL, CTA)
- Budget, targeting countries, and campaign objective decided
- Client `.env` filled in with token, ad account, page ID, and pixel ID

## Step 1: Scaffold the campaign folder

Use the **`scaffold-meta-campaign`** agent skill:

```
/scaffold-meta-campaign <client> <slug>
```

Or create manually:

```bash
mkdir -p clients/your-client/campaigns/my-campaign-slug/{images,videos,insights}
touch clients/your-client/campaigns/my-campaign-slug/insights/.gitkeep
```

## Step 2: Write campaign.yaml

Create `clients/your-client/campaigns/my-campaign-slug/campaign.yaml` following [04-campaign-spec-schema.md](04-campaign-spec-schema.md).

Use placeholder IDs from your client's `.env` for `ad_account_id`, `page_id`, and `pixel_id`.

## Step 3: Add creative assets

Place your image in `images/` (or video in `videos/`). The filename must match the path in `campaign.yaml`.

## Step 4: Launch

There is **no** `meta campaign launch` CLI command. Launch via the **`launch-meta-campaign`** agent skill:

```
/launch-meta-campaign <client> <slug>
```

Run the check yourself first if you want to see the problems before the agent does:

```bash
./bin/check your-client my-campaign-slug
```

The skill shows the plan and waits for one yes, then runs:

```bash
./scripts/launch-campaign.sh --confirm your-client my-campaign-slug
```

That script:

1. Runs `bin/check` and stops on any problem — zero writes
2. Creates campaign → ad set → creatives → ads, all **PAUSED** (`--status PAUSED`)
3. Writes IDs to `state.json` with `bin/meta-id`, and events to `launch.log`
4. Resumes on a second run. It skips any object that already has an id
5. Passes UTM params as `--url-tags`. They are not written into `link_url`.

## Step 5: Review before activating

Follow the full pre-activation checklist: **[02-review-and-launch.md](02-review-and-launch.md)**

Do not activate until pixel, UTMs, budget, and creative preview all pass.

## Step 6: Monitor performance

After 24–48 hours of runtime:

```bash
./scripts/week.sh your-client
```

One campaign is `./bin/report your-client my-campaign-slug` after `./scripts/pull-insights.sh`. The note is also saved at `insights/<date>/readout.md`. To add a creative later, add it to `campaign.yaml` and run `./scripts/launch-campaign.sh --confirm` again.

See **[03-performance-analysis.md](03-performance-analysis.md)** for the monitoring cadence. The numbers live in `clients/<client>/goals.yaml`.

## Step 7: Pause if needed

You pause it. An agent can recommend a pause and must not run the script. From your own terminal:

```bash
./scripts/pause-campaign.sh your-client my-campaign-slug
```

It asks you to type the campaign name. A run that is not in a terminal is refused. You can also pause the campaign in Ads Manager.

## Tips

- Campaigns stay PAUSED until you start them in Ads Manager. Nothing in this repo can set one to ACTIVE.
- Store repeated IDs in the client's `.env` to avoid retyping
- `creative_ref` must exactly match a `creatives[].name`
- Use uppercase enums for `objective`, `custom_event_type`, and `cta` (`OUTCOME_SALES`, `PURCHASE`, `LEARN_MORE`)

## Common mistakes

| Mistake | Consequence |
| --- | --- |
| Wrong enum casing (`outcome_sales` instead of `OUTCOME_SALES`) | CLI rejects the command |
| Image smaller than 1080×1080 | Validation fails before launch |
| `creative_ref` typo | Ad creation fails mid-chain |
| Activating before review | Unreviewed ads start spending |
| Putting UTM params in YAML | Duplicated or inconsistent tracking |