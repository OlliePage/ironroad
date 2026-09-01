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
# Usage: ./scripts/test.sh [any additional `swift test` arguments]

set -euo pipefail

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

# `${flags[@]+...}` guards the empty-array expansion under `set -u` on the
# bash 3.2 that ships with macOS.
exec swift test ${flags[@]+"${flags[@]}"} "$@"
