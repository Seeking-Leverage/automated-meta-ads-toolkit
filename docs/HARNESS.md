# Harness architecture

How this toolkit fits together, and why it is designed this way.

For setup instructions, see [self-service-setup.md](self-service-setup.md) (full path) or [getting-started.md](getting-started.md) (shorter). For day-to-day workflows, see the numbered docs in [README.md](README.md).

---

## System map

```
~/meta-ads-cli/                          ← external CLI (uv-managed Python project)
├── .venv/
└── pyproject.toml                       ← depends on meta-ads package

automated-meta-ads-toolkit/              ← this repo
├── bin/meta                             ← bash wrapper (loads client .env, ceiling, paused creates)
├── bin/check                            ← campaign preflight, creates nothing
├── bin/report                           ← goal readout from a saved snapshot
├── bin/migrate-specs                    ← uppercase old enums
├── bin/meta-id                          ← print the new object id
├── clients/
│   └── <client>/
│       ├── .env                         ← credentials (gitignored)
│       ├── goals.md                     ← optimization vs success, in prose
│       ├── goals.yaml                   ← the numbers bin/report reads
│       └── campaigns/<slug>/
│           ├── campaign.yaml            ← intent
│           ├── state.json               ← outcomes (IDs)
│           ├── launch.log               ← launch timeline (JSONL)
│           ├── ops.log                  ← post-launch timeline (JSONL)
│           ├── images/ videos/ insights/
├── docs/                                ← guides and schemas
├── scripts/                             ← doctor, launch, week, pause, pull-insights
└── .claude/
    ├── skills/                          ← scaffold + launch skills
    └── rules/meta-ads.md                ← agent invocation rules
```

| Component | Owns | Changes when |
| --- | --- | --- |
| External CLI (`~/meta-ads-cli/`) | The `meta-ads` binary | CLI package is upgraded |
| Harness (this repo) | Wrapper, docs, skills, scripts | Workflow or documentation changes |
| Client data (`clients/<client>/`) | Credentials + per-campaign files | Per-client work |
| Agent surface (`.claude/`) | Skills + rules | Orchestration logic changes |

---

## Multi-client model

Each client folder is self-contained:

- `clients/acme-co/.env` — that client's token, ad account, page, pixel
- `clients/acme-co/campaigns/<slug>/` — that client's campaign specs and assets

The wrapper loads the right `.env` based on the first argument:

```bash
meta acme-co ads campaign list    # uses clients/acme-co/.env
meta beta-inc ads campaign list   # uses clients/beta-inc/.env
```

---

## Key design decisions

### YAML specs in version control

Campaign intent lives in `campaign.yaml` under git. This makes specs diffable, reviewable, and reproducible.

### Everything creates PAUSED

Every create has to pass `--status PAUSED`. `bin/meta` refuses a create that does not, and refuses `--status ACTIVE`. Starting a campaign is a human action in Ads Manager. See [SAFETY.md](../SAFETY.md).

### A person pauses

`scripts/pause-campaign.sh` runs only in an interactive terminal and asks the person to type the campaign name. Agents may recommend a pause. They do not run one.

### Spend ceiling per client

`bin/meta` parses that client's `.env` and reads `META_MAX_DAILY_BUDGET_CENTS` and `META_MAX_LIFETIME_BUDGET_CENTS`. It does not execute the file as shell. `--daily-budget` and `--bid-amount` are checked against the daily ceiling. `--lifetime-budget` and `--spend-cap` are checked against the lifetime ceiling. A flag above the ceiling, or a money flag with that ceiling missing, stops before the CLI runs. Reads still run. `uv run meta` invoked on its own does not apply the ceiling.

### CLI lives outside the repo

The `meta-ads` Python package is a separate uv project. Different toolchain, independent upgrades, no false signal on `git status`. Override path per client via `META_ADS_CLI_PROJECT`.

### Two env var naming conventions

| Namespaced (canonical) | Generic (CLI expects) |
| --- | --- |
| `META_ADS_ACCESS_TOKEN` | `ACCESS_TOKEN` |
| `META_ADS_ACCOUNT_ID` | `AD_ACCOUNT_ID` |

The wrapper reads namespaced vars from the client `.env` and exports both.

### Skills, not API routes

Launch logic is an agent skill (markdown procedure), not a web API. The work is inherently agent-driven: read YAML, validate, confirm, run CLI, parse JSON, capture state.

### Tracking params via `--url-tags`

The launch skill passes standard UTM params as `--url-tags` on creative create. They are not in YAML, and they are not written into `link_url`. See [04-campaign-spec-schema.md](04-campaign-spec-schema.md).

### Four-file provenance model

| File | Role |
| --- | --- |
| `campaign.yaml` | What we want |
| `state.json` | What we got (IDs, resumable) |
| `launch.log` | What happened during launch |
| `ops.log` | What happened after launch |

---

## Known CLI quirks

1. **`-o json` is top-level** — `meta -o json --no-input ads ...` (not after `ads`)
2. **`--ad-account-id` is on the `ads` group** — `meta ads --ad-account-id act_XXX campaign list`
3. **JSON responses are arrays** — `bin/meta-id` prints `.[0].id`. Do not parse it by hand.
4. **Human-readable lines precede JSON** — strip before piping to `jq`
5. **Enums are uppercase Click choices** — `OUTCOME_SALES`, `LEARN_MORE`, `PURCHASE`, `OFFSITE_CONVERSIONS`. Other casing is rejected.
6. **Create IDs are flags** — `adset create --campaign-id`, `ad create --adset-id`. Update and list still take a positional ID (`campaign update CAMPAIGN_ID`, `adset list CAMPAIGN_ID`).
7. **CBO bid strategy has a default** — omitting `--bid-strategy` on a budgeted campaign sets `LOWEST_COST_WITHOUT_CAP`. Do not patch it through Graph.
8. **No `--breakdown ad`** — loop per-ad with `--ad-id`. There is no `maximum` date preset; lifetime insights use `--since`.
9. **New ads show `effective_status: IN_PROCESS`** — review queue; `status` is still `PAUSED`
10. **`platform_position` + actions blocked** — use `publisher_platform`, or Graph API v26.0 without the `actions` field

### CLI gaps requiring Graph API

| Capability | CLI | Workaround |
| --- | --- | --- |
| Create campaign/adset/creative/ad | Yes | — |
| Pause | Yes (`--status PAUSED`) | A person runs `scripts/pause-campaign.sh` or uses Ads Manager |
| Start (set ACTIVE) | The CLI can | This toolkit refuses it. Start in Ads Manager |
| Campaign `bid_strategy` | Yes (`--bid-strategy`; CBO defaults to `LOWEST_COST_WITHOUT_CAP`) | — |
| Ad set placement edits | No | `curl` POST to `https://graph.facebook.com/v26.0/{adset-id}` |
| Placement image upload for grouped creatives | Launch script | `POST /v26.0/act_<id>/adimages` with the token in the Authorization header |
| Page listing | Yes (`ads page list`) | If that fails: `GET /v26.0/{sys_user_id}/assigned_pages` |

Graph fallbacks use the version assigned in `bin/lib/graph-version.sh` (currently v26.0). That is the Marketing API version bundled with meta-ads 1.3.1. Older versions are retired. Do not call any other version.

Log all Graph API calls as `out_of_band_patch` events.

---

## Bootstrap checklist

See [getting-started.md](getting-started.md) for the full walkthrough. Summary:

1. Install `uv`, `jq`
2. Clone this repo, add `bin/` to PATH
3. Install Meta Ads CLI at `~/meta-ads-cli`
4. Create system user + assign ad account, Page, Pixel
5. Copy `clients/example-client` → `clients/your-client`
6. Fill in `.env`
7. Verify: `meta your-client auth status`
8. Scaffold + launch first campaign via skills