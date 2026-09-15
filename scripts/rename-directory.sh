#!/bin/bash
# Inspect, relocate, or verify a checkout using an explicit preservation manifest.
# Run --help for the plan/apply/verify commands. Planning never moves a checkout.
set -euo pipefail
script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec python3 "$script_dir/relocate_workspace.py" "$@"
