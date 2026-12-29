# The room a release is rehearsed in without a copy of the live database leaving
# Fly (docs/operations/2026-12-29-rehearsal-without-a-copy.md). It holds the files
# of the new server image and of the one the live server runs, each as it was
# pushed, and what starts them on copies of the data and compares.
#
# tools/scripts/rehearse_on_fly.py builds it on Fly. It is never deployed.
ARG RELEASE
ARG TODAY
FROM ${RELEASE} AS release
FROM ${TODAY} AS today

# 3.13.x on Debian 12, of 19 December 2026.
FROM python:3.13-slim-bookworm@sha256:e7eb637a371cde6969075753238611dfda78dc9eeea4b5790708ebf4f1addee7
RUN apt-get update \
    && apt-get install -y --no-install-recommends iproute2 mount sqlite3 util-linux \
    && rm -rf /var/lib/apt/lists/*

COPY --from=release / /release
COPY --from=today / /today

# The same checks as the old way, from the same files. The code is here for its
# words: an answer may use no others (facts.py).
COPY game/sources /room/game/sources
COPY game/deploy/fly.toml /room/game/deploy/fly.toml
COPY tools/qa/migration_ledger.py /room/tools/qa/migration_ledger.py
COPY tools/scripts/snapshot_rehearsal.py tools/scripts/approved_ssd.py tools/scripts/slow_mac.py \
    tools/scripts/verify-sqlite-backup.sh tools/scripts/rehearse-sqlite-migrations.sh /room/tools/scripts/
COPY tools/scripts/rehearsal_room /room/tools/scripts/rehearsal_room

ARG COMMIT
ARG RELEASE
ARG TODAY
# Only for a release that changes nothing but settings: those the live server has
# now, as JSON in base64, and the commit they are from.
ARG SETTINGS_COMMIT=""
ARG SETTINGS=""
RUN printf '{"commit": "%s", "release": "%s", "today": "%s"%s}\n' \
    "${COMMIT}" "${RELEASE#*@}" "${TODAY#*@}" "${SETTINGS_COMMIT:+, \"settings\": \"${SETTINGS_COMMIT}\"}" \
    > /room/made-from.json \
    && printf '%s' "${SETTINGS}" | base64 -d > /room/todays-settings.json

CMD ["sleep", "infinity"]
