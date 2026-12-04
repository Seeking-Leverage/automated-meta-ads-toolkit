# Scripts

Helper scripts for checks, launch safety, and post-launch operations. Paths are resolved from the repo root.

Requires `bin/meta` on PATH or run from repo root (scripts resolve paths automatically).

## Check before a write

`bin/check` is the preflight the launch skill runs. It creates nothing.

```bash
./bin/check acme-co summer-sale-jul26
```

`validate-campaign.sh` is an extra local check of the same spec (fields, ceiling, image size). Use `bin/check` before a launch. It also asks Meta to validate the campaign without creating it.

```bash
./scripts/validate-campaign.sh acme-co summer-sale-jul26
```

There is no script that sets a campaign to ACTIVE. Start it in Ads Manager. See [SAFETY.md](../SAFETY.md).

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

Saves a snapshot under `clients/<client>/campaigns/<slug>/insights/<YYYY-MM-DD>/`. The date is the folder name, not an API filter. Each snapshot includes lifetime, last 30 days, last 7 days, and month-to-date presets, plus `manifest.json`.

```bash
./scripts/pull-insights.sh acme-co summer-sale-jul26
./scripts/pull-insights.sh acme-co summer-sale-jul26 2026-07-02
```

Outputs:

- `lifetime-summary.json` (`--since 2010-01-01`; the CLI has no `maximum` date preset)
- `last-30d-summary.json`
- `last-7d-summary.json`
- `mtd-summary.json`
- `last-7d-by-platform.json`
- `per-ad/<ad-name>-last-7d.json` (one per ad in state.json)