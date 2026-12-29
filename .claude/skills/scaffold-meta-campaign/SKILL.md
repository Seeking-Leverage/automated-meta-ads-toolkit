---
name: scaffold-meta-campaign
description: Scaffold a new Meta Ads campaign folder with starter campaign.yaml under clients/<client>/campaigns/<slug>/
---

# Scaffold Meta Campaign Skill

Creates `clients/<client>/campaigns/<slug>/` with a starter `campaign.yaml` and subdirectories `images/`, `videos/`, and `insights/`. Local files only — no CLI writes.

## Inputs

- **Client** (required) — folder name under `clients/` (e.g. `acme-co`)
- **Slug** (required) — kebab-case campaign identifier (e.g. `summer-sale-jul26`)

If either is missing, ask the user.

Validate slug: `^[a-z0-9][a-z0-9-]*$`. Reject if `clients/<client>/campaigns/<slug>/` already exists.

## Steps

1. **Verify client exists:** `clients/<client>/.env` must exist (user should have copied from `.env.example`). If missing, tell them to follow [docs/getting-started.md](../../../docs/getting-started.md) Step 5.

2. **Read client defaults** from `clients/<client>/.env` (if set):
   - `META_ADS_ACCOUNT_ID`
   - `META_PAGE_ID`
   - `META_PIXEL_ID`

3. **Create folder structure:**

   ```
   clients/<client>/campaigns/<slug>/
   ├── images/
   ├── videos/
   ├── insights/.gitkeep
   └── campaign.yaml
   ```

4. **Write `campaign.yaml`** from the template below, substituting:
   - `<CLIENT>` → client name
   - `<SLUG>` → slug
   - `<SLUG_UPPER>` → slug uppercased, hyphens → underscores
   - Defaults from `.env` where available; otherwise placeholder comments

5. **Report to the user:**
   - Path to `campaign.yaml`
   - Paths to drop creatives: `images/feed-v1.jpg`, `images/feed-v2.jpg`, and `images/reel-v3.jpg`
   - Next steps: edit copy, add image, run `/launch-meta-campaign <client> <slug>`

## Template — `campaign.yaml`

```yaml
# Meta Ads campaign spec — see docs/04-campaign-spec-schema.md

ad_account_id: <FROM_CLIENT_ENV_OR_act_XXXXXXXXX>

campaign:
  name: "<YYYYMMDD>_<CLIENT>_<purpose>_<geo>_<month><year>"
  role: sandbox
  objective: OUTCOME_TRAFFIC
  daily_budget_cents: 5000   # 5000 = $50/day — adjust for real launches
  special_ad_categories: [NONE]
  # side: demand             # required when goals.yaml mode is marketplace: supply | demand

adset:
  name: "<YYYYMMDD>_<CLIENT>_Broad_US_V1"
  persona: "<PERSONA>"
  angle: "<ANGLE>"
  offer: "<OFFER>"
  optimization_goal: LANDING_PAGE_VIEWS
  billing_event: IMPRESSIONS
  countries: [US]
  # If goals.yaml optimizes for purchase, use OUTCOME_SALES, OFFSITE_CONVERSIONS,
  # pixel_id, custom_event_type PURCHASE, and conversion_domain on each ad.
  # EU/EEA countries need dsa_beneficiary and dsa_payor.

creatives:
  - name: "Feed_V1"
    image: images/feed-v1.jpg
    page_id: "<FROM_CLIENT_ENV_OR_YOUR_PAGE_ID>"
    body: |
      <PRIMARY TEXT — hook + value prop + CTA, ~125 chars>
    title: "<HEADLINE — ~40 chars>"
    link_url: https://yourdomain.com/landing-page
    cta: LEARN_MORE
  - name: "Feed_V2"
    image: images/feed-v2.jpg
    page_id: "<FROM_CLIENT_ENV_OR_YOUR_PAGE_ID>"
    body: |
      <SECOND PRIMARY TEXT>
    title: "<SECOND HEADLINE>"
    link_url: https://yourdomain.com/landing-page
    cta: LEARN_MORE
  - name: "Reel_V3"
    image: images/reel-v3.jpg
    page_id: "<FROM_CLIENT_ENV_OR_YOUR_PAGE_ID>"
    body: |
      <THIRD PRIMARY TEXT>
    title: "<THIRD HEADLINE>"
    link_url: https://yourdomain.com/landing-page
    cta: LEARN_MORE

landing:
  url: https://yourdomain.com/landing-page
  mobile_load_ms: 1800
  message_match: true

ads:
  - name: "Ad_V1"
    creative_ref: "Feed_V1"
  - name: "Ad_V2"
    creative_ref: "Feed_V2"
  - name: "Ad_V3"
    creative_ref: "Reel_V3"

# UTM params are passed as --url-tags by launch-meta-campaign — do not add them here.
```

## Naming convention

The template uses `YYYYMMDD_Client_Purpose_Geo_MonthYear` as an **example** convention. Teams can adopt their own — the launch skill does not enforce a prefix.

## After scaffolding

Tell the user, in order:

1. Drop creatives at `images/feed-v1.jpg`, `images/feed-v2.jpg`, and `images/reel-v3.jpg`. Short side at least 1080. Square, 4:5, and 9:16 are allowed in the same ad set. A `video:` path works the same way.
2. Edit `campaign.yaml`: replace placeholders, adjust budget, verify IDs
3. Run `./bin/check <client> <slug>` and fix every line it prints
4. Run `/launch-meta-campaign <client> <slug>`

Do **not** run the launch skill from here — scaffold and launch are separate steps.

## Don'ts

- No `meta ads` write commands — local files only
- No auto-generated marketing copy — that's a human judgment call
- Never clobber an existing campaign folder