#!/usr/bin/env bash
# Create the paused campaign from campaign.yaml.
# Usage: scripts/launch-campaign.sh --dry-run|--confirm <client> <slug>
set -euo pipefail
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/launch-campaign.py" "$@"
