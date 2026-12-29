#!/bin/bash
# Puts this Mac's server keys into the app being built, so the owner picks a
# world from a menu instead of pasting credentials into it (Ollie,
# 2026-09-07: "we need to have all the keys stored so the user just has to
# select from a dropdown").
#
# Reads `Secrets/worlds.json`, which is gitignored and never committed: this
# repository has a public page mirror and is worked on by agents, so a key in
# a tracked file would be a key in public. A build on a machine without that
# file still succeeds and simply produces an app with no stored credentials,
# which asks for them the way it always did.
#
# Anyone holding the built app holds these keys. That is the trade being made
# deliberately: it is a personal app on a personal phone, and the alternative
# is retyping four secrets.
set -euo pipefail

source_file="${SRCROOT:+$SRCROOT/../}Secrets/worlds.json"
destination_directory="${BUILT_PRODUCTS_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
destination="${destination_directory}/BundledWorlds.json"

if [ ! -f "$source_file" ]; then
    # A stale copy from an earlier build would be worse than none: the app
    # would offer credentials this checkout no longer has.
    rm -f "$destination"
    echo "note: no Secrets/worlds.json; building without stored server keys"
    exit 0
fi

# Fail the build rather than embed something the app cannot read.
if ! python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$source_file" 2>/dev/null; then
    echo "error: Secrets/worlds.json is not valid JSON" >&2
    exit 1
fi

mkdir -p "$destination_directory"
cp "$source_file" "$destination"
chmod 600 "$destination"
# Never the contents: this runs in a build log.
echo "note: embedded stored server keys from Secrets/worlds.json"
