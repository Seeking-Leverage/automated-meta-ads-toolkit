#!/usr/bin/env bash
# Read-only client check: token, account, page, pixel, ceilings, CLI version.
# Usage: scripts/doctor.sh <client> [--offline]
set -euo pipefail
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/doctor.py" "$@"
