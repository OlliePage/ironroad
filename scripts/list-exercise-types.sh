#!/usr/bin/env bash
#
# Print the distinct exercise-template types used by this Hevy account and
# report whether any custom templates exist. The scoring adapter keys load
# handling off these values, so this script gathers evidence before append-only
# XP is enabled.
#
# Needs HEVY_API_KEY exported, plus curl and jq. The key is only ever sent in
# the request header; it is never printed or written to disk.

set -euo pipefail

: "${HEVY_API_KEY:?export HEVY_API_KEY first}"
command -v curl >/dev/null || { echo "curl is required." >&2; exit 1; }
command -v jq >/dev/null || { echo "jq is required (brew install jq)." >&2; exit 1; }

page=1
pages=1
records="$(mktemp)"
trap 'rm -f "$records"' EXIT

while [ "$page" -le "$pages" ]; do
    # Feed the header over stdin so the key does not appear in curl's process
    # arguments while the request is in flight.
    response="$(printf 'api-key: %s\n' "$HEVY_API_KEY" | \
        curl --fail --silent --show-error --header @- \
        "https://api.hevyapp.com/v1/exercise_templates?page=${page}&pageSize=100")"

    pages="$(printf '%s' "$response" | jq -er '.page_count // 1')"
    printf '%s' "$response" | jq -r '
        .exercise_templates[]? |
        [
            (.type // "<missing>"),
            (if .is_custom == true then "true"
             elif .is_custom == false then "false"
             else "unknown"
             end)
        ] |
        @tsv
    ' >> "$records"
    page=$((page + 1))
done

echo "Distinct exercise template types:"
cut -f1 "$records" | sort | uniq -c | sort -rn

custom_count="$(awk -F '\t' '$2 == "true" { count += 1 } END { print count + 0 }' "$records")"
echo
echo "Custom templates: ${custom_count}"
if [ "$custom_count" -gt 0 ]; then
    echo "Custom-template types (the scorer skips these):"
    awk -F '\t' '$2 == "true" { print $1 }' "$records" | sort | uniq -c | sort -rn
else
    echo "No custom templates found."
fi

unknown_custom_count="$(awk -F '\t' '$2 == "unknown" { count += 1 } END { print count + 0 }' "$records")"
if [ "$unknown_custom_count" -gt 0 ]; then
    echo "Templates with missing is_custom status: ${unknown_custom_count} (the scorer skips these)."
fi
