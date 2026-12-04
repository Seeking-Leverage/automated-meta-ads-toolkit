# Scripts

Helper scripts for post-launch operations. All take `<client>` and `<slug>` as the first two arguments.

Requires `bin/meta` on PATH or run from repo root (scripts resolve paths automatically).

## pause-campaign.sh

Pauses all resources recorded in `state.json` (ads → adset → campaign). Never deletes.

A person runs this from their own terminal. It asks them to type the campaign name, and the name has to match. An agent, or any run without a terminal, is refused. The person can also pause the campaign in Ads Manager.

```bash
./scripts/pause-campaign.sh acme-co summer-sale-jul26
```

`--dry-run` prints the updates and pauses nothing. It still has to be run from a terminal.

## pull-insights.sh

Pulls campaign-level insights snapshots into `clients/<client>/campaigns/<slug>/insights/<date>/`.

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