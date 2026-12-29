#!/usr/bin/env bash
#
# Checks the assumptions HevyKit's models are built on against your real data.
#
# The published schema has already proven incomplete once — it omits webhooks
# entirely — so the models encode guesses that are worth confirming before the
# XP engine is built on them. XP is append-only: a decoding assumption that is
# wrong at ingest is baked into your history permanently.
#
# Reads the key from the environment and never prints it. Prints shapes and
# distinct values, not your training data.
#
# Usage:
#   export HEVY_API_KEY='...'          # or: read -rs HEVY_API_KEY && export HEVY_API_KEY
#   ./tools/scripts/verify-hevy.sh

set -euo pipefail

if [[ -z "${HEVY_API_KEY:-}" ]]; then
  echo "HEVY_API_KEY is not set." >&2
  echo "  read -rs HEVY_API_KEY && export HEVY_API_KEY" >&2
  exit 1
fi

command -v jq >/dev/null || { echo "jq is required (brew install jq)." >&2; exit 1; }

API="https://api.hevyapp.com"

fetch() {
  local status body
  body=$(mktemp)
  # Feed the header over stdin so the key is absent from curl's process
  # arguments while the request is in flight.
  status=$(printf 'api-key: %s\n' "$HEVY_API_KEY" | \
    curl -sS -o "$body" -w '%{http_code}' --header @- "${API}${1}")
  if [[ "$status" != "200" ]]; then
    echo "  ✗ HTTP ${status} for ${1}" >&2
    [[ "$status" == "401" || "$status" == "403" ]] && echo "  Key rejected — check hevy.com/settings?developer and that Pro is active." >&2
    rm -f "$body"
    return 1
  fi
  cat "$body"
  rm -f "$body"
}

echo "=== Auth ==="
fetch "/v1/workouts/count" | jq -r '"  ✓ authenticated · \(.workout_count) workouts on the account"'
echo

echo "=== Workout shape (most recent) ==="
W=$(fetch "/v1/workouts?page=1&pageSize=1")
echo "$W" | jq -r '
  .workouts[0] as $w |
  "  top-level keys: \($w | keys | join(", "))",
  "  exercise keys:  \($w.exercises[0] // {} | keys | join(", "))",
  "  set keys:       \($w.exercises[0].sets[0] // {} | keys | join(", "))"
'
echo
echo "  superset key spelling (observed: superset_id on read):"
echo "$W" | jq -r '[.workouts[0].exercises[]? | keys[]] | unique | map(select(test("superset"))) | "    \(.)"'
echo
echo "  are reps/distance/duration ever fractional? (models decode as Double)"
echo "$W" | jq -r '
  [.workouts[0].exercises[]?.sets[]? | {reps, distance_meters, duration_seconds}] as $s |
  "    reps:     \($s | map(.reps) | map(select(. != null)) | unique)",
  "    distance: \($s | map(.distance_meters) | map(select(. != null)) | unique)",
  "    duration: \($s | map(.duration_seconds) | map(select(. != null)) | unique)"
'
echo

echo "=== Set types actually in use (expect: normal, warmup, dropset, failure) ==="
fetch "/v1/workouts?page=1&pageSize=10" \
  | jq -r '[.workouts[].exercises[]?.sets[]?.type] | unique | .[] | "  \(.)"'
echo

echo "=== Exercise templates ==="
T=$(fetch "/v1/exercise_templates?page=1&pageSize=100")
echo "$T" | jq -r '"  page 1 of \(.page_count) · \(.exercise_templates | length) templates"'
echo "  template keys: $(echo "$T" | jq -r '.exercise_templates[0] | keys | join(", ")')"
echo
echo "  custom templates on this page? (the scorer reports and skips them):"
echo "$T" | jq -r '
  [.exercise_templates[] | select(.is_custom == true)] as $c |
  if ($c | length) == 0 then
    "    none"
  else
    ($c | sort_by(.type // "<missing>") | group_by(.type // "<missing>") |
      map("\(length) \(.[0].type // "<missing>")") | join(", ")) as $types |
    "    \($c | length) found: \($types) (skipped)"
  end'
echo
echo "  distinct primary_muscle_group values:"
echo "$T" | jq -r '[.exercise_templates[].primary_muscle_group] | unique | .[] | "    \(.)"'
echo
echo "  distinct secondary_muscle_groups values:"
echo "$T" | jq -r '[.exercise_templates[].secondary_muscle_groups[]?] | unique | .[] | "    \(.)"'
echo
echo "  how many secondaries does one exercise have? (we pay 33% each)"
echo "$T" | jq -r '
  [.exercise_templates[].secondary_muscle_groups | length] as $n |
  "    max \($n | max), mean \(($n | add) / ($n | length) * 100 | round / 100)"
'
echo
echo "Done. Nothing above includes your API key."
echo "If page_count > 1 above, rerun for later pages to see the full muscle-group domain."
