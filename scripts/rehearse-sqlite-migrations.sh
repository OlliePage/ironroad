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
  ./scripts/rehearse-sqlite-migrations.sh COPY.rehearsal.sqlite --confirm-disposable-copy

The database is modified in place. It must be a closed, local, disposable copy
whose filename ends in .rehearsal.sqlite. /data paths, symlinks, and the
DATABASE_PATH environment value are refused. Nothing is deleted.
EOF
}

if [[ "$#" -ne 2 || "$2" != "--confirm-disposable-copy" ]]; then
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

check_database() {
    local path=$1
    local integrity foreign_keys
    integrity=$(sqlite3 -readonly "$path" "PRAGMA integrity_check;")
    [[ "$integrity" == "ok" ]] || {
        echo "integrity_check failed for the rehearsal copy: $integrity" >&2
        return 1
    }
    foreign_keys=$(sqlite3 -readonly "$path" "PRAGMA foreign_key_check;")
    [[ -z "$foreign_keys" ]] || {
        echo "foreign_key_check failed for the rehearsal copy:" >&2
        printf '%s\n' "$foreign_keys" >&2
        return 1
    }
}

table_fingerprint() {
    local table=$1
    if [[ $(sqlite3 -readonly "$database_path" \
        "SELECT COUNT(*) FROM sqlite_schema WHERE type='table' AND name='$table';") == "0" ]]
    then
        printf 'absent'
        return
    fi

    case "$table" in
        xp_event)
            sqlite3 -readonly "$database_path" \
                "SELECT COUNT(*) || ':' || printf('%.17g', COALESCE(SUM(xp), 0)) FROM xp_event;"
            ;;
        game_event)
            # Rebuilt by v42 (copy, drop, rename), so a count alone could hide
            # a row copied wrongly. The shell's .sha3sum hashes row content,
            # not the table definition, so it is unchanged by a faithful copy.
            # An empty or malformed hash would make the comparison vacuous, so
            # it stops the rehearsal instead (callers assign this under set -e).
            local game_event_hash
            game_event_hash=$(sqlite3 -readonly "$database_path" ".sha3sum game_event" || true)
            if [[ ! "$game_event_hash" =~ ^[0-9a-f]{56,128}\|game_event$ ]]; then
                echo "sqlite3 did not return a content hash for game_event (got '${game_event_hash}')." >&2
                exit 70
            fi
            printf '%s:%s' \
                "$(sqlite3 -readonly "$database_path" "SELECT COUNT(*) FROM game_event;")" \
                "$game_event_hash"
            ;;
        *)
            sqlite3 -readonly "$database_path" "SELECT COUNT(*) FROM $table;"
            ;;
    esac
}

check_database "$database_path"

# Reserved migration IDs may have shipped in a different order. For example,
# an existing W1 database has v33 before the subsequently registered v23.
# GRDB retains that applied prefix and appends only missing registrations.
before_migrations=""
if [[ $(sqlite3 -readonly "$database_path" \
    "SELECT COUNT(*) FROM sqlite_schema WHERE type='table' AND name='grdb_migrations';") == "1" ]]
then
    before_migrations=$(sqlite3 -readonly "$database_path" \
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
done < <(sqlite3 -readonly "$database_path" \
    "SELECT DISTINCT m.name FROM sqlite_schema m JOIN pragma_foreign_key_list(m.name) f
     WHERE m.type='table' AND lower(f.\"table\")='game_event' ORDER BY m.name;")
before_fingerprints=()
for table in "${protected_tables[@]}"; do
    before_fingerprints+=("$(table_fingerprint "$table")")
done

repository_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)

echo "Running the focused migration test suite..."
swift test --package-path "$repository_root" --filter DatabaseTests

# SwiftPM's REPL dylib contains the package modules without requiring a new
# operations executable target. The first command builds that dylib and exits;
# the second imports the persistence module directly, so only
# IronroadDatabase.init/migrations run. No HTTP listener, retry worker, Energy
# timeout service, or external network client is started.
echo "Building the package migration module..."
printf ':quit\n' \
    | swift run --package-path "$repository_root" --repl >/dev/null 2>&1
debug_binary_directory=$(swift build \
    --package-path "$repository_root" --show-bin-path)
repl_library=$(find "$debug_binary_directory" -maxdepth 1 \
    -name 'lib*__REPL.dylib' -type f -print | head -n 1)
if [[ -z "$repl_library" ]]; then
    echo "SwiftPM did not produce its package REPL library." >&2
    exit 70
fi
repl_link_name=$(basename -- "$repl_library")
repl_link_name=${repl_link_name#lib}
repl_link_name=${repl_link_name%.dylib}
module_cache="${debug_binary_directory}/ModuleCache"

repl_arguments=(
    -I "$debug_binary_directory"
    -L "$debug_binary_directory"
    "-l${repl_link_name}"
    -module-cache-path "$module_cache"
)
while IFS= read -r module_map; do
    repl_arguments+=(-I "$(dirname -- "$module_map")")
done < <(find "$repository_root/.build/checkouts" "$debug_binary_directory" \
    -name module.modulemap -type f -print)

echo "Applying only the production GRDB migrator to the disposable copy..."
export IRONROAD_REHEARSAL_DATABASE="$database_path"
set +e
repl_output=$(printf '%s\n' \
    'import Foundation' \
    'import IronroadPersistence' \
    'do { let path = ProcessInfo.processInfo.environment["IRONROAD_REHEARSAL_DATABASE"]!; _ = try IronroadDatabase(path: path); print("IRONROAD_MIGRATION_OK") }' \
    ':quit' \
    | swift repl "${repl_arguments[@]}" 2>&1)
repl_status=$?
set -e
unset IRONROAD_REHEARSAL_DATABASE

if [[ "$repl_status" -ne 0 ]] \
    || ! printf '%s\n' "$repl_output" | grep -q 'IRONROAD_MIGRATION_OK'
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
registered_migrations=$(swift run --package-path "$repository_root" \
    ironroad-server --print-migrations)
expected_migrations=$(python3 "$repository_root/tools/qa/migration_ledger.py" \
    "$before_migrations" "$registered_migrations")
actual_migrations=$(sqlite3 -readonly "$database_path" \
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
echo "Applied through ${last_migration}; integrity and foreign keys pass; protected row counts, XP sum and game_event rows are unchanged."
