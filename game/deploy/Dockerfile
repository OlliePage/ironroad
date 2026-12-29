# Built from the top of the repository: docker build --file game/deploy/Dockerfile .
#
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

COPY game/Package.swift game/Package.resolved ./game/
RUN swift package --package-path game resolve

# The third-party packages hardly ever change, so they are compiled in a layer of
# their own, before any of our code is copied in. The builder keeps that layer
# until game/Package.swift, game/Package.resolved, the script or the base image changes.
# SwiftPM needs a source file for every target it loads, hence the empty
# stand-ins; they and everything compiled from them are gone before the layer ends.
COPY tools/scripts/image_stub_sources.py ./tools/scripts/
RUN swift package --package-path game dump-package | python3 tools/scripts/image_stub_sources.py write \
    && swift build --package-path game -c release --product ironroad-server \
    && python3 tools/scripts/image_stub_sources.py remove

COPY game/sources ./game/sources
COPY app/sources/Shared/Orchestration ./app/sources/Shared/Orchestration

# Tests must be present before the release build, not after it. SwiftPM
# validates that every declared target's source directory exists while loading
# the manifest, even for `--product`, so a missing game/tests/ fails the build with
# "Source files for target IronroadCoreTests should be located under
# game/tests/IronroadCoreTests". Copying them later kept test-only edits out of the
# release-build cache key, which was a real saving, but it only worked while
# the manifest declared no test targets whose directories were absent.
COPY game/tests ./game/tests

RUN swift build --package-path game -c release --product ironroad-server

# The Linux CI job runs `swift test` in this stage, not in `build`. Tests of
# committed data (scoring calibration, the world generator's goldens,
# notification payloads) find it by walking up from their own source file, so
# it must sit at the same relative paths as in the repository. It is copied
# after the release build so a fixture edit never invalidates that cached
# layer, and in a stage of its own so the production image, which takes only
# the server binary from `build`, never carries it. Named folders, not all of
# `tools/qa/` and `design/assets/`: `tools/qa/data` and `tools/qa/certs` hold the local QA rig's
# database and private key, and no Swift test reads the character art. A test
# that reads another folder needs a line here.
FROM build AS test
COPY app/sources/Fixtures/Notifications ./app/sources/Fixtures/Notifications
COPY design/assets/world ./design/assets/world
COPY game/content ./game/content
COPY tools/qa/calibration ./tools/qa/calibration
COPY tools/qa/fixtures ./tools/qa/fixtures
COPY tools/qa/practice ./tools/qa/practice
COPY tools/qa/push ./tools/qa/push

# `ironroad-calibrate` stamps each report with `git rev-parse HEAD` and
# refuses to run outside a repository, and Dockerfile.dockerignore keeps `.git` out, so
# the stage commits a snapshot of the files it holds for the calibration CLI
# test to run against. That revision identifies these inputs, not a master
# commit; nothing but the test runs the tool in this image.
RUN git init --quiet --initial-branch=test-image \
    && git add app design game tools \
    && git -c user.name="Ironroad test image" -c user.email=test-image@ironroad.invalid \
        commit --quiet --message "Linux test image inputs"

# The slim official image still supplies the Swift runtime while keeping the
# deployed machine small. Its digest is reviewed and refreshed with the build
# image above rather than floating independently.
FROM swift:6.2.4-jammy-slim@sha256:2c4a3f268b1b898e50deb029ec01cfce1dc46f30fb809c52fe29ad70916ab7c8
RUN apt-get update \
    && apt-get install -y --no-install-recommends libsqlite3-0 ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 10001 ironroad \
    && useradd --uid 10001 --gid ironroad --no-log-init \
        --home-dir /nonexistent --no-create-home --shell /usr/sbin/nologin ironroad \
    && install --directory --owner ironroad --group ironroad --mode 0700 /data

WORKDIR /app
COPY --from=build /build/game/.build/release/ironroad-server ./ironroad-server

# Both paths are on the Fly volume. Training history and recoverable webhook
# bodies must survive a machine replacement.
ENV DATABASE_PATH=/data/ironroad.sqlite
ENV WEBHOOK_ARCHIVE_DIR=/data/webhook-archive
EXPOSE 8080
USER 10001:10001
CMD ["./ironroad-server"]
