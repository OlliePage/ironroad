# Build with the oldest currently-supported Swift line that satisfies GRDB's
# Swift 6.1 package requirement. Pin the patch release so deploys are repeatable.
FROM swift:6.2.4-jammy AS build
WORKDIR /build

RUN apt-get update \
    && apt-get install -y --no-install-recommends libsqlite3-dev \
    && rm -rf /var/lib/apt/lists/*

COPY Package.swift Package.resolved ./
RUN swift package resolve

COPY Sources ./Sources
COPY Tests ./Tests
RUN swift build -c release --product fitness-xp-server

# The slim official image still supplies the Swift runtime while keeping the
# deployed machine small.
FROM swift:6.2.4-jammy-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends libsqlite3-0 ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY --from=build /build/.build/release/fitness-xp-server ./fitness-xp-server

# Both paths are on the Fly volume. Training history and recoverable webhook
# bodies must survive a machine replacement.
ENV DATABASE_PATH=/data/fitnessxp.sqlite
ENV WEBHOOK_ARCHIVE_DIR=/data/webhook-archive
EXPOSE 8080
CMD ["./fitness-xp-server"]
