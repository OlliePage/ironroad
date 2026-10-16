#!/usr/bin/env bash
# Shared lifecycle admission preserves native outcome and owns finalization.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec "${IRONROAD_LIFECYCLE_PYTHON:-python3}" -I -S -B \
  "$root/tools/qa/lifecycle_adapter.py" --entry fight "$@"
