# Rook Workout Match Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal** Give players an optional match, a running comparison and a way to spot a change of lead during a saved lifting routine.

**Architecture** Extend the existing optional draft state in IronroadCore. Calculate both sides with one snapshot using the existing workout scorer. The shared store refreshes a presentation value on edits. Native views consume it without changing the player's target or logged XP.

**Tech stack** Swift 6, Swift Testing, SwiftUI on iOS, iPadOS and watchOS.

## 1. Offer and score

- [x] Add behaviour tests in game/tests/IronroadCoreTests/LiveWorkoutScorerTests.swift for choice, missed offer, solo equivalence, paired totals, preview accuracy and undo. Run the focused tests and confirm failure before changing production code.
- [x] Extend LiveWorkout.swift and RookWorkout.swift with optional draft state. Preserve old drafts and the original set identities. Resolve ignored invitations only after a valid comparable log.
- [x] Use LiveWorkoutScorer.swift to total comparable working sets on copies at one instant. Suppress unavailable predictions and compare with an actual logged next set in tests.
- [x] Run the focused scorer, draft, Rook and live-workout tests. Check corrected, added and skipped rows and an older draft. Commit the rules with their tests.

## 2. Present the match

- [x] In LiveWorkoutStore.swift and WorkoutLogCopy.swift expose the invitation, score and preview using the tested state. Keep the offer out of submitted workout data.
- [x] In LiveWorkoutScreen.swift present an inline choice and lead without covering totals or obscuring the rep strip. In WatchTrainHost.swift and WatchRestScreen.swift support an independent recording and preserve companion behaviour.
- [x] Check the changed sources against both Apple SDKs. Add a separate release note and commit. Keep the PR out of the pilot build.

## 3. Put the match on each device

- [x] Replace the crowded totals on the phone with a single margin and a score disclosure. Put Rook's portrait in the challenge, the column heading and the rep strip.
- [x] Use the matched rows to align a separate wide iPad log. Verify the displayed row XP totals through logging and undo.
- [x] Give the Watch an illustrated rest scene and mark Rook's count in the active set. Keep the solo road available.
- [x] Compare simulator captures to each device's reference. Record behavioural and visual differences separately.

## 4. Before delivering the follow-up

- [ ] On the combined app verify ordinary, offered, declined, matched, corrected and resumed sessions. Check the narrowest supported screen, a wide iPad and a Watch. Compare the same solo submission and forged balance.
- [ ] Review the result persistence, end-of-workout sequence and larger device layouts in the [design](../specs/2026-12-30-rook-workout-match.md) as independent changes before announcing a complete rivalry.

## Device evidence, 30 December

The combined simulator build at `4eae69ba2` used isolated practice inputs on iPhone, a 46 mm Watch and a landscape 11-inch iPad. The phone showed separate rival and record marks at nine reps. The Watch showed the marker fallback, invitation and illustrated rest. The iPad showed 3,278 versus 3,064 match XP and kept warm-ups out of Rook’s score. The landscape screen test passed. Xcode’s optional simulator diagnostics were stopped after that pass. Its attachment and the export had identical hashes.

These screens still differ visually from their studies, particularly the separate match and total XP on iPad and the second line in the Watch capsule. The later invitation, high rep and swipe-back changes are outside this capture. The Watch can return to rest without accepting. Check that gesture and the phone’s warm-up handover on device before rollout.

## Updated device evidence, 30 December

The Debug build from `513c6b25c` passed the landscape iPad journey with controlled practice inputs. Both columns show 3,064 XP over the same two lifts and the warm-ups stay on the player's side. The bench view on iPhone gives way to personal history during rest. At equal scores the picker keeps eight selected while showing that nine takes the lead. The Watch shows a full bench scene and a single line after the opening margin. The newer portrait, the space opposite the warm-ups and the absent wager remain visible differences. The captures document layout, not release readiness. The iOS and Watch SDK checks and artwork validation passed.

### Follow-up comparison

The 46 mm Watch rest scene passed a second side-by-side review with the chosen training portrait, which replaces the earlier profile. The extra margin state remains a separate review. At `1d7e9cce6` the phone column gives the XP award a separate gutter, centres the portrait and name over the comparison, and trims space above the table. The iOS SDK check passed. The spacing still needs native comparison.
