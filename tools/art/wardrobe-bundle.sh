#!/bin/bash
# Xcode runs this resource phase before signing each app.
set -euo pipefail

fail() {
    echo "error: $*" >&2
    exit 1
}

device="${1:-}"
[[ "$device" == phone || "$device" == watch || "$device" == widget ]] || fail "Unknown wardrobe build device"
root="$(cd -P -- "$(dirname -- "$0")/../.." && pwd)"
product="${FULL_PRODUCT_NAME:?}"
suffix=app
if [[ "$device" == widget ]]; then suffix=appex; fi
[[ "$product" == *."$suffix" && "$product" != */* && "${UNLOCALIZED_RESOURCES_FOLDER_PATH:?}" == "$product" ]] ||
    fail "Unexpected app resource path"
build_dir="$(cd -P -- "${TARGET_BUILD_DIR:?}" && pwd)"
app="$build_dir/$product"
[[ -d "$app" && ! -L "$app" ]] || fail "Expected an existing app build product"
body="$app/own-body"
[[ ! -L "$body" && ( ! -e "$body" || -d "$body" ) ]] || fail "Unsafe own-body destination"
index="$app/wardrobe.json"
origin="$app/wardrobe-origin.txt"
for metadata in "$index" "$origin"; do
    [[ ! -L "$metadata" && ( ! -e "$metadata" || -f "$metadata" ) ]] || fail "Unsafe wardrobe metadata destination"
done

compile_watch() {
    SDKROOT="$(xcrun --no-cache --sdk macosx --show-sdk-path)"
    export SDKROOT
    xcrun --no-cache --sdk macosx swift -module-cache-path "$TARGET_TEMP_DIR/WatchArtModules" \
        "$root/tools/art/watch-training.swift" "$root" "$app" "$@"
}

if [[ "$device" == widget ]]; then
    compile_watch --portraits-only
    exit 0
fi

sync_body() {
    # A mode change must also remove layers left by the previous build.
    /usr/bin/rsync --archive --checksum --delete "$1/" "$body/"
}

if [[ -z "${IRONROAD_WARDROBE_BASE_URL:-}" ]]; then
    if [[ "$device" == watch ]]; then
        compile_watch
    else
        sync_body "$root/design/assets/own-body"
    fi
    /bin/rm -f -- "$origin" "$index"
    exit 0
fi

export PYTHONDONTWRITEBYTECODE=1
if [[ -z "${IRONROAD_WARDROBE_PYTHON:-}" ]]; then
    for candidate in python3 /opt/homebrew/bin/python3 /usr/local/bin/python3; do
        if command -v "$candidate" >/dev/null && "$candidate" -c 'import PIL' >/dev/null 2>&1; then
            export IRONROAD_WARDROBE_PYTHON="$candidate"
            break
        fi
    done
fi
[[ -n "${IRONROAD_WARDROBE_PYTHON:-}" ]] ||
    fail "Optional wardrobe packaging requires an existing Python with Pillow. Set IRONROAD_WARDROBE_PYTHON to its executable."
export IRONROAD_WARDROBE_PYTHON

temp_dir="$(cd -P -- "${TARGET_TEMP_DIR:?}" && pwd)"
stage="$(/usr/bin/mktemp -d "$temp_dir/ironroad-wardrobe.XXXXXXXX")"
trap '/bin/rm -rf -- "$stage"' EXIT
trap 'exit 1' HUP INT TERM
export TMPDIR="$stage"
package="$stage/package"
if [[ "$device" == watch ]]; then
    compile_watch --stage-wardrobe "$package"
else
    "$IRONROAD_WARDROBE_PYTHON" "$root/tools/art/wardrobe_bundle.py" "$package"
fi
sync_body "$package/local/own-body"
/usr/bin/rsync --archive --checksum "$package/local/wardrobe.json" "$package/local/wardrobe-origin.txt" "$app/"
