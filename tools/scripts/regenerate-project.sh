#!/usr/bin/env bash
# Regenerate app/Ironroad.xcodeproj from app/project.yml with the pinned XcodeGen.
#
# Usage:
#   tools/scripts/regenerate-project.sh          # write the project
#   tools/scripts/regenerate-project.sh --check  # regenerate and fail if the committed project differs
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"
want_version="2.46.0"
have_version=$(xcodegen --version 2>/dev/null | sed -E 's/^Version: //') || {
  echo "regenerate-project: xcodegen $want_version is required (brew install xcodegen)"; exit 2; }
if [ "$have_version" != "$want_version" ]; then
  echo "regenerate-project: xcodegen $want_version is pinned; found $have_version"; exit 2
fi

# XcodeGen makes the ids of files outside `app` from the name of the folder that the checkout
# is in. A link called `ironroad` gives every checkout and worktree the same ones.
named=$(mktemp -d)
trap 'rm -rf "$named"' EXIT
ln -s "$root" "$named/ironroad"
xcodegen generate --quiet --spec "$named/ironroad/app/project.yml"


pbx="app/Ironroad.xcodeproj/project.pbxproj"

# XcodeGen 2.46.0 derives this scheme's BuildableName from the target name,
# but app/project.yml deliberately sets PRODUCT_NAME to Ironroad on both apps.
# Xcode repairs IronroadWatch.app -> Ironroad.app when it opens the scheme,
# leaving a dirty shared scheme after every generation. Xcode 26.6 also
# serialises its false/default-only scheme as version 1.3 without empty
# argument lists. Match that representation without removing real arguments
# or non-default flags, so the IDE and reproducibility gate agree.
watch_scheme="app/Ironroad.xcodeproj/xcshareddata/xcschemes/IronroadWatch.xcscheme"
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
  if git diff --quiet -- app/Ironroad.xcodeproj; then
    echo "regenerate-project: committed project is current"
  else
    echo "regenerate-project: committed project differs from the generator's output:"
    git diff --stat -- app/Ironroad.xcodeproj
    exit 1
  fi
else
  echo "regenerate-project: wrote $pbx"
fi
