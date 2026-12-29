# The room a release is rehearsed in without a copy of the live database leaving
# Fly (docs/operations/2026-12-29-rehearsal-without-a-copy.md). It holds the files
# of the new server image and of the one the live server runs, each as it was
# pushed, and what starts them on copies of the data and compares.
#
# scripts/rehearse_on_fly.py builds it on Fly. It is never deployed.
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
COPY Sources /room/Sources
COPY fly.toml /room/fly.toml
COPY tools/qa/migration_ledger.py /room/tools/qa/migration_ledger.py
COPY scripts/snapshot_rehearsal.py scripts/approved_ssd.py scripts/slow_mac.py \
    scripts/verify-sqlite-backup.sh scripts/rehearse-sqlite-migrations.sh /room/scripts/
COPY scripts/rehearsal_room /room/scripts/rehearsal_room

ARG COMMIT
ARG RELEASE
ARG TODAY
RUN printf '{"commit": "%s", "release": "%s", "today": "%s"}\n' \
    "${COMMIT}" "${RELEASE#*@}" "${TODAY#*@}" > /room/made-from.json

CMD ["sleep", "infinity"]
