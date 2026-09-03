#!/bin/bash
# Rewrite every Fitness XP / FitScape identifier to Ironroad.
#
# This is the script that produced commit db8ea55. It is kept because branches
# that were cut before that commit still carry the old names, and reconciling
# them is far simpler if the rename can be replayed than if it has to be
# resolved by hand.
#
# It is idempotent. Running it on an already-renamed tree changes nothing, so
# it is safe to run after any merge, rebase or cherry-pick.
#
# The intended reconciliation for a pre-rename branch is:
#
#     git merge -X theirs <branch>     # master's only conflicting content is
#                                      # the rename, so discarding it is correct
#     ./scripts/rename-to-ironroad.sh  # put the rename back, by script
#     xcodegen generate                # the .pbxproj is generated, never merged
#     swift test
#
# Run from the repository root.

set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

# Documents that record the rename itself, and must keep the old names to mean
# anything. Rewriting the runbook's cutover procedure turns "production is still
# fitness-xp, do not deploy" into "production is still ironroad", which is both
# false and the exact opposite of the warning it exists to give.
#
# This is not hypothetical: an earlier run of this script did precisely that.
is_excluded() {
    case "$1" in
        scripts/rename-to-ironroad.sh) return 0 ;;
        HANDOVER.md) return 0 ;;
        docs/operations/production-runbook.md) return 0 ;;
        docs/operations/ironroad-rename-completion.md) return 0 ;;
        docs/superpowers/plans/2026-09-02-multi-user-seams.md) return 0 ;;
        # Names `fitness-xp` as the app production still runs on, and sends the
        # reader to the runbook's section 0 first. Rewriting that turns a
        # cutover warning into a false all-clear.
        docs/operations/push-notifications.md) return 0 ;;
        # A completed plan whose step 1149 reads "rename FitnessXPWatchApp.swift
        # to IronroadWatchApp.swift". Rewriting the left-hand side collapses it
        # into an instruction to rename a file to itself — and, being clean
        # afterwards, the residual check below would never flag it.
        docs/superpowers/plans/2026-09-02-live-workout-notifications.md) return 0 ;;
    esac
    return 1
}

echo "Rewriting identifiers…"

git ls-files -z | while IFS= read -r -d '' file; do
    case "$file" in
        # Binary assets carry no identifiers and sed would corrupt them.
        *.png|*.jpg|*.jpeg|*.gif|*.pdf|*.ttf|*.otf|*.ico) continue ;;
        # The Xcode project is generated from project.yml. Never rewrite it;
        # delete it and run xcodegen instead.
        *.xcodeproj/*) continue ;;
    esac
    [ -f "$file" ] || continue
    if is_excluded "$file"; then
        echo "  skipping $file (records the rename)"
        continue
    fi

    # Order matters: the spaced and camel-cased forms must be replaced before
    # the bare lowercase one, or "Fitness XP" would survive as "Fitness XP".
    LC_ALL=C sed -i '' \
        -e 's/Fitness XP/Ironroad/g' \
        -e 's/FITNESS XP/IRONROAD/g' \
        -e 's/FitScape/Ironroad/g' \
        -e 's/FITSCAPE/IRONROAD/g' \
        -e 's/fitscape/ironroad/g' \
        -e 's/FitnessXP/Ironroad/g' \
        -e 's/FITNESSXP/IRONROAD/g' \
        -e 's/FITNESS_XP/IRONROAD/g' \
        -e 's/fitness_xp/ironroad/g' \
        -e 's/fitness-xp/ironroad/g' \
        -e 's/fitnessxp/ironroad/g' \
        "$file"
done

echo "Moving any files and directories still under the old names…"

move_if_present() {
    if [ -e "$1" ]; then
        git mv "$1" "$2"
        echo "  $1 -> $2"
    fi
}

move_if_present Sources/FitnessXPCore Sources/IronroadCore
move_if_present Sources/FitnessXPServer Sources/IronroadServer
move_if_present Sources/FitnessXPPersistence Sources/IronroadPersistence
move_if_present Sources/fitness-xp-server Sources/ironroad-server
move_if_present Tests/FitnessXPCoreTests Tests/IronroadCoreTests
move_if_present Tests/FitnessXPServerTests Tests/IronroadServerTests
move_if_present Tests/FitnessXPPersistenceTests Tests/IronroadPersistenceTests
move_if_present Tests/FitnessXPAppOrchestrationTests Tests/IronroadAppOrchestrationTests
move_if_present Apps/iOS/FitnessXPApp.swift Apps/iOS/IronroadApp.swift
move_if_present Apps/iOS/FitnessXP.entitlements Apps/iOS/Ironroad.entitlements
move_if_present Apps/Shared/FitnessXPStyle.swift Apps/Shared/IronroadStyle.swift
move_if_present Tests/iOSUITests/FitnessXPUISmokeTests.swift Tests/iOSUITests/IronroadUISmokeTests.swift
move_if_present fitness-xp-app-spec.md ironroad-app-spec.md
move_if_present "design/Fitness XP Mockups.dc.html" "design/Ironroad Mockups.dc.html"

# A branch cut before the rename may add files into a directory that has since
# moved. Merge any such strays into the renamed directory rather than leaving
# two parallel test targets that both half-work.
merge_stray_directory() {
    if [ -d "$1" ]; then
        echo "  merging stray $1 into $2"
        mkdir -p "$2"
        for stray in "$1"/*; do
            [ -e "$stray" ] || continue
            git mv "$stray" "$2/$(basename "$stray")"
        done
        rmdir "$1" 2>/dev/null || true
    fi
}

merge_stray_directory Tests/FitnessXPAppOrchestrationTests Tests/IronroadAppOrchestrationTests
merge_stray_directory Tests/FitnessXPCoreTests Tests/IronroadCoreTests
merge_stray_directory Tests/FitnessXPServerTests Tests/IronroadServerTests
merge_stray_directory Tests/FitnessXPPersistenceTests Tests/IronroadPersistenceTests

if [ -d FitnessXP.xcodeproj ]; then
    echo "Removing the stale generated Xcode project…"
    git rm -r -q --cached FitnessXP.xcodeproj > /dev/null 2>&1 || true
    rm -rf FitnessXP.xcodeproj
fi

echo
echo "Residual references to the old names, excluding the files that keep them"
echo "deliberately and anything generated or user-local:"
# --exclude=.git as well as --exclude-dir: inside a linked worktree, .git is a
# FILE containing the absolute path of the main checkout, so it legitimately
# mentions the old directory name and --exclude-dir does not cover it.
residual=$(grep -ril "fitnessxp\|fitness-xp\|fitscape\|fitness xp" . \
    --exclude-dir=.git \
    --exclude=.git \
    --exclude-dir=.build \
    --exclude-dir=.swiftpm \
    --exclude-dir='*.xcodeproj' \
    --exclude='rename-to-ironroad.sh' \
    --exclude='HANDOVER.md' \
    --exclude='production-runbook.md' \
    --exclude='ironroad-rename-completion.md' \
    --exclude='2026-09-02-multi-user-seams.md' \
    --exclude='push-notifications.md' \
    --exclude='2026-09-02-live-workout-notifications.md' \
    2>/dev/null || true)

if [ -n "$residual" ]; then
    echo "$residual" | sed 's/^/  /'
    echo "  ^ these need attention"
    exit 1
else
    echo "  none"
fi

echo
echo "Now run:"
echo "  xcodegen generate"
echo "  swift test"
