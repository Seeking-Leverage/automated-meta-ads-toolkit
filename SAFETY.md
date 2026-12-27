# Safety

This toolkit prepares campaigns. A person starts them, and a person pauses them. The checks below are on by default. You do not turn them on.

Use `meta` or `./bin/meta`. Running `uv run meta` inside `~/meta-ads-cli` skips every check on this page.

## Client file

`bin/meta` parses `clients/<client>/.env`. It does not execute the file as shell. Only `META_*` keys are accepted. A ceiling must be a whole number of cents. A parent shell cannot supply another client's token or ceiling.

## Spend ceiling

Each client has two numbers in `clients/<client>/.env`, in cents:

- `META_MAX_DAILY_BUDGET_CENTS` — the example is `10000`, which is $100/day
- `META_MAX_LIFETIME_BUDGET_CENTS` — the example is `300000`, which is $3,000

`bin/meta` refuses a command before Meta sees it when any of these flags is above the matching ceiling, or when that ceiling line is missing:

| Flag | Ceiling |
| --- | --- |
| `--daily-budget` | daily |
| `--bid-amount` | daily |
| `--lifetime-budget` | lifetime |
| `--spend-cap` | lifetime (`--spend-cap` is a lifetime limit) |

A refusal names the flag, the ceiling, and the file to edit. Example:

```
Refused: --bid-amount 9000 cents is above this client's $50/day ceiling. Lower it or raise META_MAX_DAILY_BUDGET_CENTS in clients/acme-co/.env.
```

Reads still run. Listing campaigns and pulling insights do not set a dollar amount, so a missing ceiling does not block them.

`bin/check` applies the same ceiling to the budget written in `campaign.yaml`.

## Paused by default

Every create has to include `--status PAUSED`. If it does not, `bin/meta` refuses it and the CLI never runs. Campaigns, ad sets, ads, and creatives are all created paused.

`bin/check` runs before the first write. It creates nothing. When the local rules pass, it asks Meta to validate the campaign with `--execution-options validate_only`, which returns without creating the campaign.

`scripts/launch-campaign.sh --confirm` is the write path. It runs that check, then creates the campaign, the ad set, the creatives, and the ads. Every create is paused. It does not start a campaign and it does not pause one. `scripts/doctor.sh` and `bin/report` only read.

## A person starts a campaign

Nothing in this repo can set a campaign, ad set, or ad to `ACTIVE`. `bin/meta` refuses `--status ACTIVE`.

Starting happens in Ads Manager, after you have looked at the paused campaign. There is no "set live" script. An agent may tell you a campaign is ready to start. It may not start it.

## A person pauses a campaign

`scripts/pause-campaign.sh` pauses the ads, the ad set, and the campaign recorded in `state.json`. It only runs in an interactive terminal, and it asks you to type the campaign name. The name has to match. A non-interactive run, including an agent, is refused.

You can also pause the campaign yourself in Ads Manager.

An agent may recommend a pause. It may not run one.

## Publishing

The history of the working repository must never be published. A public copy is a new repository with one commit, made by `bin/export-public`. See the Publishing section of the README.

## What this does not stop

These checks live in the scripts on your machine. Someone who can run programs on that machine could call the Meta API some other way. Ads Manager is still the place a campaign is started. Keep the system-user token in `.env` or in 1Password, and do not put it in git, docs, logs, or tests.
