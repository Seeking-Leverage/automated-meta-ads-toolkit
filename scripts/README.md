# Scripts

Helper scripts for checks, launch safety, and post-launch operations. Paths are resolved from the repo root.

Requires `bin/meta` on PATH or run from repo root (scripts resolve paths automatically).

## Check before a write

`scripts/doctor.sh <client>` checks the client: token, ad account, page, pixel, both ceilings, and meta-ads 1.3.1. It creates nothing. `--offline` skips the live reads.

`bin/check` is the campaign preflight. It creates nothing.

```bash
./bin/check acme-co summer-sale-jul26
```

`validate-campaign.sh` is an extra local check of the same spec (fields, ceiling, image size). Use `bin/check` before a launch. It also asks Meta to validate the campaign without creating it.

```bash
./scripts/validate-campaign.sh acme-co summer-sale-jul26
```

There is no script that sets a campaign to ACTIVE. Start it in Ads Manager. See [SAFETY.md](../SAFETY.md).

## launch-campaign.sh

Creates the campaign, one ad set, the creatives, and the ads from `campaign.yaml`. Everything is paused. `--confirm` runs `bin/check` first and resumes from `state.json`. `--dry-run` prints the commands and does not call Meta.

```bash
./scripts/launch-campaign.sh --dry-run acme-co summer-sale-jul26
./scripts/launch-campaign.sh --confirm acme-co summer-sale-jul26
```

## graph.sh

Calls the Graph API with the client token kept off the command line. Budget and status fields are refused.

```bash
./scripts/graph.sh acme-co POST 120249 bid_strategy=LOWEST_COST_WITHOUT_CAP
./scripts/graph.sh acme-co GET 123456/assigned_pages fields=id,name
```

## pause-campaign.sh

Pauses all resources recorded in `state.json` (ads → ad set → campaign). Never deletes.

A person runs this from their own terminal. It asks them to type the campaign name, and the name has to match. An agent, or any run without a terminal, is refused. The person can also pause the campaign in Ads Manager.

```bash
./scripts/pause-campaign.sh acme-co summer-sale-jul26
```

`--dry-run` prints the updates and pauses nothing. It still has to be run from a terminal.

## pull-insights.sh

Saves a snapshot under `clients/<client>/campaigns/<slug>/insights/<YYYY-MM-DD>/`. The date is the folder name, not an API filter. Each snapshot includes lifetime, last 30 days, last 7 days, and month-to-date presets, plus `manifest.json`. It also saves `recent-7d` and `prior-7d`: the seven calendar days ending the day before the folder date, and the seven days before that. `decision-summary` is spend to date through four days before the folder date, so the last 72 hours stay out of keep and cut calls.

```bash
./bin/report acme-co summer-sale-jul26
```

The report reads `clients/<client>/campaigns/<slug>/goals.yaml` when that file exists, otherwise `clients/<client>/goals.yaml`. `target_cost` and `target_cpa` are dollars. `action_type` is the insights name, such as `landing_page_view`. It writes the same note to `insights/<date>/readout.md`. The note is read-only.

## week.sh

Pulls insights and writes that readout for every launched campaign of one client. A campaign counts once `state.json` has a campaign id. Unlaunched folders are skipped.

```bash
./scripts/week.sh acme-co
./scripts/week.sh acme-co 2026-07-02
```

```bash
./scripts/pull-insights.sh acme-co summer-sale-jul26
./scripts/pull-insights.sh acme-co summer-sale-jul26 2026-07-02
```

Outputs:

- `lifetime-summary.json` (`--since 2010-01-01`; the CLI has no `maximum` date preset)
- `last-30d-summary.json`
- `last-7d-summary.json`
- `recent-7d-summary.json` and `prior-7d-summary.json` (calendar weeks for `bin/report`)
- `mtd-summary.json`
- `last-7d-by-platform.json`
- `per-ad/<ad-name>-last-7d.json` and `per-ad/<ad-name>-recent-7d.json`