# Build with the oldest currently-supported Swift line that satisfies GRDB's
# Swift 6.1 package requirement. Keep the human-readable patch tag, but pin its
# reviewed multi-platform index digest so rebuilds cannot silently change the
# toolchain or Ubuntu base. Review monthly and after Swift/Ubuntu security
# advisories; refresh both digests together from the official library/swift tag,
# then run the Linux tests and production smoke gate before deployment.
FROM swift:6.2.4-jammy@sha256:194964e01e2d1ad9bb51f547fb7edf91c01c48be6c7a16cd62ec7f1e1ef16b36 AS build
WORKDIR /build

RUN apt-get update \
    && apt-get install -y --no-install-recommends libsqlite3-dev \
    && rm -rf /var/lib/apt/lists/*

COPY Package.swift Package.resolved ./
RUN swift package resolve

COPY Sources ./Sources
COPY Apps/Shared/Orchestration ./Apps/Shared/Orchestration
RUN swift build -c release --product fitness-xp-server

# Keep test-only changes out of the expensive release-build cache key while
# leaving the build stage usable as the Linux CI test image.
COPY Tests ./Tests

# The slim official image still supplies the Swift runtime while keeping the
# deployed machine small. Its digest is reviewed and refreshed with the build
# image above rather than floating independently.
FROM swift:6.2.4-jammy-slim@sha256:2c4a3f268b1b898e50deb029ec01cfce1dc46f30fb809c52fe29ad70916ab7c8
RUN apt-get update \
    && apt-get install -y --no-install-recommends libsqlite3-0 ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 10001 fitnessxp \
    && useradd --uid 10001 --gid fitnessxp --no-log-init \
        --home-dir /nonexistent --no-create-home --shell /usr/sbin/nologin fitnessxp \
    && install --directory --owner fitnessxp --group fitnessxp --mode 0700 /data

WORKDIR /app
COPY --from=build /build/.build/release/fitness-xp-server ./fitness-xp-server

# Both paths are on the Fly volume. Training history and recoverable webhook
# bodies must survive a machine replacement.
ENV DATABASE_PATH=/data/fitnessxp.sqlite
ENV WEBHOOK_ARCHIVE_DIR=/data/webhook-archive
EXPOSE 8080
USER 10001:10001
CMD ["./fitness-xp-server"]
