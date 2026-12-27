# Benchmarks and diagnostics

Lookup table for the weekly loop. These are reading rules, not automatic pauses.

## Metric pairs

| What you see | Likely cause | What to do |
| --- | --- | --- |
| High CTR, low CVR | Landing page or message mismatch | Check mobile load under 3s, and that the page repeats the ad's offer. |
| Low CTR, strong CVR | Weak hook | Keep the offer. Test a new first line or first frame. |
| High CPM, low frequency | Audience and creative look like everything else in the auction | New concept, not a higher bid. |
| Cost per result near 2x baseline | Fatigue | Check FTIR. Add a new creative beside the winner. Do not edit the winner in place. |
| High frequency, stable cost | Not fatigue by itself | Leave it. Frequency alone is not a pause reason. |
| Top-spend ad has a worse CPA than a cheap low-spend ad | Breakdown effect | Do not pause the top spender for that comparison. |
| LPV/click under 80% | Slow page, broken click, or a mismatch | Fix the page before buying more traffic. |
| FTIR under 60% | Prospecting is not reaching new people | Put budget into the top-of-funnel campaign. |
| Platform ROAS up, MER flat | Attribution, not the business | Trust MER, blended CAC, and the holdout. |
| Raw leads up, qualified leads flat | Form fills are not the sale | Judge cost per qualified lead and closed-won deals. |
| Demand ads spend, completed transactions stay flat | The other side is thin, or the market is not dense | Check fill rate and the matching supply campaign. Do not scale demand into an empty market. |
| One city converts, another does not | Density is local | Judge each market. Do not average a thin city with a dense one. |

## Signal health

| Check | Pass |
| --- | --- |
| Pixel and Conversions API | Both send the event, and Events Manager shows them deduplicated |
| Event match quality | EMQ at least 8 on the optimization event |
| Optimization volume | About 50 optimization events per week |
| B2B | CRM sends Qualified Lead through the Conversions API, separate from the raw Lead |
| Marketplace | Completed transaction is the success event. Take rate and fill rate are recorded in `goals.yaml`. Supply and demand are separate campaigns. |
| Landing page | Mobile load under 3 seconds, message match, LPV/click at least 80% |

`bin/check` reads the landing numbers you record in `campaign.yaml`. It does not open the page. Measure mobile load yourself, then write `landing.mobile_load_ms` and `landing.message_match`.

## Account shape

| Campaign | Budget | Job |
| --- | --- | --- |
| Sandbox | About 25% | Test persona x angle x offer. 3 to 5 ads. Change one variable at a time. |
| Scaling | The proven remainder | Winners only, promoted by Post ID so the social proof stays. |
| Top of funnel | Enough to hold FTIR above 60% | Prospecting. |

Under about $1,000/day, skip a standalone retargeting campaign. Above that, keep retargeting under 10% of spend.
