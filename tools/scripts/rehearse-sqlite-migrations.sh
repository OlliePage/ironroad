#!/usr/bin/env bash
#
# Apply the repository's real GRDB migrations to an explicit disposable copy.
#
# This script never copies, deletes or replaces a database. Make the rehearsal
# copy first with verify-sqlite-backup.sh. The explicit acknowledgement and
# filename suffix are guardrails against pointing it at the canonical file.

set -euo pipefail

usage() {
    cat >&2 <<'EOF'
Usage:
  ./tools/scripts/rehearse-sqlite-migrations.sh COPY.rehearsal.sqlite --confirm-disposable-copy --work-dir ABSOLUTE_PATH [--package-cache ABSOLUTE_PATH]

The database is modified in place. It must be a closed, local, disposable copy
whose filename ends in .rehearsal.sqlite. /data paths, symlinks, and the
DATABASE_PATH environment value are refused. Nothing is deleted.
All build, cache and temporary files go under the required work directory.
Allow up to 6 GiB there; choose storage appropriate to this machine.
--package-cache names a directory that persists between attempts, so SwiftPM
reuses downloaded package repositories instead of fetching them again. Only
downloads are shared: every build, module cache and temporary file stays under
the work directory, so each attempt still compiles from scratch. On the SSD the
cache must be on the SSD too.
Compiler jobs come from IRONROAD_REHEARSAL_JOBS, else the logical CPU count on
a Mac with 32 GiB of memory or more, else 2.
EOF
}

package_cache_argument=""
if [[ "$#" -eq 6 && "$5" == "--package-cache" && "$6" == /* && "$6" != "/" ]]; then
    package_cache_argument=$6
elif [[ "$#" -ne 4 ]]; then
    usage
    exit 64
fi
if [[ "$2" != "--confirm-disposable-copy" \
    || "$3" != "--work-dir" || "$4" != /* || "$4" == "/" ]]; then
    usage
    exit 64
fi

command -v sqlite3 >/dev/null || {
    echo "sqlite3 is required." >&2
    exit 69
}
command -v swift >/dev/null || {
    echo "Swift is required." >&2
    exit 69
}
command -v python3 >/dev/null || {
    echo "Python 3 is required for migration-ledger validation." >&2
    exit 69
}
database_argument=$1
work_directory_argument=$4
if [[ "$database_argument" != *.rehearsal.sqlite ]]; then
    echo "The copy filename must end in .rehearsal.sqlite." >&2
    exit 64
fi
if [[ ! -f "$database_argument" || ! -r "$database_argument" || ! -w "$database_argument" ]]; then
    echo "Rehearsal target is not a readable, writable regular file: $database_argument" >&2
    exit 66
fi
if [[ -L "$database_argument" ]]; then
    echo "Symlink database targets are refused." >&2
    exit 64
fi

database_directory=$(cd -- "$(dirname -- "$database_argument")" && pwd -P)
database_path="${database_directory}/$(basename -- "$database_argument")"
case "$database_path" in
    /data/*)
        echo "Paths under /data are production-shaped and are refused." >&2
        exit 64
        ;;
esac

if [[ -n "${DATABASE_PATH:-}" ]]; then
    configured_directory=$(cd -- "$(dirname -- "$DATABASE_PATH")" 2>/dev/null && pwd -P || true)
    if [[ -n "$configured_directory" ]]; then
        configured_path="${configured_directory}/$(basename -- "$DATABASE_PATH")"
        if [[ "$database_path" == "$configured_path" ]]; then
            echo "Target matches DATABASE_PATH; refusing to migrate the configured database." >&2
            exit 64
        fi
    fi
fi

if command -v lsof >/dev/null && lsof "$database_path" >/dev/null 2>&1; then
    echo "The rehearsal copy is open in another process; close it first." >&2
    exit 75
fi

# A missing mount must never become a new directory on the internal disk.
# Explicit local laptop paths are supported; the named SSD requires its proof.
python3 - "$work_directory_argument" "$package_cache_argument" <<'PYSTORAGE'
import os
from pathlib import Path
import plistlib
import subprocess
import sys

mount = Path("/Volumes/2TB_SSD_Storage")
path = Path(sys.argv[1])
try:
    resolved = path.resolve()
    if resolved == Path("/"):
        raise ValueError("the work directory must not resolve to the filesystem root")
    if path.is_relative_to(mount) and not resolved.is_relative_to(mount):
        raise ValueError("the requested SSD path resolves outside the SSD")
    for child in ("build", "cache", "cache/swiftpm", "module-cache", "module-cache/swift",
                  "module-cache/clang", "tmp", "config", "security"):
        if not (resolved / child).resolve().is_relative_to(resolved):
            raise ValueError(f"the {child} output path resolves outside the work directory")
    cache_resolved = None
    if len(sys.argv) > 2 and sys.argv[2]:
        cache_path = Path(sys.argv[2])
        cache_resolved = cache_path.resolve()
        if cache_resolved == Path("/"):
            raise ValueError("the package cache must not resolve to the filesystem root")
        if cache_path.is_relative_to(mount) and not cache_resolved.is_relative_to(mount):
            raise ValueError("the requested SSD package cache resolves outside the SSD")
        if resolved.is_relative_to(mount) and not cache_resolved.is_relative_to(mount):
            raise ValueError("the package cache must be on the SSD when the work directory is")
    if resolved.is_relative_to(mount) or (cache_resolved and cache_resolved.is_relative_to(mount)):
        result = subprocess.run(["diskutil", "info", "-plist", str(mount)],
                                check=True, capture_output=True)
        info = plistlib.loads(result.stdout)
        if info.get("MountPoint") != str(mount) or not os.path.ismount(mount):
            raise ValueError("the SSD is not mounted at its expected path")
        if info.get("VolumeUUID") != "74D12A56-7E2E-3D69-8DC7-16D8FA0AA851":
            raise ValueError("the SSD UUID does not match")
        if not all(info.get(key) is True for key in ("Writable", "WritableMedia", "WritableVolume")) or not os.access(mount, os.W_OK):
            raise ValueError("the SSD is not writable")
        if int(info.get("FreeSpace", 0)) < 6 * 1024 ** 3:
            raise ValueError("the SSD needs at least 6 GiB free for the rehearsal")
except (OSError, subprocess.CalledProcessError, ValueError, TypeError, RuntimeError, plistlib.InvalidFileException) as error:
    print(f"Rehearsal storage check failed before creating files: {error}", file=sys.stderr)
    sys.exit(69)
PYSTORAGE

# Resolve the explicit destination once. SwiftPM's manifest compiler, package
# builds, interpreter and child processes must share these storage boundaries.
mkdir -p -- "$work_directory_argument"
work_directory=$(cd -- "$work_directory_argument" && pwd -P)
package_cache="$work_directory/cache/swiftpm"
if [[ -n "$package_cache_argument" ]]; then
    mkdir -p -- "$package_cache_argument"
    package_cache=$(cd -- "$package_cache_argument" && pwd -P)
fi
scratch_directory="$work_directory/build"
module_cache="$work_directory/module-cache/swift"
clang_module_cache="$work_directory/module-cache/clang"
export TMPDIR="$work_directory/tmp"
export XDG_CACHE_HOME="$work_directory/cache"
export CLANG_MODULE_CACHE_PATH="$clang_module_cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$module_cache"
mkdir -p -- "$scratch_directory" "$module_cache" "$clang_module_cache" \
    "$TMPDIR" "$XDG_CACHE_HOME" "$package_cache" "$work_directory/config" "$work_directory/security"
# Bound compiler concurrency to limit memory pressure and OS-managed swap.
# Pin SwiftPM's native build system: from Swift 6.4 (Xcode 27, the laptop) the
# default is Swift Build, which writes no description.json build plan, so the
# persistence compiler's module maps could not be read below. Native is the
# default before 6.4 (the SSD machine's 6.3.3). A toolchain without it refuses
# the flag at the first Swift command, before any migration runs on the copy.
# Default to every logical CPU on a Mac with 32 GiB or more; keep 2 below that,
# which suited the 16 GB Mac mini and the laptop.
jobs=${IRONROAD_REHEARSAL_JOBS:-}
if [[ -z "$jobs" ]]; then
    memory_bytes=$(sysctl -n hw.memsize 2>/dev/null || echo 0)
    if [[ "$memory_bytes" =~ ^[0-9]+$ && "$memory_bytes" -ge $((32 * 1024 ** 3)) ]]; then
        jobs=$(sysctl -n hw.logicalcpu 2>/dev/null || echo 2)
    else
        jobs=2
    fi
fi
if [[ ! "$jobs" =~ ^[1-9][0-9]*$ ]]; then
    echo "Compiler job count must be a positive integer, got '$jobs'." >&2
    exit 64
fi
swiftpm_arguments=(
    --build-system native
    --jobs "$jobs"
    --scratch-path "$scratch_directory"
    --cache-path "$package_cache"
    --config-path "$work_directory/config"
    --security-path "$work_directory/security"
    -Xswiftc -module-cache-path -Xswiftc "$module_cache"
    -Xcc "-fmodules-cache-path=$clang_module_cache"
)

# A closed WAL copy may need fresh -wal/-shm sidecars even for reads. Let
# SQLite create those on this already-validated disposable copy, while denying
# SQL writes on every inspection connection.
read_database() {
    sqlite3 -cmd 'PRAGMA query_only=ON;' "$@"
}

check_database() {
    local path=$1
    local integrity foreign_keys
    integrity=$(read_database "$path" "PRAGMA integrity_check;")
    [[ "$integrity" == "ok" ]] || {
        echo "integrity_check failed for the rehearsal copy: $integrity" >&2
        return 1
    }
    foreign_keys=$(read_database "$path" "PRAGMA foreign_key_check;")
    [[ -z "$foreign_keys" ]] || {
        echo "foreign_key_check failed for the rehearsal copy:" >&2
        printf '%s\n' "$foreign_keys" >&2
        return 1
    }
}

table_fingerprint() {
    local table=$1
    if [[ $(read_database "$database_path" \
        "SELECT COUNT(*) FROM sqlite_schema WHERE type='table' AND name='$table';") == "0" ]]
    then
        printf 'absent'
        return
    fi

    case "$table" in
        xp_event)
            read_database "$database_path" \
                "SELECT COUNT(*) || ':' || printf('%.17g', COALESCE(SUM(xp), 0)) FROM xp_event;"
            ;;
        game_event)
            # Rebuilt by v42 (copy, drop, rename), so a count alone could hide
            # a row copied wrongly. The shell's .sha3sum hashes row content,
            # not the table definition, so it is unchanged by a faithful copy.
            # An empty or malformed hash would make the comparison vacuous, so
            # it stops the rehearsal instead (callers assign this under set -e).
            local game_event_hash
            game_event_hash=$(read_database "$database_path" ".sha3sum game_event" || true)
            if [[ ! "$game_event_hash" =~ ^[0-9a-f]{56,128}\|game_event$ ]]; then
                echo "sqlite3 did not return a content hash for game_event (got '${game_event_hash}')." >&2
                exit 70
            fi
            printf '%s:%s' \
                "$(read_database "$database_path" "SELECT COUNT(*) FROM game_event;")" \
                "$game_event_hash"
            ;;
        exercise_template)
            # Every row, column by column. The server adds Ironroad's own
            # exercises as it starts, but this script starts no server, so here
            # nothing may change. Only the columns the table had are read,
            # because a migration that adds one changes none of them.
            local exercise_hash
            exercise_hash=$(read_database "$database_path" \
                "SELECT $exercise_columns FROM exercise_template ORDER BY id;" \
                | python3 -c 'import hashlib, sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())') || {
                echo "The exercises could not be read." >&2
                exit 70
            }
            printf '%s:%s' \
                "$(read_database "$database_path" "SELECT COUNT(*) FROM exercise_template;")" \
                "$exercise_hash"
            ;;
        *)
            read_database "$database_path" "SELECT COUNT(*) FROM $table;"
            ;;
    esac
}

check_database "$database_path"

# Reserved migration IDs may have shipped in a different order. For example,
# an existing W1 database has v33 before the subsequently registered v23.
# GRDB retains that applied prefix and appends only missing registrations.
before_migrations=""
if [[ $(read_database "$database_path" \
    "SELECT COUNT(*) FROM sqlite_schema WHERE type='table' AND name='grdb_migrations';") == "1" ]]
then
    before_migrations=$(read_database "$database_path" \
        "SELECT identifier FROM grdb_migrations ORDER BY rowid;")
fi

# These are the business records an additive schema migration must not erase or
# rescore. Tables absent from an old schema are allowed to be created later.
protected_tables=(
    xp_award
    xp_event
    rolling_best
    exercise_template
    workout_log
    workout_exercise
    workout_set
    workout_set_xp
    game_event
    game_event_skill_award
    game_event_presentation
    game_event_progression
    event_receipt
    push_delivery
    workout_level_up_notice
)
# A migration that rebuilds game_event drops the parent of every table with a
# foreign key to it. Protect each such child too, including any added after
# this list was written.
while IFS= read -r child_table; do
    [[ -n "$child_table" ]] || continue
    case " ${protected_tables[*]} " in
        *" $child_table "*) ;;
        *) protected_tables+=("$child_table") ;;
    esac
done < <(read_database "$database_path" \
    "SELECT DISTINCT m.name FROM sqlite_schema m JOIN pragma_foreign_key_list(m.name) f
     WHERE m.type='table' AND lower(f.\"table\")='game_event' ORDER BY m.name;")
exercise_columns=$(read_database "$database_path" \
    "SELECT group_concat('quote(\"' || name || '\")', ', ') FROM pragma_table_info('exercise_template');")
before_fingerprints=()
for table in "${protected_tables[@]}"; do
    before=$(table_fingerprint "$table")
    before_fingerprints+=("$before")
done

repository_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)

printf 'Build: %s\nSwiftPM cache: %s\nCompiler jobs: %s\n' "$scratch_directory" "$package_cache" "$jobs"
printf 'Configuration: %s; security: %s\n' "$work_directory/config" "$work_directory/security"
printf 'Module caches: %s; %s\nTemporary: %s\n' "$module_cache" "$clang_module_cache" "$TMPDIR"
echo "Running the focused migration test suite..."
(cd -- "$repository_root" && bash "$repository_root/tools/scripts/test.sh" \
    "${swiftpm_arguments[@]}" --filter DatabaseTests)

# SwiftPM's REPL dylib contains the package modules without requiring a new
# operations executable target. The first command builds that dylib and exits;
# the second imports the persistence module directly, so only
# IronroadDatabase.init/migrations run. No HTTP listener, retry worker, Energy
# timeout service, or external network client is started.
echo "Building the package migration module..."
printf ':quit\n' \
    | swift run --package-path "$repository_root/game" "${swiftpm_arguments[@]}" --repl
debug_binary_directory=$(swift build \
    --package-path "$repository_root/game" "${swiftpm_arguments[@]}" --show-bin-path)
repl_library=$(find "$debug_binary_directory" -maxdepth 1 \
    -name 'lib*__REPL.dylib' -type f -print | head -n 1)
if [[ -z "$repl_library" ]]; then
    echo "SwiftPM did not produce its package REPL library." >&2
    exit 70
fi
repl_link_name=$(basename -- "$repl_library")
repl_link_name=${repl_link_name#lib}
repl_link_name=${repl_link_name%.dylib}

repl_arguments=(
    -I "$debug_binary_directory"
    -L "$debug_binary_directory"
    "-l${repl_link_name}"
    -module-cache-path "$module_cache"
    -Xcc "-fmodules-cache-path=$clang_module_cache"
)
if [[ -d "$debug_binary_directory/Modules" ]]; then
    repl_arguments+=(-I "$debug_binary_directory/Modules")
fi
# Use the maps SwiftPM actually passed to this module's compiler. Recursively
# importing checkout maps also loads unused SQLCipher, benchmark and test maps.
# Compiler inputs cover both classic module.modulemap and Xcode-generated
# GeneratedModuleMaps/<Module>.modulemap layouts without guessing filenames.
module_map_list="$work_directory/module-maps.list"
python3 - "$debug_binary_directory/description.json" "$scratch_directory" > "$module_map_list" <<'PYMAPS'
import json
from pathlib import Path
import sys

try:
    plan = json.loads(Path(sys.argv[1]).read_text())
    scratch = Path(sys.argv[2]).resolve()
    maps = []
    for command in plan["swiftCommands"].values():
        if command.get("moduleName") != "IronroadPersistence":
            continue
        for argument in command.get("otherArguments", []):
            prefix = "-fmodule-map-file="
            if argument.startswith(prefix):
                path = Path(argument[len(prefix):])
                if not path.is_absolute() or not path.resolve().is_relative_to(scratch) or not path.is_file():
                    raise ValueError("a compiler module map is missing or outside the explicit scratch directory")
                if str(path) not in maps:
                    maps.append(str(path))
    if not maps:
        raise ValueError("the persistence compiler has no recorded module maps")
except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
    print(f"Cannot resolve migration module maps from SwiftPM's build plan: {error}", file=sys.stderr)
    sys.exit(70)
for path in maps:
    sys.stdout.buffer.write(path.encode() + b"\0")
PYMAPS
while IFS= read -r -d '' module_map; do
    repl_arguments+=(-I "$(dirname -- "$module_map")" -Xcc "-fmodule-map-file=$module_map")
done < "$module_map_list"

echo "Applying only the production GRDB migrator to the disposable copy..."
export IRONROAD_REHEARSAL_DATABASE="$database_path"
set +e
# Execute noninteractively: an import error cannot be followed by further
# REPL input, and the interpreter's exit status remains meaningful.
repl_output=$(swift "${repl_arguments[@]}" -e '
import Foundation
import IronroadPersistence
do {
    let path = ProcessInfo.processInfo.environment["IRONROAD_REHEARSAL_DATABASE"]!
    _ = try IronroadDatabase(path: path)
    print("IRONROAD_MIGRATION_OK")
} catch {
    print("Migration failed: \(error)")
    exit(1)
}
' 2>&1)
repl_status=$?
set -e
unset IRONROAD_REHEARSAL_DATABASE

if [[ "$repl_status" -ne 0 ]] \
    || ! printf '%s\n' "$repl_output" | grep -Fxq 'IRONROAD_MIGRATION_OK'
then
    echo "The package migrator did not complete successfully." >&2
    printf '%s\n' "$repl_output" >&2
    echo "The copy was left in place for inspection; nothing was deleted." >&2
    exit 70
fi

check_database "$database_path"

# The ledger this rehearsal expects comes from the package itself, not from a
# literal list here. A literal drifts the moment a migration is added and
# nobody remembers to update every place that copied it — which is exactly how
# this script came to expect only through v8 while the database registered
# eleven migrations. `ironroad-server --print-migrations` prints
# `IronroadDatabase.registeredMigrationIdentifiers` and exits before reading
# configuration, opening a database, or starting a listener.
#
# Rejected: a new executable target just for this (a package target is heavier
# than a flag on an existing one); `swift test --filter MigrationLedgerTests`
# writing the list to a file (a test with a file-writing side effect, and a
# second thing to keep in sync with the flag below already proves the same
# fact more directly in-process).
echo "Reading the registered migration ledger from the package..."
registered_migrations=$(swift run --package-path "$repository_root/game" \
    "${swiftpm_arguments[@]}" ironroad-server --print-migrations)
expected_migrations=$(python3 "$repository_root/tools/qa/migration_ledger.py" \
    "$before_migrations" "$registered_migrations")
actual_migrations=$(read_database "$database_path" \
    "SELECT identifier FROM grdb_migrations ORDER BY rowid;")
if [[ "$actual_migrations" != "$expected_migrations" ]]; then
    echo "Unexpected migration ledger after rehearsal:" >&2
    printf '%s\n' "$actual_migrations" >&2
    exit 65
fi

for index in "${!protected_tables[@]}"; do
    table=${protected_tables[$index]}
    before=${before_fingerprints[$index]}
    if [[ "$before" == "absent" ]]; then
        continue
    fi
    after=$(table_fingerprint "$table")
    if [[ "$after" != "$before" ]]; then
        echo "Protected data changed in $table (before $before, after $after)." >&2
        exit 65
    fi
done

last_migration=$(printf '%s\n' "$actual_migrations" | tail -n 1)
echo "Migration rehearsal passed: $database_path"
echo "Applied through ${last_migration}; integrity and foreign keys pass; protected row counts, XP sum, game_event rows and exercises are unchanged."
