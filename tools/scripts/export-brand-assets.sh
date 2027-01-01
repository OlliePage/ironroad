#!/usr/bin/env bash
# Export the approved brand sources without regenerating or redrawing them.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
brand="$root/design/branding"
exports="$brand/exports"
mkdir -p "$exports"

for size in 1024 512 256 180 120 60 40 32; do
  sips -z "$size" "$size" "$root/design/app-icon-source.png" \
    --out "$exports/iron-road-icon-$size.png" >/dev/null
done
cp "$exports/iron-road-icon-1024.png" \
  "$root/app/sources/Shared/SkillAssets.xcassets/AppIcon.appiconset/AppIcon.png"
cp "$exports/iron-road-icon-1024.png" \
  "$root/app/sources/Shared/SkillAssets.xcassets/WatchAppIcon.appiconset/WatchAppIcon.png"

cp "$exports/iron-road-icon-1024.png" \
  "$root/app/sources/watchOS/WristBrand.xcassets/WatchAppIcon.appiconset/WatchAppIcon.png"

for treatment in painted gold; do
  for size in 512 256 128; do
    sips -z "$size" "$size" "$brand/iron-road-maul-$treatment.png" \
      --out "$exports/iron-road-maul-$treatment-$size.png" >/dev/null
  done
done
echo "Exported both Xcode app icons and the brand kit PNGs."
