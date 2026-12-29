#!/usr/bin/env bash
#
# Create and verify a consistent SQLite backup without changing the source.
#
# Both paths are mandatory. The destination must not exist, and this script
# never removes or replaces a file. SQLite's online backup API includes
# committed WAL content safely while the source application remains open.

set -euo pipefail

usage() {
    cat >&2 <<'EOF'
Usage: ./tools/scripts/verify-sqlite-backup.sh SOURCE.sqlite NEW-BACKUP.sqlite

The source must already exist. The destination and its -wal/-shm sidecars must
not exist. No production path is assumed and no file is deleted on failure.
EOF
}

if [[ "$#" -ne 2 ]]; then
    usage
    exit 64
fi

command -v sqlite3 >/dev/null || {
    echo "sqlite3 is required." >&2
    exit 69
}

source_argument=$1
target_argument=$2

if [[ ! -f "$source_argument" || ! -r "$source_argument" ]]; then
    echo "Source is not a readable regular file: $source_argument" >&2
    exit 66
fi

if [[ -e "$target_argument" || -L "$target_argument" \
      || -e "${target_argument}-wal" || -L "${target_argument}-wal" \
      || -e "${target_argument}-shm" || -L "${target_argument}-shm" ]]; then
    echo "Destination or a destination sidecar already exists; refusing to overwrite it." >&2
    exit 73
fi

source_directory=$(cd -- "$(dirname -- "$source_argument")" && pwd -P)
target_directory=$(cd -- "$(dirname -- "$target_argument")" && pwd -P)
source_path="${source_directory}/$(basename -- "$source_argument")"
target_path="${target_directory}/$(basename -- "$target_argument")"

if [[ "$source_path" == "$target_path" ]]; then
    echo "Source and destination resolve to the same path." >&2
    exit 64
fi

if [[ ! -w "$target_directory" ]]; then
    echo "Destination directory is not writable: $target_directory" >&2
    exit 73
fi

# The sqlite3 dot-command parser accepts a double-quoted path. Reject the only
# characters that could break that single command instead of trying to invent
# a second layer of shell/SQLite escaping.
case "$target_path" in
    *'"'*|*$'\n'*|*$'\r'*)
        echo "Destination path must not contain a quote or newline." >&2
        exit 64
        ;;
esac

# Backups can contain personal training history. Keep newly-created files
# private even when the caller's normal umask is permissive.
umask 077

echo "Creating a consistent SQLite backup..."
if ! sqlite3 -readonly "$source_path" \
    ".timeout 10000" \
    ".backup \"$target_path\""
then
    echo "Backup failed. Any partial destination was left in place for explicit inspection; nothing was deleted." >&2
    exit 74
fi

# SQLite's backup API copies the source journal mode. A WAL-mode backup is
# complete, but a brand-new read-only connection cannot create the shared-memory
# sidecar it needs for its first open. Normalize only the new destination to
# DELETE mode so the verified main file is self-contained. The source remains
# read-only throughout.
journal_mode=$(sqlite3 "$target_path" "PRAGMA journal_mode=DELETE;")
if [[ "$journal_mode" != "delete" ]]; then
    echo "Could not normalize the new backup to a self-contained journal mode." >&2
    exit 65
fi

integrity=$(sqlite3 -readonly "$target_path" "PRAGMA integrity_check;")
if [[ "$integrity" != "ok" ]]; then
    echo "Backup integrity_check failed:" >&2
    printf '%s\n' "$integrity" >&2
    exit 65
fi

foreign_key_failures=$(sqlite3 -readonly "$target_path" "PRAGMA foreign_key_check;")
if [[ -n "$foreign_key_failures" ]]; then
    echo "Backup foreign_key_check found violations:" >&2
    printf '%s\n' "$foreign_key_failures" >&2
    exit 65
fi

schema_objects=$(sqlite3 -readonly "$target_path" \
    "SELECT COUNT(*) FROM sqlite_schema WHERE type IN ('table', 'index', 'view', 'trigger');")
if [[ ! "$schema_objects" =~ ^[0-9]+$ || "$schema_objects" -eq 0 ]]; then
    echo "Backup contains no SQLite schema objects." >&2
    exit 65
fi

bytes=$(wc -c < "$target_path" | tr -d '[:space:]')
migrations="not present"
if [[ $(sqlite3 -readonly "$target_path" \
    "SELECT COUNT(*) FROM sqlite_schema WHERE type='table' AND name='grdb_migrations';") == "1" ]]
then
    migrations=$(sqlite3 -readonly "$target_path" \
        "SELECT group_concat(identifier, ', ') FROM (SELECT identifier FROM grdb_migrations ORDER BY rowid);")
fi

echo "Backup verified: $target_path"
echo "Size: ${bytes} bytes; schema objects: ${schema_objects}"
echo "Recorded migrations: ${migrations:-none}"
