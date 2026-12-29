#!/usr/bin/env bash
# Regenerate Ironroad.xcodeproj with the pinned XcodeGen, from any folder name.
#
# XcodeGen names the local package reference after the checkout's directory,
# so `xcodegen generate` in a folder called anything but `ironroad` (a
# worktree, a clone named after the old project) produces a two-line drift in
# project.pbxproj: the group child `/* ironroad */` becomes `/* <folder> */`
# with a different generated id. CI checks out as `ironroad` and so never sees
# it; local sessions did, and kept committing or stashing it. This script runs
# the generator, then restores the committed name and id, so the result is
# byte-identical to what a checkout named `ironroad` produces.
#
#   tools/scripts/regenerate-project.sh          # regenerate after adding files
#   tools/scripts/regenerate-project.sh --check  # regenerate and fail if the
#                                          # committed project differs
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"
want_version="2.46.0"
have_version=$(xcodegen --version 2>/dev/null | sed -E 's/^Version: //') || {
  echo "regenerate-project: xcodegen $want_version is required (brew install xcodegen)"; exit 2; }
if [ "$have_version" != "$want_version" ]; then
  echo "regenerate-project: xcodegen $want_version is pinned; found $have_version"; exit 2
fi

xcodegen generate --quiet

folder=$(basename "$root")
pbx="Ironroad.xcodeproj/project.pbxproj"
if [ "$folder" != "ironroad" ]; then
  # The generated id for the folder reference; both its definition and the
  # Packages group's child entry carry it.
  # XcodeGen quotes the name when it contains a hyphen ("ironroad-fightgates").
  id=$(grep -E "/\* ${folder} \*/ = \{isa = PBXFileReference; lastKnownFileType = folder; name = \"?${folder}\"?; path = \.;" "$pbx" \
       | sed -E 's/^[[:space:]]*([0-9A-F]{24}) .*/\1/' | head -1 || true)
  if [ -n "$id" ]; then
    sed -i '' \
      -e "s|${id} /\* ${folder} \*/|4C715155EFC4CE7756913266 /* ironroad */|g" \
      -e "s|name = \"${folder}\"; path = \.;|name = ironroad; path = .;|" \
      -e "s|name = ${folder}; path = \.;|name = ironroad; path = .;|" \
      "$pbx"
    # XcodeGen writes each section's entries in object-id order, so the
    # renamed reference must move to where its restored id sorts.
    python3 - "$pbx" <<'PY'
import re, sys
path = sys.argv[1]
text = open(path, encoding="utf-8").read()
begin, end = "/* Begin PBXFileReference section */\n", "/* End PBXFileReference section */"
head, rest = text.split(begin, 1)
body, tail = rest.split(end, 1)
lines = body.splitlines(keepends=True)
entries = sorted(lines, key=lambda l: re.match(r"\s*([0-9A-F]{24})", l).group(1) if re.match(r"\s*[0-9A-F]{24}", l) else "")
open(path, "w", encoding="utf-8").write(head + begin + "".join(entries) + end + tail)
PY
  else
    echo "regenerate-project: could not find the '${folder}' package reference to normalise; inspect git diff -- $pbx"
    exit 1
  fi
fi

# XcodeGen 2.46.0 derives this scheme's BuildableName from the target name,
# but project.yml deliberately sets PRODUCT_NAME to Ironroad on both apps.
# Xcode repairs IronroadWatch.app -> Ironroad.app when it opens the scheme,
# leaving a dirty shared scheme after every generation. Xcode 26.6 also
# serialises its false/default-only scheme as version 1.3 without empty
# argument lists. Match that representation without removing real arguments
# or non-default flags, so the IDE and reproducibility gate agree.
watch_scheme="Ironroad.xcodeproj/xcshareddata/xcschemes/IronroadWatch.xcscheme"
python3 - "$watch_scheme" <<'PY'
import re, sys
from pathlib import Path
path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
text = text.replace('BuildableName = "IronroadWatch.app"', 'BuildableName = "Ironroad.app"')
text = re.sub(r'\n      (?:runPostActionsOnFailure|onlyGenerateCoverageForSpecifiedTargets) = "NO">', '>', text)
text = text.replace('      <CommandLineArguments>\n      </CommandLineArguments>\n', '')
if not re.search(r'(?:runPostActionsOnFailure|onlyGenerateCoverageForSpecifiedTargets) = ', text):
    text = text.replace('   version = "1.7">', '   version = "1.3">')
path.write_text(text, encoding="utf-8")
PY

if [ "${1:-}" = "--check" ]; then
  python3 -m unittest discover -s tools/scripts/tests -p test_regenerate_project.py -q
  if git diff --quiet -- Ironroad.xcodeproj; then
    echo "regenerate-project: committed project is current"
  else
    echo "regenerate-project: committed project differs from the generator's output:"
    git diff --stat -- Ironroad.xcodeproj
    exit 1
  fi
else
  echo "regenerate-project: wrote $pbx (folder '$folder' normalised to 'ironroad')"
fi
