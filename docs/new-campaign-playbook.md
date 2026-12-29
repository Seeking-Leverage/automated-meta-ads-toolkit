# New Campaign Playbook

Launch one campaign in the three-campaign account. Every create stays paused. A person starts it in Ads Manager.

## Account spine

| Role | `campaign.role` | Budget | What lives there |
| --- | --- | --- | --- |
| Sandbox | `sandbox` | About 25% of spend, CBO | Tests. Tag the ad set with `persona`, `angle`, and `offer`. Run 3 to 5 ads. Change one variable at a time. |
| Scaling | `scaling` | CBO | Proven winners, promoted by existing `post_id` so likes, comments, and learning stay on the post. |
| Top of funnel | `tof` | Enough to keep FTIR above 60% | Prospecting. |

Under about $1,000/day, do not run a separate retargeting campaign. Above that, keep retargeting under 10% of spend.

One folder is one campaign and one ad set. Sandbox, Scaling, and prospecting are three folders.

## Before you start

- Creative: square, 4:5, and 9:16 of the same concept go on one ad. Short side at least 1080. Static, Reels, and founder video can share an ad set.
- If `goals.yaml` optimizes for purchase, the campaign objective is `OUTCOME_SALES` and the ad set optimizes `PURCHASE`.
- Copy, headline, destination URL, and CTA
- Landing page measured on mobile: load under 3 seconds, and the page matches the ad
- Client `.env` with token, ad account, page, and pixel
- `goals.yaml` with the success event and `target_cpa`

## Step 1: Scaffold

```
/scaffold-meta-campaign <client> <slug>
```

Or create `clients/<client>/campaigns/<slug>/` with `images/`, `videos/`, and `insights/`.

## Step 2: Write campaign.yaml

Follow [04-campaign-spec-schema.md](04-campaign-spec-schema.md).

Set `campaign.role`. On a sandbox ad set, set `persona`, `angle`, and `offer`. Set `campaign.special_ad_categories`. Use `NONE` unless the ads are regulated. A marketplace campaign also sets `campaign.side` to `supply` or `demand`. See [marketplace-playbook.md](marketplace-playbook.md). Record the landing check:

```yaml
landing:
  url: https://yourdomain.com/landing-page
  mobile_load_ms: 1800
  message_match: true
```

A Scaling creative uses the winner's post, not a new upload:

```yaml
campaign:
  role: scaling
creatives:
  - name: "Winner_Post"
    post_id: "123456789012345_987654321098765"
```

## Step 3: Add assets

Put images in `images/` and video in `videos/`. The path must match `campaign.yaml`. A `post_id` creative needs no file. When one concept has `*_1x1`, `*_4x5`, and `*_9x16` files, declare them on one creative with `images.square`, `images.feed`, and `images.story`.

## Step 4: Check, then launch paused

```bash
./bin/check your-client my-campaign-slug
./scripts/launch-campaign.sh --confirm your-client my-campaign-slug
```

The check creates nothing. The launch creates the campaign, ad set, creatives, and ads with `--status PAUSED`. It resumes from `state.json`.

## Step 5: Review, then start it yourself

Follow [02-review-and-launch.md](02-review-and-launch.md). Start the campaign in Ads Manager. This repo cannot set `ACTIVE`.

## Step 6: Judge on spend, not on day 7

```bash
./scripts/week.sh your-client
```

Read [03-performance-analysis.md](03-performance-analysis.md). Keep or cut when the ad set has spent 3x target CPA, ignoring the last 72 hours. Promote a winner by Post ID into Scaling.

## Step 7: Pause only if you decide to

An agent may recommend a pause. It must not run the script. From your own terminal:

```bash
./scripts/pause-campaign.sh your-client my-campaign-slug
```

## Common mistakes

| Mistake | Consequence |
| --- | --- |
| Judging the last 72 hours | Conversion lag looks like a failed test |
| Pausing the top-spend ad because a cheap ad looks better | Breakdown effect. The cheap ad was getting leftover auctions. |
| Editing a winner in place | The post loses its learning and social proof |
| Raising budget more than 20% | The ad set re-enters a noisy learning period |
| Launching a page that loads in 4 seconds on mobile | Clicks do not become landing page views |
