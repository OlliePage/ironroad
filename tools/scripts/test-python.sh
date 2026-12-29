#!/usr/bin/env bash
#
# Run the Python test suites (the character module and its bake package, the
# world package, and the art validator) under a local gate. This is what
# `tools/scripts/test.sh --python` calls after the Swift suite; it also runs
# standalone.
#
# Creates `.venv` (gitignored, not committed) on the pinned Python 3.11 if it
# does not already exist, rebuilds it if it was made on another Python,
# and installs the pinned requirements from `tools/character/requirements.txt`
# and `tools/world/requirements.txt` into it. `tools/art` has no requirements
# of its own -- its tests import `ironroad_character` and `numpy`, both
# already on the venv from the character install. Install only touches the
# network (pip resolving and downloading from PyPI) when the venv is new or
# a requirements file's content changed since the last install, tracked by a
# checksum stamp at `.venv/.requirements-stamp`; otherwise the gate runs
# offline and does not die if the network is unreachable.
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
# Usage: ./tools/scripts/test-python.sh [--full]

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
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

# The character contract (§11.6) pins Python 3.11 on major.minor and the
# world contract (§11.4) inherits the pin. Every golden manifest records it
# and its fingerprint covers it, so a venv on any other Python fails
# T-MAN-02 and W-MAN-01 however correct the code is. The venv is therefore
# built from a 3.11 interpreter, never from whatever `python3` resolves to,
# and one made on another Python is rebuilt. `--system` stops uv answering
# with this repository's own `.venv`.
python_pin="3.11"
venv="$repo_root/.venv"

find_pinned_python() {
    if command -v "python$python_pin" >/dev/null 2>&1; then
        command -v "python$python_pin"
    elif command -v uv >/dev/null 2>&1 && uv python find --system "$python_pin" 2>/dev/null; then
        :
    else
        echo "error: Python $python_pin is not installed; install it with" >&2
        echo "       'uv python install $python_pin' (or 'brew install python@$python_pin') and rerun." >&2
        return 1
    fi
}

venv_python=""
if [ -x "$venv/bin/python" ]; then
    venv_python="$("$venv/bin/python" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null || true)"
fi

venv_created=0
if [ ! -d "$venv" ]; then
    python="$(find_pinned_python)"
    echo "note: creating $venv on Python $python_pin ($python)" >&2
    "$python" -m venv "$venv"
    venv_created=1
elif [ "$venv_python" != "$python_pin" ]; then
    python="$(find_pinned_python)"
    echo "note: $venv is on Python ${venv_python:-unknown}, not the pinned $python_pin; rebuilding it from $python" >&2
    "$python" -m venv --clear "$venv"
    venv_created=1
fi

pip="$venv/bin/pip"
pytest="$venv/bin/pytest"

# Only touches the network (pip install, which resolves and downloads from
# PyPI) when the venv is new or a requirements file actually changed, so the
# gate does not hit the network -- and die if it cannot reach it -- on every
# invocation. The stamp holds a checksum of both requirements files' content,
# not their mtimes, so touching a file without changing it does not trigger
# a reinstall.
req_character="$repo_root/tools/character/requirements.txt"
req_world="$repo_root/tools/world/requirements.txt"
stamp="$venv/.requirements-stamp"

checksum_of() {
    if command -v shasum >/dev/null 2>&1; then
        cat "$@" | shasum -a 256 | cut -d' ' -f1
    else
        cat "$@" | sha256sum | cut -d' ' -f1
    fi
}

wanted_checksum="$(checksum_of "$req_character" "$req_world")"
current_checksum=""
if [ -f "$stamp" ]; then
    current_checksum="$(cat "$stamp")"
fi

if [ "$venv_created" -eq 1 ] || [ "$wanted_checksum" != "$current_checksum" ]; then
    echo "note: installing tools/character and tools/world requirements into $venv" >&2
    "$pip" install -r "$req_character"
    "$pip" install -r "$req_world"
    printf '%s\n' "$wanted_checksum" > "$stamp"
else
    echo "note: requirements unchanged since the last install; skipping pip (no network touched)." >&2
fi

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
total_failed=0
all_ok=1

# Runs one suite from inside its own directory, streams its output, adds its
# "N passed"/"N failed" counts (0 if absent) to the running totals, and
# records whether it passed -- without aborting the script, so a red suite
# still lets the remaining suites run and report their own counts. The
# overall exit code reflects every suite, not just the first to fail.
# The per-suite count line and the final headline share one stream (stdout)
# so a failure is never split across streams from what actually failed.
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
    local n nf
    n="$(printf '%s\n' "$summary" | grep -oE '[0-9]+ passed' | grep -oE '[0-9]+' || true)"
    n="${n:-0}"
    nf="$(printf '%s\n' "$summary" | grep -oE '[0-9]+ failed' | grep -oE '[0-9]+' || true)"
    nf="${nf:-0}"
    echo "python gate: $label: $summary"
    total=$((total + n))
    total_failed=$((total_failed + nf))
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
run_suite roadmap-tests tools/roadmap tests -q
run_suite design-tests tools/design tests -q
run_suite content-tests tools/content . -q

if [ "$all_ok" -eq 1 ]; then
    echo "python gate: $total passed"
else
    echo "python gate: $total passed, $total_failed failed"
    exit 1
fi
