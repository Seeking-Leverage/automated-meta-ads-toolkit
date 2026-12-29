# Campaign spec schema

Each campaign is declared in `clients/<client>/campaigns/<slug>/campaign.yaml`. The `launch-meta-campaign` skill reads this file and walks the CLI chain (campaign → adset → creatives → ads), capturing IDs into `state.json`.

## Folder layout

```
clients/<client>/campaigns/<slug>/
├── campaign.yaml      # the spec (this schema)
├── state.json         # IDs captured during launch
├── launch.log         # launch event timeline (JSONL)
├── ops.log            # post-launch operations (JSONL)
├── images/            # ad creative images (tracked in git)
├── videos/            # ad creative videos (consider gitignoring large files)
└── insights/          # performance snapshots (written by pull-insights script)
```

Use a kebab-case slug as the folder name (e.g. `summer-sale-jul26`).

---

## Schema

```yaml
# Required: which ad account to bill against
ad_account_id: act_XXXXXXXXXXXXXXXXX

# Required: campaign-level settings
campaign:
  name: "20260702_Meta_Web_Prospecting_US_Purchase_Broad_Test"
  role: sandbox              # sandbox | scaling | tof
  objective: OUTCOME_SALES   # uppercase — see enum below
  daily_budget_cents: 5000   # 5000 = $50.00. Mutually exclusive with lifetime_budget_cents.
                             # Must be at or under META_MAX_DAILY_BUDGET_CENTS in the client .env.
                             # lifetime_budget_cents must be at or under META_MAX_LIFETIME_BUDGET_CENTS.
  special_ad_categories: [NONE]  # NONE, or HOUSING, EMPLOYMENT, FINANCIAL_PRODUCTS_SERVICES, CREDIT, ONLINE_GAMBLING_AND_GAMING
  # side: demand             # supply | demand. Required when goals.yaml mode is marketplace.
  # lifetime_budget_cents: 50000

# Required: ad set settings
adset:
  name: "20260702_Meta_Web_Prospecting_US_Purchase_Broad_Test_V1"
  persona: "founder"                       # required when role is sandbox
  angle: "speed"
  offer: "trial"
  optimization_goal: OFFSITE_CONVERSIONS   # UPPERCASE — see enum below
  billing_event: IMPRESSIONS
  countries: [US]                          # ISO 2-letter codes
  # cities:                                # optional. Launch sends --targeting instead of --targeting-countries.
  #   - key: "2420379"                     # Meta location key
  #     radius: 15
  #     distance_unit: mile
  # targeting:                             # optional nested map or JSON. Replaces country targeting.
  #   geo_locations:
  #     countries: [US]
  pixel_id: "123456789012345"              # required for OFFSITE_CONVERSIONS
  custom_event_type: PURCHASE              # uppercase — see enum below
  # promoted_object:                       # required for OUTCOME_APP_PROMOTION and APP_INSTALLS
  #   application_id: "1234567890"
  #   object_store_url: "https://apps.apple.com/app/id1234567890"
  # dsa_beneficiary: "Example Inc."        # required when countries include EU/EEA
  # dsa_payor: "Example Inc."

# Landing preflight. mobile_load_ms is a mobile measurement. Must be under 3000.
landing:
  url: "https://yourdomain.com/landing-page"
  mobile_load_ms: 1800
  message_match: true

# Required: one or more creatives. Exactly one of image, images, video, or post_id.
# One concept with square, 4:5, and 9:16 files is one creative and one ad.
# Use images.square, images.feed, and images.story. A lone image: is still allowed.
creatives:
  - name: "Feed_V1"
    image: images/feed-v1.jpg              # short side at least 1080
    page_id: "123456789012345"             # Facebook Page ID (required by Meta)
    body: |
      Your primary ad text goes here.
    title: "Your headline"
    description: "Optional link description"  # omit to hide
    link_url: "https://yourdomain.com/landing-page"
    cta: LEARN_MORE                        # uppercase — see enum below
  # Same concept in three sizes. Launch uploads the files and builds one placement-grouped ad.
  # Needs META_INSTAGRAM_USER_ID, or instagram_user_id on the creative.
  # - name: "Offer_V1"
  #   images:
  #     square: images/offer_1x1.png
  #     feed: images/offer_4x5.png
  #     story: images/offer_9x16.png
  #   page_id: "123456789012345"
  #   body: |
  #     Same copy on every placement.
  #   title: "Same headline"
  #   link_url: "https://yourdomain.com/landing-page"
  #   cta: LEARN_MORE
  # Scaling promotes a winner by post id. Use PAGEID_POSTID, and omit image and video.
  # - name: "Winner_Post"
  #   post_id: "123456789012345_987654321098765"

# Required: one or more ads — each references a creative by name
ads:
  - name: "Ad_V1"
    creative_ref: "Feed_V1"                # must match a creatives[].name exactly
    conversion_domain: yourdomain.com      # hostname only; required for OUTCOME_SALES and OFFSITE_CONVERSIONS
```

---

## Enum reference

### `campaign.objective` — uppercase

`OUTCOME_APP_PROMOTION` | `OUTCOME_AWARENESS` | `OUTCOME_ENGAGEMENT` | `OUTCOME_LEADS` | `OUTCOME_SALES` | `OUTCOME_TRAFFIC`

### `adset.optimization_goal` — UPPERCASE

`OFFSITE_CONVERSIONS` | `LANDING_PAGE_VIEWS` | `LINK_CLICKS` | `REACH` | `IMPRESSIONS` | `THRUPLAY` | and others per Meta API

### `adset.custom_event_type` — uppercase

`ADD_PAYMENT_INFO` | `ADD_TO_CART` | `ADD_TO_WISHLIST` | `COMPLETE_REGISTRATION` | `CONTACT` | `CONTENT_VIEW` | `CUSTOMIZE_PRODUCT` | `DONATE` | `FIND_LOCATION` | `INITIATED_CHECKOUT` | `LEAD` | `OTHER` | `PURCHASE` | `SCHEDULE` | `SEARCH` | `START_TRIAL` | `SUBMIT_APPLICATION` | `SUBSCRIBE`

### `creatives[].cta` — uppercase

`APPLY_NOW` | `BOOK_TRAVEL` | `BUY_NOW` | `CONTACT_US` | `DOWNLOAD` | `GET_OFFER` | `GET_QUOTE` | `LEARN_MORE` | `NO_BUTTON` | `OPEN_LINK` | `SHOP_NOW` | `SIGN_UP` | `SUBSCRIBE` | `WATCH_MORE`

> **Casing matters.** `objective`, `custom_event_type`, `cta`, and `optimization_goal` are uppercase Click choices. Any other casing is rejected before the API call.

---

## Tracking params (`--url-tags`)

`scripts/launch-campaign.sh` passes standard UTM params on creative create as `--url-tags`. Do not put them in `link_url`.

```
utm_source=facebook
utm_medium=paid
utm_campaign={{campaign.name}}
utm_term={{adset.name}}
utm_content={{ad.name}}
```

The `{{...}}` tokens are [Meta URL parameter macros](https://www.facebook.com/business/help/2360940870872492) — Meta substitutes them at ad-serve time.

Optional vendor params (enable per client if needed):

```
fbadid={{ad.id}}          # Meta ad ID for attribution
```

---

## Validation rules

`bin/check <client> <slug>` verifies all of these **before any write**. On failure: one plain line per problem, zero writes. The launch skill runs that check and stops if it fails.

1. **Required fields** — `ad_account_id`, `campaign.name`, `campaign.objective`, budget (`daily_budget_cents` XOR `lifetime_budget_cents`), `adset.name`, `adset.optimization_goal`, `adset.countries`, `creatives[]`, `ads[]`
2. **Conversion coupling** — if `optimization_goal: OFFSITE_CONVERSIONS` or `objective: OUTCOME_SALES`, `pixel_id`, `custom_event_type`, and every `ads[].conversion_domain` (hostname only, no scheme or path) are required
3. **Creative asset** — exactly one of `image:`, `images:`, `video:`, or `post_id:` per creative. A media file must exist on disk. `images` needs `square` (1:1), `feed` (4:5), and `story` (9:16), plus an Instagram user id. `post_id` is `PAGEID_POSTID`, or a post id with `page_id` set. Scaling campaigns require `post_id`. Files named `*_1x1`, `*_4x5`, and `*_9x16` with the same prefix must be declared as one `images` creative.
4. **Image dimensions** — short side at least 1080, aspect ratio from 9:16 through 1.91:1. Square, 4:5, and 9:16 belong on the same ad when they are the same concept. File size at most 30MB.
5. **Video dimensions** — short side at least 1080 if `ffprobe` is available (optional check)
5a. **Role** — `campaign.role`, when set, is `sandbox`, `scaling`, or `tof`. A sandbox ad set needs `persona`, `angle`, and `offer`, and 3 to 5 ads.
5c. **Goals alignment** — when `goals.yaml` optimization `action_type` is `purchase`, the campaign must use `OUTCOME_SALES`, `OFFSITE_CONVERSIONS`, and `PURCHASE`.
5b. **Landing** — `landing.url` is https, `landing.mobile_load_ms` is under 3000, and `landing.message_match` is true. Each new creative `link_url` matches `landing.url`. LPV/click of at least 80% is checked later by `bin/report`.
6. **Page ID** — every `creatives[].page_id` must be set
7. **Creative refs** — every `ads[].creative_ref` must match a `creatives[].name`
8. **Enums** — `objective`, `cta`, and `custom_event_type` must be the uppercase values above
9. **Country codes** — ISO 2-letter, uppercase
10. **EU/EEA delivery** — if `countries` includes any of AT, BE, BG, HR, CY, CZ, DK, EE, FI, FR, DE, GR, HU, IE, IS, IT, LI, LT, LU, LV, MT, NL, NO, PL, PT, RO, SE, SI, SK, ES, both `dsa_beneficiary` and `dsa_payor` are required
11. **Special ad categories** — omitted means `NONE`. Unknown categories fail. `NONE` cannot be combined with another category. Housing, employment, credit, and financial products and services cannot restrict age or gender, cannot exclude locations, cannot use ZIP or neighborhood targeting, and a city radius must be at least 15 miles or 25 kilometers in the US and Canada, or 15 kilometers in Europe. `ISSUES_ELECTIONS_POLITICS` is refused because CLI 1.3.1 cannot send `special_ad_category_country`.
12. **App promotion** — `OUTCOME_APP_PROMOTION` or `APP_INSTALLS` needs `promoted_object.application_id` and an `https://` `object_store_url`.
13. **Marketplace side** — when `goals.yaml` mode is `marketplace`, `campaign.side` must be `supply` or `demand`.

---

## State file format

`state.json` captures final IDs. For the full event timeline, see `launch.log` (schema: [05-launch-log-schema.md](05-launch-log-schema.md)).

```json
{
  "spec_path": "clients/acme-co/campaigns/summer-sale-jul26/campaign.yaml",
  "ad_account_id": "act_XXXXXXXXXXXXXXXXX",
  "started_at": "2026-07-02T10:00:00Z",
  "completed_at": "2026-07-02T10:02:14Z",
  "campaign": { "name": "...", "id": "120249xxxxxx", "command": "...", "created_at": "..." },
  "adset": { "name": "...", "id": "120249xxxxxx", "command": "...", "created_at": "..." },
  "creatives": [{ "name": "Feed_V1", "id": "...", "command": "...", "created_at": "..." }],
  "ads": [{ "name": "Ad_V1", "creative_id": "...", "id": "...", "command": "...", "created_at": "..." }]
}
```

**Resumability:** if a step already has an `id` in `state.json`, `scripts/launch-campaign.sh` skips it.

## Goals

`bin/report` reads `campaigns/<slug>/goals.yaml` when that file exists, otherwise `clients/<client>/goals.yaml`. `goals.md` stays the prose.

```yaml
mode: dtc                         # dtc | b2b | marketplace
target_cpa: 2.50                  # dollars. Keep/cut hurdle. Falls back to success.target_cost.
gross_margin: 0.60                # break-even ROAS = 1 / gross_margin
target_mer: 3.0
ftir_floor: 0.60
success:
  name: Cost per landing page view
  action_type: landing_page_view   # insights name, not LANDING_PAGE_VIEWS
  target_cost: 2.50                 # dollars, same unit as insights spend
optimization:
  name: Link click
  action_type: link_click
```

For `mode: b2b`, also set `lead.action_type` and `qualified.action_type`. The report prints raw leads and cost per qualified lead.

For `mode: marketplace`, set `take_rate`, and record `fill_rate` from marketplace operations. The campaign sets `side` to `supply` or `demand`. The report prints completed transactions, GMV, contribution, fill rate, and the markets on the campaign. An unknown mode is refused.

---

## CLI mapping

| Spec field | CLI flag |
| --- | --- |
| `ad_account_id` | `meta ads --ad-account-id act_XXX` |
| `campaign.name` | `meta ads campaign create --name` |
| `campaign.objective` | `--objective` |
| `campaign.special_ad_categories` | `--special-ad-categories` (defaults to `NONE`) |
| `campaign.daily_budget_cents` | `--daily-budget` (blocked by `bin/meta` when above the daily ceiling) |
| `adset` parent | `--campaign-id` (not a positional argument) |
| `adset.optimization_goal` | `--optimization-goal` |
| `adset.countries` | `--targeting-countries`, unless cities or targeting are set |
| `adset.cities` / `adset.targeting` | `--targeting` JSON, including `geo_locations` |
| `adset.promoted_object` | `--promoted-object` JSON |
| `adset.custom_event_type` | `--custom-event-type` |
| `adset.dsa_beneficiary` / `adset.dsa_payor` | `--dsa-beneficiary` / `--dsa-payor` |
| `creatives[].cta` | `--call-to-action` |
| `creatives[].image` | `--image` |
| `creatives[].images` | upload hashes, then `--asset-feed-spec` and `--instagram-user-id` |
| `creatives[].link_url` tracking | `--url-tags` (UTMs are not written into `link_url`) |
| `ads[].conversion_domain` | `ad create --adset-id … --conversion-domain` |

Correct invocation order:

```bash
meta -o json --no-input ads --ad-account-id act_XXX campaign create \
  --name "..." --objective OUTCOME_SALES --daily-budget 5000 --status PAUSED
```

Pipe the JSON through `bin/meta-id` to print the new id.

---

## Known CLI quirks

1. **`-o json` is a top-level flag** — before the subcommand, not after
2. **`--ad-account-id` is on the `ads` group** — not top-level
3. **JSON responses are arrays** — `bin/meta-id` prints the id. It exits non-zero when the id is missing.
4. **Human-readable lines precede JSON** — strip non-JSON lines before piping to `jq`
5. **New ads show `effective_status: IN_PROCESS`** — review queue; `status` is still `PAUSED`
6. **CBO bid strategy** — omitting `--bid-strategy` on a budgeted campaign defaults to `LOWEST_COST_WITHOUT_CAP`. Do not patch it through Graph.
7. **No `--breakdown ad`** — `insights get` breakdowns are `age`, `gender`, `country`, `publisher_platform`, `device_platform`, `platform_position`, `impression_device`. Loop per ad with `--ad-id`.
8. **No `maximum` date preset** — lifetime insights use `--since` with no `--until`
9. **Creates take flags, updates take a positional ID** — `adset create --campaign-id`, `ad create --adset-id`; `campaign update CAMPAIGN_ID` still takes the ID as an argument
10. **Out-of-band Graph calls use v26.0** — the version bundled with meta-ads 1.3.1 (`facebook-business` 26.0.4)