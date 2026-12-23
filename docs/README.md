# Documentation

## Start here

| Doc | Audience | Purpose |
| --- | --- | --- |
| **[../README.md](../README.md)** | Anyone new | Install, one client, the check, a paused launch, start in Ads Manager |
| **[../SAFETY.md](../SAFETY.md)** | Anyone about to spend | Ceiling, paused creates, human-only start and pause |
| [self-service-setup.md](self-service-setup.md) | Anyone cloning the public repo | Longer path, Linux/WSL notes, private-repo workflow |
| [getting-started.md](getting-started.md) | Experienced operators | Shorter setup: prerequisites → Business Manager → first client → first command |
| [clients/README.md](../clients/README.md) | Agencies with multiple clients | Adding clients, folder structure, rules |

## Workflows

| Doc | Purpose |
| --- | --- |
| [new-campaign-playbook.md](new-campaign-playbook.md) | End-to-end launch workflow (scaffold → launch → review) |
| [marketplace-playbook.md](marketplace-playbook.md) | Supply and demand campaigns on the shared launcher |
| [01-campaign-setup-guide.md](01-campaign-setup-guide.md) | Manual CLI walkthrough (alternative to launch skill) |
| [02-review-and-launch.md](02-review-and-launch.md) | Pre-activation checklist — review before spending |
| [03-performance-analysis.md](03-performance-analysis.md) | Keep/cut rules, fatigue, scaling, and the weekly loop |
| [benchmarks-and-diagnostics.md](benchmarks-and-diagnostics.md) | Metric pairs, signal health, and the three-campaign split |

## Reference

| Doc | Purpose |
| --- | --- |
| [HARNESS.md](HARNESS.md) | Architecture, design decisions, CLI quirks |
| [04-campaign-spec-schema.md](04-campaign-spec-schema.md) | `campaign.yaml` schema, enums, validation rules |
| [05-launch-log-schema.md](05-launch-log-schema.md) | `launch.log` / `ops.log` event schema |
| [scripts/README.md](../scripts/README.md) | `pause-campaign.sh`, `pull-insights.sh` |

## Agent skills

Located in `.claude/skills/`:

| Skill | Invocation |
| --- | --- |
| `scaffold-meta-campaign` | `/scaffold-meta-campaign <client> <slug>` |
| `launch-meta-campaign` | `/launch-meta-campaign <client> <slug>` |

Invocation rules: `.claude/rules/meta-ads.md`

## Example campaign

See `clients/example-client/campaigns/example-traffic-jul26/` for a ready-to-customize folder with `campaign.yaml`, images, and insights structure.