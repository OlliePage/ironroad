#!/usr/bin/env bash
#
# Run the Swift test suite.
#
# On a machine with full Xcode installed this is a thin passthrough to
# `swift test` and adds nothing.
#
# With only the Command Line Tools, swift-testing ships incomplete:
# `_Testing_Foundation.framework` carries a binary but no `.swiftmodule`,
# while `Testing.framework` still declares a Foundation cross-import overlay.
# Every test file here imports both `Testing` and `Foundation`, so the overlay
# always triggers and the build dies with:
#
#     error: no such module '_Testing_Foundation'
#
# Three flags work around it:
#
#   -F <frameworks>                            so `Testing` itself resolves
#   -Xfrontend -disable-cross-import-overlays  so the broken overlay is skipped
#   -rpath <frameworks>                        so the bundle can dlopen Testing
#
# Installing Xcode makes all of this unnecessary. The detection below notices
# and gets out of the way, so this script will not need removing later.
#
# Usage: ./tools/scripts/test.sh [--release] [--python [--full]] [any additional `swift test` arguments]
#
# `--python` runs `tools/scripts/test-python.sh` after the Swift suite passes (the
# character, world and art pytest suites; about six minutes with the default
# IRONROAD_FAST=1). The default runs the quick brand, art and Train checks.
# The longer suites use the opt-in `--python` flag. It is stripped out before
# the remaining arguments reach `swift test`, and so is `--full`, which is
# forwarded to `tools/scripts/test-python.sh` instead (it runs the ~30-minute
# character conformance suite; see that script for what it does). `--full`
# without `--python` has nothing to run it against, so it is dropped with a
# note rather than reaching `swift test`, which does not understand it.
#
# `--release` is for `tools/scripts/testflight_upload.py` alone: it leaves out the tests
# that a release does not wait for (game/tests/IronroadCoreTests/ReleaseCheck.swift).
#
# Also enforces the QA rig's isolation guarantee: nothing in `game/sources/IronroadQA`
# or `game/sources/ironroad-qa-server` may construct a `HevyClient` or name
# `api.hevyapp.com`, so the QA server has no path to production Hevy at all
# (see `game/sources/ironroad-qa-server/Entrypoint.swift` and `docs/handover.md` for why
# this is what makes that guarantee "mechanical" rather than merely asserted
# in prose). This was previously checked nowhere — not here, not in CI — so a
# regression would have shipped silently; it now fails this script before
# `swift test` even runs.

set -euo pipefail

# Every invocation rejects retired branding before the compiler starts.
python3 "$(dirname "${BASH_SOURCE[0]}")/check_brand.py"

# The Train in Ironroad boards are a contract (design/contract/train/README.md). A broken one stops
# the tests. Screens not yet compared are counted, and stop nothing: the comparing goes on beside a
# release, and what it finds goes in the next (Ollie, 28 December 2026).
# A friend's copy of the repository has no design folder, and nothing to check.
repo_root="$(dirname "${BASH_SOURCE[0]}")/../.."
if [ -d "$repo_root/design" ]; then
    python3 "$repo_root/tools/art/validate_art.py" "$repo_root"
fi
if [ -d "$repo_root/design/contract/train" ]; then
    python3 "$repo_root/tools/design/train_contract.py" whole
fi

run_python=0
run_full=0
swift_args=()
for arg in "$@"; do
    case "$arg" in
        --python)
            run_python=1
            ;;
        --full)
            run_full=1
            ;;
        --release)
            export RELEASE_CHECK=1
            ;;
        *)
            swift_args+=("$arg")
            ;;
    esac
done
if [ "$run_full" -eq 1 ] && [ "$run_python" -eq 0 ]; then
    echo "note: --full has no effect without --python; ignoring." >&2
    run_full=0
fi

isolation_scan_paths=(game/sources/IronroadQA game/sources/ironroad-qa-server)
if isolation_hits="$(grep -rnE 'HevyClient\(|api\.hevyapp\.com' "${isolation_scan_paths[@]}")"; then
    echo "error: the QA rig's isolation guarantee is broken — found a reference to" >&2
    echo "HevyClient(...) or api.hevyapp.com inside ${isolation_scan_paths[*]}:" >&2
    echo "$isolation_hits" >&2
    echo "The QA server must have no path to production Hevy. Remove this reference," >&2
    echo "or move it outside these two directories if it genuinely belongs elsewhere." >&2
    exit 1
fi

developer_dir="$(xcode-select -p 2>/dev/null || true)"
frameworks="$developer_dir/Library/Developer/Frameworks"
overlay_modules="$frameworks/_Testing_Foundation.framework/Versions/A/Modules"

flags=()
if [ -d "$frameworks/Testing.framework" ] \
   && [ -z "$(ls -A "$overlay_modules" 2>/dev/null || true)" ]; then
    echo "note: incomplete swift-testing in ${developer_dir}; applying local workaround." >&2
    echo "note: installing full Xcode removes the need for this." >&2
    flags=(
        -Xswiftc -F -Xswiftc "$frameworks"
        -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays
        -Xlinker -F -Xlinker "$frameworks"
        -Xlinker -rpath -Xlinker "$frameworks"
    )
fi

# `${flags[@]+...}` and `${swift_args[@]+...}` guard the empty-array
# expansion under `set -u` on the bash 3.2 that ships with macOS.
if [ "$run_python" -eq 1 ]; then
    echo "note: --python: running tools/scripts/test-python.sh after the Swift suite." >&2
    swift test --package-path "$repo_root/game" ${flags[@]+"${flags[@]}"} ${swift_args[@]+"${swift_args[@]}"}
    if [ "$run_full" -eq 1 ]; then
        exec "$(dirname "${BASH_SOURCE[0]}")/test-python.sh" --full
    fi
    exec "$(dirname "${BASH_SOURCE[0]}")/test-python.sh"
fi
exec swift test --package-path "$repo_root/game" ${flags[@]+"${flags[@]}"} ${swift_args[@]+"${swift_args[@]}"}
