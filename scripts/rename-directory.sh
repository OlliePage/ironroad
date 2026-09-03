#!/bin/bash
# Move the checkout from ~/Developer/fitscape to ~/Developer/ironroad.
#
# This is the last step of the rename. Everything else — sources, targets, the
# GitHub remote, the Fly app, the spec — was done in db8ea55. What remains is
# the containing folder, and one string that follows it: XcodeGen names the
# project's root group after the directory, so `project.pbxproj` says
# `name = fitscape` for no other reason. Nothing needs editing; regenerating
# after the move clears it.
#
# Run from anywhere outside the directory being moved:
#
#     cd ~ && ~/Developer/fitscape/scripts/rename-directory.sh
#
# Then commit the regenerated project file.

set -euo pipefail

old="$HOME/Developer/fitscape"
new="$HOME/Developer/ironroad"

# A directory cannot be moved out from under the shell standing in it.
case "$PWD/" in
    "$old"/*) echo "error: run this from outside $old — try 'cd ~' first." >&2; exit 1 ;;
esac

if [ ! -d "$old" ]; then
    echo "$old does not exist. Already moved?" >&2
    exit 1
fi
if [ -e "$new" ]; then
    echo "error: $new already exists. Refusing to overwrite." >&2
    exit 1
fi

# Linked worktrees hold the absolute path of the main checkout, and the main
# checkout holds the absolute path of each worktree. Both sides break on a
# move, and `git worktree repair` is what puts them back. Uncommitted work in
# one is a strong sign an agent is mid-task: the move will not lose the work,
# but it will break that agent's shell on its next absolute path.
echo "Checking worktrees…"
dirty=""
while read -r w; do
    [ -d "$w" ] || continue
    if [ -n "$(git -C "$w" status --porcelain 2>/dev/null)" ]; then
        dirty="$dirty  $w"$'\n'
    fi
done < <(git -C "$old" worktree list --porcelain | awk '/^worktree /{print $2}')

if [ -n "$dirty" ]; then
    echo "error: uncommitted work in:" >&2
    printf '%s' "$dirty" >&2
    echo "Let those finish and commit before moving the directory." >&2
    exit 1
fi

echo "Moving $old -> $new"
mv "$old" "$new"

echo "Repairing worktree links…"
git -C "$new" worktree repair
git -C "$new" worktree list | sed 's/^/  /'

if command -v xcodegen > /dev/null 2>&1; then
    echo "Regenerating the Xcode project…"
    (cd "$new" && xcodegen generate --quiet)
else
    echo "xcodegen not found — run 'xcodegen generate' in $new before opening Xcode." >&2
fi

echo
echo "Residual references to the old directory name:"
if git -C "$new" grep -ril 'fitscape' -- . > /dev/null 2>&1; then
    git -C "$new" grep -ril 'fitscape' -- . | sed 's/^/  /'
    echo "  ^ these need attention"
else
    echo "  none"
fi

echo
echo "Uncommitted changes to review and commit:"
git -C "$new" status --short | sed 's/^/  /'
echo
echo "Done. The old path no longer exists — any shell still sitting in it must cd."
