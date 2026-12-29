#!/usr/bin/env bash
# Play a real fight at the moor den from the phone, against the QA server, and
# read back what the server recorded. The fight-hand plan's Task 10 Step 7 as a
# command, so the proof is repeatable rather than a session's memory.
#
#   scripts/fight-acceptance.sh win        # the ledger should win (after replays)
#   scripts/fight-acceptance.sh knockout   # a fresh ledger should be knocked out
#
# Needs: the QA rig running (docs/operations/qa-rig.md steps 2–5: certificate,
# `ironroad-qa reset`, `ironroad-qa-server` listening on https://localhost:8443),
# the phone simulator booted with the certificate trusted, and Xcode. The UI
# test drives Settings, taps the den, plays attack-or-breathe until the ending,
# then flees a second fight (after a win: a knock-out takes the traveller off
# the road, and the den with them). Every ending on screen has passed the server's own
# replay (a fingerprint mismatch is refused), which is the fingerprint proof;
# the bag, pile, records and the fight rows are printed afterwards so the
# spoils and the pile can be checked against the screen.
set -euo pipefail

expect=${1:-win}
case "$expect" in win|knockout) ;; *) echo "usage: $0 win|knockout"; exit 2 ;; esac

root=$(git rev-parse --show-toplevel)
cd "$root"
env_file="qa/data/qa.env"
[ -f "$env_file" ] || { echo "fight-acceptance: $env_file is missing; run 'swift run ironroad-qa reset' first"; exit 2; }
read_key=$(grep '^READ_API_KEY=' "$env_file" | cut -d= -f2-)
write_key=$(grep '^APP_WRITE_API_KEY=' "$env_file" | cut -d= -f2-)
url=${IRONROAD_QA_URL:-https://localhost:8443}
cert="qa/certs/localhost.crt"

curl -fsS --cacert "$cert" "$url/health" >/dev/null || { echo "fight-acceptance: no QA server at $url"; exit 3; }
phone=${IRONROAD_PHONE_UDID:-$(xcrun simctl list devices booted | grep -E 'iPhone' | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')}
[ -n "$phone" ] || { echo "fight-acceptance: boot a phone simulator and trust $cert first"; exit 3; }

# The server opens a fight only with what the latest walk met, and the app's own
# journey is a local one here, so a walk to the den is written down for it. It
# costs one Move Point and comes after any knock-out on record.
sqlite3 -cmd ".timeout 5000" qa/data/qa.sqlite "
  INSERT INTO journey_spend (user_id, ordinal, region_id, from_leg, to_leg, cost, spent_at)
  SELECT 'owner', COALESCE((SELECT MAX(ordinal) FROM journey_spend WHERE user_id = 'owner'), 0) + 1, 'lowlands', 0, 8, 1,
    MAX(CAST(strftime('%s', 'now') AS REAL),
        COALESCE((SELECT MAX(submitted_at) FROM fight WHERE user_id = 'owner'), 0) + 1);"
tests=IronroadUITests/IronroadFightAcceptanceTests
[ "$expect" = win ] || tests=$tests/testFightToTheEndingThisLedgerEarns

log=${LOG:-.build/fight-acceptance-$expect.log}
mkdir -p "$(dirname "$log")"
echo "fight-acceptance: expecting '$expect' at $url on simulator $phone (full xcodebuild log: $log)"
# xcodebuild forwards environment variables prefixed TEST_RUNNER_ to the test
# runner with the prefix stripped; they must be in xcodebuild's environment,
# not trailing KEY=VALUE arguments (those are build settings).
TEST_RUNNER_IRONROAD_ACCEPTANCE_URL="$url" \
TEST_RUNNER_IRONROAD_ACCEPTANCE_READ_KEY="$read_key" \
TEST_RUNNER_IRONROAD_ACCEPTANCE_WRITE_KEY="$write_key" \
TEST_RUNNER_IRONROAD_ACCEPTANCE_EXPECT="$expect" \
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug \
  -destination "platform=iOS Simulator,id=$phone" -destination-timeout 120 \
  -derivedDataPath "${DERIVED_DATA:-.build/DerivedData-acceptance}" \
  COMPILER_INDEX_STORE_ENABLE=NO -parallel-testing-enabled NO \
  -only-testing:"$tests" \
  test > "$log" 2>&1 || true
grep -E 'Test Case|Executed|\*\* TEST|skipped' "$log" || true
# A failure's detail can run to many lines (the test dumps the screen); show it.
if grep -q 'error:' "$log"; then
  echo "-- failures (from $log)"
  grep -n -A25 'error:' "$log" | grep -vE 'appintentsmetadataprocessor' | head -80
fi

echo
echo "fight-acceptance: what the server recorded"
h="Authorization: $read_key"
echo "-- fight rows (newest first)"
sqlite3 -header -column qa/data/qa.sqlite \
  "SELECT id, species_id, outcome, fingerprint FROM fight ORDER BY id DESC LIMIT 4;" 2>/dev/null \
  || echo "   (sqlite3 not on PATH; skip the row check)"
echo "-- GET /fights/records"; curl -fsS --cacert "$cert" -H "$h" "$url/fights/records"; echo
echo "-- GET /bag";            curl -fsS --cacert "$cert" -H "$h" "$url/bag"; echo
echo "-- GET /pile";           curl -fsS --cacert "$cert" -H "$h" "$url/pile"; echo
