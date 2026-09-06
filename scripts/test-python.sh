#!/usr/bin/env bash
#
# Run the Python test suites (the character module and its bake package, the
# world package, and the art validator) under a local gate. This is what
# `scripts/test.sh --python` calls after the Swift suite; it also runs
# standalone.
#
# Creates `.venv` (gitignored, not committed) if it does not already exist
# and installs the pinned requirements from `tools/character/requirements.txt`
# and `tools/world/requirements.txt` into it. `tools/art` has no requirements
# of its own -- its tests import `ironroad_character` and `numpy`, both
# already on the venv from the character install.
#
# Each suite runs from inside its own package directory rather than the repo
# root: `tools/character/tests` and `tools/world/tests` both define a
# top-level `tests` package, so a single `pytest` invocation from the repo
# root would collide the two.
#
# `IRONROAD_FAST=1` is exported by default. The character conformance suite
# (`tools/character/tests/test_conformance.py`) reads it to skip its slow
# garment corner x clip x frame (T-ANM-07) matrix; that suite, and
# `test_validate_smoke.py` which re-runs it, are excluded from the default
# run entirely, because together they take about 30 minutes even with the
# matrix skipped. Pass `--full` to include both files uncut -- expect about
# 30 minutes, and this script says so before it starts.
#
# The art suite's Blender-driven test (`test_blender_rig.py`) skips itself
# when Blender is not installed at `$IRONROAD_BLENDER` or the default
# `/Applications/Blender.app/...` path; that is not a gate failure.
#
# Usage: ./scripts/test-python.sh [--full]

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

full=0
case "${1-}" in
    --full)
        full=1
        ;;
    "")
        ;;
    *)
        echo "usage: $0 [--full]" >&2
        exit 1
        ;;
esac

venv="$repo_root/.venv"
if [ ! -d "$venv" ]; then
    echo "note: creating $venv" >&2
    python3 -m venv "$venv"
fi

pip="$venv/bin/pip"
pytest="$venv/bin/pytest"

echo "note: installing tools/character and tools/world requirements into $venv" >&2
"$pip" install --upgrade pip
"$pip" install -r "$repo_root/tools/character/requirements.txt"
"$pip" install -r "$repo_root/tools/world/requirements.txt"

if [ "$full" -eq 1 ]; then
    echo "note: --full runs tests/test_conformance.py and tests/test_validate_smoke.py" >&2
    echo "      in full (the garment T-ANM-07 matrix included) -- about 30 minutes." >&2
    unset IRONROAD_FAST
else
    export IRONROAD_FAST=1
fi

log_dir="$(mktemp -d)"
trap 'rm -rf "$log_dir"' EXIT

total=0
all_ok=1

# Runs one suite from inside its own directory, streams its output, adds its
# "N passed" count (0 if none) to the running total, and records whether it
# passed -- without aborting the script, so a red suite still lets the
# remaining suites run and report their own counts. The overall exit code
# reflects every suite, not just the first to fail.
run_suite() {
    local label="$1" dir="$2"
    shift 2
    local log="$log_dir/$label.log"
    echo "== $label ==" >&2
    if ( cd "$repo_root/$dir" && "$pytest" "$@" ) 2>&1 | tee "$log"; then
        :
    else
        all_ok=0
    fi
    local summary
    summary="$(tail -n 1 "$log")"
    local n
    n="$(printf '%s\n' "$summary" | grep -oE '[0-9]+ passed' | grep -oE '[0-9]+' || true)"
    n="${n:-0}"
    echo "note: $label: $summary" >&2
    total=$((total + n))
}

if [ "$full" -eq 1 ]; then
    run_suite character-tests tools/character tests -q
else
    run_suite character-tests tools/character tests -q \
        --ignore=tests/test_conformance.py --ignore=tests/test_validate_smoke.py
fi
run_suite character-tests_bake tools/character tests_bake -q
run_suite world-tests tools/world tests -q
run_suite art-tests tools/art tests -q

echo "python gate: $total passed"
if [ "$all_ok" -eq 0 ]; then
    echo "python gate: FAILED -- see the suite output above" >&2
    exit 1
fi
