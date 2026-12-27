# Marketplace playbook

A marketplace uses the same launcher as a consumer or B2B client. Creates stay paused. A person starts the campaign in Ads Manager. This page is the readout and the campaign shape.

## Two sides, two campaigns

Supply and demand are different businesses. Put them in separate campaign folders.

| Side | `campaign.side` | What the ads are buying |
| --- | --- | --- |
| Demand | `demand` | Buyers, renters, or requesters who complete a transaction |
| Supply | `supply` | Sellers, hosts, or providers who make the market fillable |

Do not mix sides in one ad set. A cheap supply signup does not prove demand, and a cheap demand click does not prove the market can fill.

## Goals

```yaml
mode: marketplace
take_rate: 0.15
fill_rate: 0.72
fill_rate_floor: 0.80
target_cpa: 25
success:
  name: Cost per completed transaction
  action_type: purchase
  target_cost: 25
optimization:
  name: Link click
  action_type: link_click
```

`success.action_type` is the completed transaction, not the click. Keep the optimization event separate from that success event.

`take_rate` is the marketplace's share of GMV. Contribution is GMV times take rate. `fill_rate` comes from marketplace operations. Meta does not know whether a request found supply.

## What the report judges

`bin/report` prints:

- the side
- completed transactions and cost each
- GMV, when the snapshot has purchase value
- contribution, when GMV and take rate are both present
- fill rate against the floor, when you recorded it
- the countries on the campaign, with a reminder to judge density per market

The keep or cut call still uses spend to date, with the last 72 hours left out. A sandbox demand test still needs 3x target CPA before KEEP, EXTEND, or CUT.

## Density

A thin city and a dense city are different businesses. Launch one market, or a small set of markets that share density. Do not scale demand spend into a market whose fill rate is under the floor.

City targeting uses a Meta location key:

```yaml
adset:
  countries: [US]
  cities:
    - key: "2420379"
      radius: 15
      distance_unit: mile
```

Housing, employment, and financial ads have a larger minimum radius. `bin/check` applies that floor.

## Launch

The launch path does not change:

```bash
./bin/check your-client demand-austin
./scripts/launch-campaign.sh --confirm your-client demand-austin
```

Start the paused campaign yourself in Ads Manager. Pause from your own terminal with `scripts/pause-campaign.sh`.
