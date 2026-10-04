# The loot box gets its own screen at the end of a workout result

## Symptom and intended behaviour

A TestFlight tester on an iPhone (4 Oct 2026) says the loot box "is hidden at the bottom. It should be its own
screen at the end." The screenshot shows the result for a Full Body workout: seven skill XP rows, then a small
LOOT BOX row ("Sealed. Tap to open." with an OPEN chip), then "Workout details" and "View levels". On a tall
result the row sits below the fold among the facts.

Intended: after the result, the player continues to a dedicated reward screen showing the casket on its own, opens it
there, sees the items, and finishes with Done. The result page no longer carries the casket.

## Status

Implemented on branch `claude/tf-loot-screen` (draft PR). The other half of the same submission (workout push
notifications) is handled by draft PR #306 (`claude/tf-workout-push`), which this branch does not touch. Drafts #283
and #281 are untouched.

## App and inspected commit

Iron Road, App Store Connect app 6817876444, repo OlliePage/ironroad, master `d6588b896`.

## Evidence

Marker: `testflight:local-apple:6817876444:AJmkrUGez9BSgr5Mg0176Q8`
evidence_sha256: `a8b2657c84f91dd9f8c44868138156309ef42052d1846dcf4ae259aa5d3501d6`

## Investigation

- `Apps/iOS/PhoneWorkoutOutcomeScreen.swift` `canonical(_:)` rendered `PhoneSealedRewardView` as the first item of
  phase 3, inside the same ScrollView as the skill rows, above `finalFacts` and the action buttons.
- The reveal state machine (`Apps/Shared/Orchestration/SealedRewardReveal.swift`) and the idempotent open
  (`openReward(of:)`) are independent of where the view is placed, so the move is presentational.
- Celebration design (`docs/superpowers/specs/2026-10-03-celebrations-design.md`, PR #284): casket opened is a
  medium moment with a medium haptic, and concept `03-medium-casket` says the casket replaces "today's plain
  black casket screen", framed in stone and bronze. The medium haptic already fires on a fresh open
  (`feedback.celebrate(.medium)`) and is kept. The framed art, items rising in an arc and TAKE ALL belong to
  phase 2 of that design, which waits on Ollie's art choices (`nt-celebrations`); this change reuses the existing
  stone-and-bronze casket row so phase 2 can restyle one dedicated screen later.
- PR #276 (diary reward chest tidy-ups) concerns the diary chest, not the workout result; unaffected.

## Change steps

1. `RewardScreenFlow` (pure, in `SealedRewardReveal.swift`): the result's main button is "Continue" while a drop
   exists and is not yet open, otherwise the stored action; the reward screen offers Done once opened.
2. `PhoneWorkoutOutcomeScreen`: remove the inline casket, push a reward screen from "Continue", keep opening,
   NEW badges and the haptic unchanged; Done dismisses. Without an opener (previews) Done is always offered.
3. Roadmap node `nt-reward-own-screen`, connected into `go-prod-ready`.

## Acceptance

- Unit test: `RewardScreenFlow` leads to the reward screen for sealed, opening and failed drops, and returns to the
  stored action once opened; Done appears only when opened.
- `swift test` filters for sealed reward and display copy pass; iOS scheme builds.

## Open questions

- The framed casket art, rising items and TAKE ALL wording from concept 03 await Ollie's choices in the
  celebrations design.
- After opening, Done closes the result rather than running the stored "open loot" action (which would go to the
  bag); the bag is reachable from the inventory tab.
