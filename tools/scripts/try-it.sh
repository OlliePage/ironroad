#!/usr/bin/env bash
#
# Score a sample workout on your own computer. Needs Docker, curl and python3; no
# accounts, no keys and no phone.
#
#   ./tools/scripts/try-it.sh         build and start the practice server, score a workout
#   ./tools/scripts/try-it.sh stop    remove the server (the built image is kept)
#
# The practice server cannot reach Hevy or anybody else's server. It answers only
# this computer, on http://127.0.0.1:8787, with keys made up on each run.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

name=ironroad-practice
url=http://127.0.0.1:${TRY_IT_PORT:-8787}

for tool in docker curl python3; do
    command -v "$tool" >/dev/null || { echo "Please install $tool first." >&2; exit 69; }
done
docker info >/dev/null 2>&1 || { echo "Docker is installed but not running. Start it and try again." >&2; exit 69; }

docker rm --force "$name" >/dev/null 2>&1 || true
if [ "${1:-}" = stop ]; then echo "Stopped."; exit 0; fi

echo "Building the server. The first time takes 10 to 30 minutes; after that, seconds."
docker build --file game/deploy/Dockerfile.dev --tag "$name" .

new_key() { python3 -c 'import secrets; print(secrets.token_hex(24))'; }
webhook_key=$(new_key)
read_key=$(new_key)
docker run --detach --name "$name" --publish "127.0.0.1:${TRY_IT_PORT:-8787}:8080" \
    --env PORT=8080 --env BODY_MASS_KG=75 --env WORKOUT_XP_FINALIZATION_POLICY=immediateNeutral \
    --env HEVY_WEBHOOK_SECRET="$webhook_key" --env READ_API_KEY="$read_key" \
    --env APP_WRITE_API_KEY="$(new_key)" --env NOTIFICATION_WRITE_API_KEY="$(new_key)" \
    "$name" >/dev/null

give_up() { echo "$1 The server's own log:" >&2; docker logs --tail 30 "$name" >&2; exit 1; }
send() { curl --fail --silent --show-error --output /dev/null \
    --header "Authorization: $webhook_key" --header 'Content-Type: application/json' "$@"; }

for _ in $(seq 60); do
    curl --fail --silent --output /dev/null "$url/health" && break
    sleep 1
done
curl --fail --silent --output /dev/null "$url/health" || give_up "The server did not start."

# The sample is from September 2026, and levels fade. It is sent as if it ended an hour ago.
sample=$(python3 -c '
import datetime, json
workout = json.load(open("tools/qa/fixtures/full-body-a.json"))
end = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(hours=1)
start = end - datetime.timedelta(minutes=75)
workout["start_time"], workout["end_time"] = (t.strftime("%Y-%m-%dT%H:%M:%S+00:00") for t in (start, end))
workout["created_at"] = workout["updated_at"] = end.strftime("%Y-%m-%dT%H:%M:%S.000Z")
print(json.dumps(workout))')
workout=$(printf '%s' "$sample" | python3 -c 'import json, sys; print(json.load(sys.stdin)["id"])')
send --request PUT --data-binary @tools/qa/fixtures/exercise-templates.json "$url/dev/hevy/exercise-templates" \
    && printf '%s' "$sample" | send --data-binary @- "$url/dev/hevy/workouts" \
    && send --data "{\"workoutId\":\"$workout\"}" "$url/webhooks/hevy" \
    || give_up "The sample workout was refused."

for _ in $(seq 60); do
    skills=$(curl --fail --silent --header "Authorization: $read_key" "$url/skills") || give_up "Levels could not be read."
    if printf '%s' "$skills" | python3 -c '
import json, sys
payload = json.load(sys.stdin)
trained = [s for s in payload["skills"] if s["level"] > 1]
if not trained:
    sys.exit(1)
print("\nOne full-body workout, scored:\n")
for s in sorted(trained, key=lambda s: -s["level"]):
    print("  %-14s level %d" % (s["skill"], s["level"]))
print("\n  Total level %d (every skill starts at 1)" % payload["totalLevel"])
'; then
        echo
        echo "It works. The server is still running at $url; stop it with: ./tools/scripts/try-it.sh stop"
        exit 0
    fi
    sleep 1
done
give_up "The workout was accepted but no level moved."
