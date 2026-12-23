#!/usr/bin/env bash

# Read-only/validation-only smoke test for the deployed notification API.
# Credentials are read from the environment and written only to mode-600
# temporary header files; they are never placed in process arguments or output.

set +x
set -euo pipefail
umask 077

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

pass() {
    printf 'PASS: %s\n' "$1"
}

require_command() {
    command -v "$1" >/dev/null 2>&1 || fail "required command '$1' was not found"
}

require_value() {
    local name="$1"
    [[ -n "${!name:-}" ]] || fail "$name is required"
}

require_command curl
require_command jq
require_command mktemp

for required_name in \
    IRONROAD_SERVER_URL READ_API_KEY APP_WRITE_API_KEY NOTIFICATION_WRITE_API_KEY
do
    require_value "$required_name"
done

for credential_name in READ_API_KEY APP_WRITE_API_KEY NOTIFICATION_WRITE_API_KEY; do
    credential_value="${!credential_name}"
    [[ ${#credential_value} -ge 32 ]] \
        || fail "$credential_name must contain at least 32 characters"
    [[ "$credential_value" != *$'\n'* && "$credential_value" != *$'\r'* ]] \
        || fail "$credential_name must not contain a newline"
done
unset credential_value

[[ "$READ_API_KEY" != "$APP_WRITE_API_KEY" \
    && "$READ_API_KEY" != "$NOTIFICATION_WRITE_API_KEY" \
    && "$APP_WRITE_API_KEY" != "$NOTIFICATION_WRITE_API_KEY" ]] \
    || fail "the three API credentials must be distinct"

server_url="${IRONROAD_SERVER_URL%/}"
curl_protocol='=https'
if [[ "$server_url" =~ ^https://[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?$ ]]; then
    :
elif [[ "${ALLOW_INSECURE_LOCALHOST:-0}" == "1" \
    && "$server_url" =~ ^http://(127\.0\.0\.1|localhost)(:[0-9]{1,5})?$ ]]; then
    curl_protocol='=http'
else
    fail "IRONROAD_SERVER_URL must be an HTTPS origin without a path (or loopback HTTP with ALLOW_INSECURE_LOCALHOST=1)"
fi

verification_dir="$(mktemp -d "${TMPDIR:-/tmp}/ironroad-notifications.XXXXXX")"
chmod 700 "$verification_dir"
read_header="$verification_dir/read.header"
app_header="$verification_dir/app.header"
notification_header="$verification_dir/notification.header"
response_body="$verification_dir/response.json"

cleanup() {
    rm -f -- \
        "$read_header" "$app_header" "$notification_header" "$response_body"
    rmdir -- "$verification_dir" 2>/dev/null || true
}
trap cleanup EXIT HUP INT TERM

printf 'Authorization: %s\n' "$READ_API_KEY" > "$read_header"
printf 'Authorization: %s\n' "$APP_WRITE_API_KEY" > "$app_header"
printf 'Authorization: %s\n' "$NOTIFICATION_WRITE_API_KEY" \
    > "$notification_header"

request_status() {
    local method="$1"
    local path="$2"
    local header_file="$3"
    local body="${4:-}"
    local curl_args=(
        --silent
        --show-error
        --proto "$curl_protocol"
        --tlsv1.2
        --connect-timeout 10
        --max-time 20
        --request "$method"
        --output "$response_body"
        --write-out '%{http_code}'
    )
    if [[ -n "$header_file" ]]; then
        curl_args+=(--header "@$header_file")
    fi
    if [[ -n "$body" ]]; then
        curl_args+=(
            --header 'Content-Type: application/json'
            --data-binary "$body"
        )
    fi
    curl "${curl_args[@]}" "${server_url}${path}"
}

expect_status() {
    local label="$1"
    local expected="$2"
    local method="$3"
    local path="$4"
    local header_file="$5"
    local body="${6:-}"
    local actual
    actual="$(request_status "$method" "$path" "$header_file" "$body")" \
        || fail "$label could not reach the server"
    [[ "$actual" == "$expected" ]] \
        || fail "$label returned HTTP $actual; expected $expected"
    pass "$label (HTTP $expected)"
}

expect_status "health without authentication" 200 GET '/health' ''

# A field the server has gained since is no fault, so the shape checks below ask
# only for the ones they name. `items` holds every waiting notice; `outcomes` is
# the workouts among them, so only `items` can be counted against `unseenCount`.
expect_status \
    "unseen outcomes with read scope" 200 GET \
    '/outcomes?state=unseen&limit=1' "$read_header"
jq -e '
    type == "object"
    and (["hasMore", "items", "outcomes", "schemaVersion", "unseenCount"] - keys == [])
    and .schemaVersion == 1
    and (.items | type == "array")
    and (.outcomes | type == "array")
    and ((.outcomes | length) <= (.items | length))
    and (.unseenCount | type == "number")
    and (.unseenCount >= (.items | length))
    and (.hasMore | type == "boolean")
    and (.hasMore == (.unseenCount > (.items | length)))
' "$response_body" >/dev/null || fail "unseen outcome response has an invalid shape"
pass "unseen outcome response contract"

expect_status \
    "unseen outcomes reject app-write scope" 401 GET \
    '/outcomes?state=unseen&limit=1' "$app_header"
expect_status \
    "unseen outcomes reject notification-write scope" 401 GET \
    '/outcomes?state=unseen&limit=1' "$notification_header"

expect_status \
    "notification preferences with read scope" 200 GET \
    '/notification-preferences' "$read_header"
jq -e '
    type == "object"
    and (["preferences", "revision", "schemaVersion"] - keys == [])
    and .schemaVersion == 1
    and (.revision | type == "number")
    and .revision >= 1
    and ([
        "bonusEvents", "decayWarnings", "levelUps", "lootReady",
        "workoutSummaries", "zeroXPDiagnostics"
    ] - (.preferences | keys) == [])
    and ([.preferences[]] | all(type == "boolean"))
' "$response_body" >/dev/null \
    || fail "notification preference response has an invalid shape"
pass "notification preference response contract"

if [[ "${EXPECT_DEFAULT_NOTIFICATION_PREFERENCES:-1}" == "1" ]]; then
    jq -e '
        .revision == 1
        and ([.preferences[]] | all(. == true))
    ' "$response_body" >/dev/null \
        || fail "notification preferences are not the revision-1 defaults"
    pass "default notification preferences"
elif [[ "${EXPECT_DEFAULT_NOTIFICATION_PREFERENCES:-1}" != "0" ]]; then
    fail "EXPECT_DEFAULT_NOTIFICATION_PREFERENCES must be 0 or 1"
fi

# The exact-scope checks below deliberately submit malformed documents. The
# correct scope reaches validation and returns 400; wrong scopes stop at 401.
# No preference, registration, receipt, delivery, or APNs state is mutated.
expect_status \
    "preference validation with app-write scope" 400 PUT \
    '/notification-preferences' "$app_header" '{}'
expect_status \
    "preference mutation rejects read scope" 401 PUT \
    '/notification-preferences' "$read_header" '{}'
expect_status \
    "preference mutation rejects notification-write scope" 401 PUT \
    '/notification-preferences' "$notification_header" '{}'

registration_path='/devices/00000000-0000-0000-0000-000000000000/push'
invalid_registration='{"schemaVersion":1,"platform":"ios","environment":"sandbox","token":"AB","expectedRevision":null,"appVersion":"verification"}'
expect_status \
    "registration validation with notification-write scope" 400 PUT \
    "$registration_path" "$notification_header" "$invalid_registration"
expect_status \
    "registration mutation rejects read scope" 401 PUT \
    "$registration_path" "$read_header" "$invalid_registration"
expect_status \
    "registration mutation rejects app-write scope" 401 PUT \
    "$registration_path" "$app_header" "$invalid_registration"
expect_status \
    "registration status of an unknown device" 404 GET \
    "$registration_path?platform=ios" "$notification_header"
expect_status \
    "registration status rejects read scope" 401 GET \
    "$registration_path?platform=ios" "$read_header"
expect_status \
    "registration status rejects app-write scope" 401 GET \
    "$registration_path?platform=ios" "$app_header"

printf '%s\n' \
    'Notification API verification passed. No server state or APNs token was changed.'
