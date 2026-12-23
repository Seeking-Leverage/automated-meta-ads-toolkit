# automated-meta-ads-toolkit

[![bin/meta tests](https://github.com/Seeking-Leverage/automated-meta-ads-toolkit/actions/workflows/bin-meta.yml/badge.svg)](https://github.com/Seeking-Leverage/automated-meta-ads-toolkit/actions/workflows/bin-meta.yml)

A multi-client harness for running Meta Ads campaigns safely and repeatably. Clone it, add your clients, and manage ad accounts without mixing credentials.

## Who is this for?

Agencies and in-house teams who want:

- **Isolated credentials** per client or brand
- **Paused-by-default** campaign creation (no accidental spend)
- **Version-controlled** campaign specs (`campaign.yaml` in git)
- **Agent-driven launches** with validation, confirmation gates, and resumability

## ⚠️ Use a private copy — do not fork

Forks of public repos are public. Your campaign specs, goals, and insights are client data.

Create a private repo and pull updates from this one as `upstream`:

```bash
gh repo create <your-org>/meta-ads --private
git clone https://github.com/Seeking-Leverage/automated-meta-ads-toolkit.git meta-ads
cd meta-ads
git remote rename origin upstream
git remote add origin https://github.com/<your-org>/meta-ads.git
git push -u origin main
# later, to get toolkit updates:
git pull upstream main
```

## Publishing

The working repository is the private copy. It holds real client folders and the history of the toolkit. That history must never be published. Do not make the working repository public, and do not push it to a public remote.

`bin/export-public <folder>` builds the public copy. It takes the tracked files, leaves out every real client folder, every `.env`, `state.json`, insight pull, and log, and keeps `clients/example-client/` with its placeholders. The new folder has one commit and none of the working history. The command then scans the copy. A denylist of real client names lives in `.export-denylist`, which is gitignored, so the names are never committed. If the scan finds a token, an account id, a page id, a pixel id, or a denylisted name, it stops and prints the file and line with the value masked.

After a clean scan:

1. Create a new public repository on GitHub. Leave the working repository private.
2. Turn on secret scanning and push protection on the new repository.
3. Push the new folder. Do not add a remote to the working repository.

## Set up one client

Plan on about 30 minutes. Most of that is Meta Business Manager, not this repo. Deeper notes, including Linux, are in [docs/self-service-setup.md](docs/self-service-setup.md). The rules that keep money from moving by accident are in [SAFETY.md](SAFETY.md).

### 1. Install the tools

Install [uv](https://docs.astral.sh/uv/). It brings its own Python. You also need `jq` (`brew install jq` on a Mac).

Install Meta Ads CLI 1.3.1 beside this repo, not inside it:

```bash
mkdir -p ~/meta-ads-cli && cd ~/meta-ads-cli
uv init --python 3.12 --no-readme --no-pin-python --bare
uv add "meta-ads==1.3.1"
uv run meta --version
```

### 2. Clone this repo

```bash
git clone https://github.com/Seeking-Leverage/automated-meta-ads-toolkit.git
cd automated-meta-ads-toolkit
chmod +x bin/meta bin/check bin/report bin/migrate-specs bin/meta-id scripts/doctor.sh scripts/launch-campaign.sh scripts/week.sh
export PATH="$PWD/bin:$PATH"
```

### 3. Create a system user and copy the example client

In [Meta Business Manager](https://business.facebook.com): **Business Settings → Users → System Users**. Create a system user, assign this ad account, the Facebook Page, and the Pixel, then generate a token. Use `ads_read` for reporting. Add `ads_management` only if this client will create campaigns.

```bash
cp -r clients/example-client clients/acme-co
cp clients/acme-co/.env.example clients/acme-co/.env
```

Edit `clients/acme-co/.env`. Put the token in `META_ADS_ACCESS_TOKEN` and the ad account in `META_ADS_ACCOUNT_ID` (it starts with `act_`). Set `META_PAGE_ID` to the Page id. Leave the ceilings unless you want a lower cap than the example: **$100/day** (`META_MAX_DAILY_BUDGET_CENTS=10000`) and **$3,000 lifetime** (`META_MAX_LIFETIME_BUDGET_CENTS=300000`).

A 1Password reference works in place of the token: `META_ADS_ACCESS_TOKEN=op://Vault/item/field`.

Check the client before anything else. This is read-only.

```bash
./scripts/doctor.sh acme-co
```

It reports whether the token works, the ad account is visible, the page and pixel are assigned, both ceilings are set, and the CLI is meta-ads 1.3.1.

### 4. Run the check

The example campaign is `clients/acme-co/campaigns/example-traffic-jul26/`. Open `campaign.yaml` and replace the placeholder copy, link, and page id. Add a jpg or png for each creative (`images/feed-v1.jpg`, `feed-v2.jpg`, `reel-v3.jpg`). The short side must be at least 1080. Square, 4:5, and 9:16 can share an ad set. Record the landing page check in `campaign.yaml`: mobile load under 3 seconds, and the page matches the ad.

```bash
./bin/check acme-co example-traffic-jul26
```

Each problem is one plain line. Nothing is created in Meta. When the check passes, it has only asked Meta to validate the campaign.

Older specs with lowercase values (`outcome_traffic`, `learn_more`, `purchase`) need a one-time conversion. Preview it, then write it. Running it again changes nothing.

```bash
./bin/migrate-specs
./bin/migrate-specs --write
```

### 5. Launch paused

There is no "go live" command here. An agent can build the campaign. It cannot start it.

With an agent that can read `.claude/skills/`:

```
/launch-meta-campaign acme-co example-traffic-jul26
```

The agent shows the plan and waits for one yes. It then runs `scripts/launch-campaign.sh --confirm`, which runs `bin/check` and creates the campaign, the ad set, and the ads. Every object is `--status PAUSED`. IDs are saved in `state.json`. A second run continues from that file.

Or run the script yourself:

```bash
./scripts/launch-campaign.sh --dry-run acme-co example-traffic-jul26
./scripts/launch-campaign.sh --confirm acme-co example-traffic-jul26
```

The manual commands are in [docs/01-campaign-setup-guide.md](docs/01-campaign-setup-guide.md). Every create needs `--status PAUSED`. Read a new id with `bin/meta-id`.

### 6. Start it in Ads Manager

Open the paused campaign in [Ads Manager](https://adsmanager.facebook.com), review the ad, and turn it on there. This toolkit refuses `--status ACTIVE`.

To pause later, run this yourself in your own terminal and type the campaign name when asked. An agent cannot run it.

```bash
./scripts/pause-campaign.sh acme-co example-traffic-jul26
```

After it has been running, read every launched campaign for the client:

```bash
./scripts/week.sh acme-co
```

Each campaign gets `insights/<date>/readout.md`. `goals.yaml` holds the success event, `target_cpa`, and the mode: `dtc`, `b2b`, or `marketplace`. The note drops the last 72 hours, then calls keep, extend, or cut once the ad set has spent 3x target CPA. It never pauses or starts a campaign. A winner is promoted by Post ID into a Scaling campaign, launched paused. A marketplace campaign also sets `campaign.side` to `supply` or `demand`.

## How money is capped

`meta` (that is, `bin/meta`) refuses any of these when the amount is above the client's ceiling, or when that ceiling is missing from `.env`:

| Flag | Checked against |
| --- | --- |
| `--daily-budget` | `META_MAX_DAILY_BUDGET_CENTS` |
| `--bid-amount` | `META_MAX_DAILY_BUDGET_CENTS` |
| `--lifetime-budget` | `META_MAX_LIFETIME_BUDGET_CENTS` |
| `--spend-cap` | `META_MAX_LIFETIME_BUDGET_CENTS` |

Listing campaigns and pulling insights are not money writes, so they still run. `uv run meta` inside `~/meta-ads-cli` skips this gate. Use `meta` or `./bin/meta`.

## Project structure

```
bin/meta                 # wrapper: credentials, ceiling, paused creates
bin/check                # campaign preflight, creates nothing
bin/report               # goal readout from a saved snapshot
bin/migrate-specs        # uppercase old enums
bin/meta-id              # print the new object id
clients/example-client/  # placeholders only
clients/<client>/.env    # token and ceilings (gitignored)
clients/<client>/goals.yaml
scripts/doctor.sh        # client preflight, read-only
scripts/launch-campaign.sh
scripts/pause-campaign.sh
SAFETY.md
```

Real client folders, `.env`, `state.json`, insight pulls, and logs are gitignored.

## Documentation

| Doc | What it covers |
| --- | --- |
| [SAFETY.md](SAFETY.md) | Ceiling, paused creates, human-only start and pause |
| [self-service-setup.md](docs/self-service-setup.md) | Longer setup, Linux, private-repo workflow |
| [getting-started.md](docs/getting-started.md) | Same setup, with Business Manager detail |
| [new-campaign-playbook.md](docs/new-campaign-playbook.md) | Launch workflow |
| [02-review-and-launch.md](docs/02-review-and-launch.md) | What to review before you start a campaign |
| [03-performance-analysis.md](docs/03-performance-analysis.md) | Keep/cut, fatigue, scaling, weekly loop |
| [benchmarks-and-diagnostics.md](docs/benchmarks-and-diagnostics.md) | Metric pairs and signal health |
| [04-campaign-spec-schema.md](docs/04-campaign-spec-schema.md) | `campaign.yaml` reference |
| [HARNESS.md](docs/HARNESS.md) | How the pieces fit |
| [clients/README.md](clients/README.md) | More than one client |

## Scripts

```bash
./scripts/doctor.sh <client>
./bin/check <client> <slug>
./scripts/launch-campaign.sh --confirm <client> <slug>
./bin/report <client> <slug>
./scripts/pause-campaign.sh <client> <slug>    # you, at a terminal
./scripts/pull-insights.sh <client> <slug>
./scripts/week.sh <client>
```

See [scripts/README.md](scripts/README.md).

---

Created by [Seeking Leverage](https://www.seekingleverage.com). Open-sourced for agencies and in-house teams running Meta Ads at scale.

## License

MIT — see [LICENSE](LICENSE).