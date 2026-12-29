#!/usr/bin/env bash
#
# Run every persistence test, and with them every migration through GRDB, on
# the server's Linux SQLite before a release.
#
# The Mac suite opens macOS's SQLite (3.5x), and the server image ships Ubuntu
# jammy's 3.37.2. Some statements pass on one and fail on the other: the first
# v76 passed every Mac test and crashed the release rehearsal's boot on
# 14 Oct 2026, because 3.37.2 cannot add a column with a CHECK on a GRDB
# connection (see game/sources/IronroadPersistence/EnergyRulesV3Migration.swift).
# This builds and runs the persistence tests in the Dockerfile's own pinned
# build image, which links the same jammy libsqlite3 as the runtime image.
#
# It reads the checkout read-only and writes only under --work-dir. It never
# touches a production database, Fly or the release rehearsal.

set -euo pipefail

usage() {
    cat >&2 <<'EOF'
Usage:
  ./tools/scripts/linux-migration-gate.sh --work-dir ABSOLUTE_PATH [--platform linux/amd64]

--work-dir holds the Linux build and SwiftPM cache (about 4 GiB); reuse it
between runs so only changed files recompile. On the SSD machine use
/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/<node-id>/linux-gate.
--platform defaults to the Docker host's own architecture. Production is
linux/amd64; its SQLite package is the same 3.37.2 build as arm64's, so the
native default checks the same SQLite much faster than emulated amd64.
Docker must be running. On the M5 Mac mini that is the Colima profile "ironroad":
"Linux SQLite gate" in docs/operations/production-runbook.md has the two lines.
EOF
}

work_directory=""
platform=""
while [[ "$#" -gt 0 ]]; do
    case "$1" in
        --work-dir) work_directory=${2:-}; shift 2 || { usage; exit 64; } ;;
        --platform) platform=${2:-}; shift 2 || { usage; exit 64; } ;;
        *) usage; exit 64 ;;
    esac
done
if [[ "$work_directory" != /* || "$work_directory" == "/" ]]; then
    usage
    exit 64
fi
command -v docker >/dev/null || { echo "Docker is required." >&2; exit 69; }

repository=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
# The image the release is built in, read from the Dockerfile so a digest
# refresh moves this gate with it.
image=$(awk '$1 == "FROM" && $NF == "build" && $3 == "AS" { print $2; exit }' "$repository/game/deploy/Dockerfile")
if [[ "$image" != swift:*-jammy@sha256:* ]]; then
    echo "Could not read the pinned jammy build image from Dockerfile (got '$image')." >&2
    exit 65
fi
platform_arguments=()
if [[ -n "$platform" ]]; then
    platform_arguments=(--platform "$platform")
fi
architecture=${platform#linux/}
architecture=${architecture:-native}

mkdir -p "$work_directory/$architecture"
echo "Image:     $image ${platform:-(host platform)}"
echo "Checkout:  $repository (read-only)"
echo "Work dir:  $work_directory/$architecture"

# macOS's own bash (3.2) calls an empty array unset, so expand it only when it is not.
docker run --rm ${platform_arguments[@]+"${platform_arguments[@]}"} \
    --volume "$repository:/src:ro" \
    --volume "$work_directory/$architecture:/work" \
    --workdir /src \
    "$image" \
    bash -euo pipefail -c '
        apt-get update -qq
        apt-get install -y -qq --no-install-recommends libsqlite3-dev >/dev/null
        echo "SQLite:    libsqlite3-0 $(dpkg-query -W -f "\${Version} \${Architecture}" libsqlite3-0)"
        swift build --package-path game --build-tests --scratch-path /work/.build --cache-path /work/cache -j "$(nproc)"
        swift test --package-path game --skip-build --scratch-path /work/.build --cache-path /work/cache \
            --filter IronroadPersistenceTests
    '
echo "Linux migration gate passed."
