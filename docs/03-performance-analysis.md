# Performance analysis

How to judge a live campaign. Decisions follow spend and the business result. They do not follow the calendar.

`bin/report` and `scripts/week.sh` only read. They never pause or start a campaign. A person does that.

## Files

| File | Purpose |
| --- | --- |
| `clients/<client>/goals.yaml` | Success event, target CPA, mode, MER inputs, FTIR floor |
| `clients/<client>/campaigns/<slug>/goals.yaml` | Optional override for one campaign |
| `clients/<client>/campaigns/<slug>/insights/<date>/` | Snapshot from `pull-insights.sh` |
| `insights/<date>/readout.md` | The note `bin/report` writes |

Keep the optimization metric and the success metric separate. Meta learns on the optimization event. The business is judged on the success event. Never compare the optimization cost to the success target.

## Pull the snapshot

```bash
./scripts/week.sh your-client
./scripts/pull-insights.sh your-client your-slug
./bin/report your-client your-slug
```

`pull-insights.sh` saves `recent-7d`, `prior-7d`, and `decision-summary`. The decision file is spend to date through four days before the snapshot, so the last 72 hours stay out of the keep or cut call. Those 72 hours are the three calendar days ending yesterday. Conversions in that window are still arriving.

If Ads Manager shows first-time impression ratio, save it as `insights/<date>/ftir.json`:

```json
{"ftir": 0.64}
```

## Metric hierarchy

Judge the account on blended numbers:

- **MER** — blended revenue / blended spend
- **Blended CAC** — blended spend / new customers
- **Incrementality** — holdout or geo test, when you have one

Platform ROAS is a delivery clue. It is not the success metric.

For B2B and lead gen, judge **cost per qualified lead** and closed-won deals. Raw form fills are the optimization count, not the result. Set `mode: b2b` in `goals.yaml` and name both events.

For a marketplace, set `mode: marketplace` and put `campaign.side` on the campaign as `supply` or `demand`. Judge completed transactions, contribution after the take rate, fill rate, and density in each market. Keep the two sides in separate campaigns. An unknown mode is refused.

Break-even ROAS is `1 / gross_margin`. A 60% margin breaks even at 1.67.

## Keep or cut

Judge a test ad set once it has spent **3x target CPA**. Ignore the most recent 72 hours.

| Results after 3x target CPA, last 72 hours excluded | Call |
| --- | --- |
| 3 or more | **KEEP -> PROMOTE TO SCALING**. Move the winning Post ID into Scaling. |
| 2 | **EXTEND +1x CPA**. Let it spend one more target CPA, then judge again. After that extra spend, 3 or more results keep it. Fewer results cut it. |
| 0 or 1 | **CUT**. A person may pause it. |

This call is for a sandbox test. A Scaling campaign is already the winner set. A top-of-funnel campaign is judged on FTIR.

`target_cpa` in `goals.yaml` is the hurdle. If it is omitted, `success.target_cost` is used.

Do not edit a winner in place. Add the next creative beside it.

## Breakdown effect

Never pause the highest-spend ad in an ad set just because a low-spend ad shows a better ROAS or CPA. Meta often gives the weaker ad the leftover auctions.

Pause a starved ad, or duplicate the top spender into its own test. `bin/report` warns before that comparison.

## Fatigue

Never pause on frequency alone.

Treat an ad as fatigued when cost per result climbs toward **2x its normal baseline**. Check first-time impression ratio beside that cost. A high frequency with a stable cost is not a cut.

## Scaling and edits

- Scale a budget by no more than **+20% every 1 to 3 days**.
- Prefer horizontal scaling: a new concept, persona, angle, or offer.
- A vertical budget jump is the last move, and it still respects the +20% step and the client ceiling.
- After a change, wait at least 3 days before judging it. The last 72 hours stay out of the decision window.

## Weekly loop

Run this once a week. Queue at most one or two changes.

1. Read blended health: MER, blended CAC, and any holdout. If the business is off, do not "fix" it with platform ROAS.
2. Check spend pacing against the planned budget.
3. Drop the last 72 hours. Use spend to date through the decision date.
4. Apply the 3x CPA keep or cut rule to each test ad set.
5. Promote winning Post IDs into Scaling. Launch them paused. A person starts them.
6. Check FTIR. The floor is 60% unless `ftir_floor` says otherwise. If FTIR is low, add prospecting before raising budget.
7. Diagnose the metric pair. High CTR with low CVR is usually the page. Low CTR with strong CVR is usually the hook. See [benchmarks-and-diagnostics.md](benchmarks-and-diagnostics.md).
8. Queue one or two changes. Not a rewrite of the account.
9. Log what changed, and why, in `ops.log`.
10. Wait at least 3 days before judging those changes.

## What the report prints

Spend, results, and cost against the target. The prior week. Spend to date with the last 72 hours left out. The keep or cut call. LPV/click against 80%. FTIR when the snapshot has it. Blended MER when `blended_revenue` and `blended_spend` are set. For `mode: b2b`, raw leads and cost per qualified lead. For `mode: marketplace`, the side, completed transactions, GMV, contribution, fill rate, and the markets on the campaign.

## Related

- [new-campaign-playbook.md](new-campaign-playbook.md) — Sandbox, Scaling, and prospecting
- [marketplace-playbook.md](marketplace-playbook.md) — supply and demand on the same launcher
- [benchmarks-and-diagnostics.md](benchmarks-and-diagnostics.md) — metric pairs and signal health
- [SAFETY.md](../SAFETY.md) — paused creates, ceilings, human-only start and pause
