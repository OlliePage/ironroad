# Plan: the loot box opening animation is worth watching

**Status:** implemented on branch `claude/tf-loot-animation`, stacked on `claude/tf-loot-screen` (draft PR 310); retarget to `master` once that merges. Clock in `Apps/Shared/Orchestration/ChestOpeningTimeline.swift`, view in `Apps/iOS/PhoneSealedRewardView.swift`.
**Roadmap:** `nt-reward-opening-animation`.
**App and inspected commit:** Iron Road (App Store Connect app 6817876444), `master` at `d6588b896`.

## Symptom and intended behaviour

A TestFlight tester on an iPhone (4 Oct 2026, iOS 27.0.1) wrote "This animation is pathetic", fourteen seconds after reporting on the same screen that the loot box is hidden under the skill list and should be its own screen. The attached screenshot shows the result after tapping OPEN: a 54-point chest thumbnail in a small row now reading "Opened", a faint glow over it, and the item row below. Opening a loot box is the payoff of a workout, and it currently looks like a status label changing.

Intended: when the player taps the sealed chest on its own end-of-result screen, the chest opens as an event. The lid lifts around its hinge, molten gold light fills the chest and rises, the items rise out of the opening in an arc and settle into a row, new items carry the NEW badge, and a single "Take all" button closes the screen. It uses the casket plate in the frame from concept `03-medium-casket.png` and the medium celebration size from the celebrations design.

## Evidence

- Marker: `testflight:local-apple:6817876444:ADqxTPebih18LDD6pAAhbcg`
- evidence_sha256: `7cf2da94a70a47f52ab7e3f51985a9e6db78042bee273597902ce5f07f263853`
- Related report (same session, own-screen request): `testflight:local-apple:6817876444:AJmkrUGez9BSgr5Mg0176Q8`
- Redacted: comment text only, no tester identity.

## Investigation

- The animation the tester saw lives in `Apps/iOS/PhoneSealedRewardView.swift:82`: `PhoneDropCasketIcon` at 54 by 54 points inside the row. `PhoneDropCasketIcon` (`Apps/iOS/PhoneAdventureLogScreen.swift:1942`) swaps the closed image for the lit lidless one and lays `RewardLightView` (`Apps/iOS/RewardLightView.swift`) over it, settling after 2.4 s. There is no lid motion, no items leaving the chest, and while the server answers the row shows a `ProgressView` spinner (`PhoneSealedRewardView.swift:95`).
- The items then appear as ordinary rows with a fade (`PhoneSealedRewardView.swift:128`), not as a reveal.
- The machinery for a proper opening already exists and is used elsewhere: `RoadwardenCasketRig` (`Apps/iOS/PhoneRoadwardenArtwork.swift:32`) with a swinging lid and the hinge-masked light, and `PhoneDiaryRewardChestScreen` (`Apps/iOS/PhoneDiaryRewardChestScreen.swift:131`) which already stages a lid driven by its own clock, shake on failure, and rewards rising from the opening along a bezier arc (`risingItem`). Concept `design/concepts/celebrations/2026-10-03/03-medium-casket.png` and `docs/superpowers/specs/2026-10-03-celebrations-design.md` ("The three sizes", medium) define the intended look: painted casket inside the stone-and-bronze frame, items rising, TAKE ALL. #284 (merged) shipped the haptic half of that design (`Apps/iOS/CelebrationFeedback.swift`, `CelebrationSize`); its phase 2 casket plate was deliberately left until the art was chosen, and nobody has built it.
- The sealed state machine (`Apps/Shared/Orchestration/SealedRewardReveal.swift:15`) is correct and idempotent; the animation must not change it. The server answers before items are shown, so the lid must be able to open before the answer arrives (anticipation) without ever naming contents early.

## Change steps (after the own-screen PR merges)

1. Rebase on `master` containing `nt-reward-own-screen`. Build the opening inside that screen, not beside it.
2. Replace the thumbnail with `RoadwardenCasketRig` at stage size (about 60 percent of screen width), centred in the casket frame, with the lid driven by a local clock as in `PhoneDiaryRewardChestScreen.stage`.
3. Sequence on tap, over roughly 2.4 s: 0 to 150 ms chest presses down; 150 to 700 ms lid lifts while the gold light floods in (`RewardLightView`, `animatesContinuously: true` on this screen); items rise from the opening in an arc, staggered 160 ms apart, resting in a row above the chest; the NEW badge pops on each new item as it settles. If the server answer is not back when the lid is up, the chest holds open with the light pulsing (never a spinner) and items follow the answer; on failure the chest shakes shut as the diary chest does and shows "Still sealed".
4. Fire the medium celebration through `CelebrationFeedback` at the moment the answer arrives, not on tap, and never for an `alreadyOpened` replay (as the haptics plan already pins).
5. After the items settle, show a single TAKE ALL button that closes the screen. No auto-dismiss.
6. Per the 4 Oct 2026 repository decision, add no Reduce Motion variant and no VoiceOver work; keep `.accessibilityIdentifier` values for UI tests. Existing `reduceMotion` plumbing on the reused views is left as it is and is not extended.

## Acceptance

- Tapping the sealed chest on the loot screen lifts the lid, floods gold light and raises each item out of the opening; it is visibly more than an icon swap on a device capture.
- No contents are named before the server answers; a lost or empty answer shows the existing failure and empty copy.
- A replayed ("already opened") result shows the items without the celebration haptic.
- Tests: a pure timeline function (lid progress, item rise offsets, stagger) is unit tested for monotonic progress, correct stagger and end state; a UI test taps `phone.outcome.sealed-reward` and sees the item rows and the Take all button. These fail without the change.
- Verification: the repo's stated build and test commands, plus a simulator capture of the opening frames at 0, 0.5, 1.0 and 2.4 s added to the PR.

## Open questions (answered, 4 Oct 2026)

- Open before the server answers: yes. The lid lifts at once and holds open with the light pulsing; items start only after the answer and never before the lid is up.
- Bulldog pup: not on this screen (large stage only).
- Clue caskets: same animation with the same casket art; no clue-scroll variant exists on the loot screen, so none is added.
- Take all: button reads TAKE ALL, replaces the earlier Done once the drop is open, appears after the last item lands (immediately for an empty or already-opened drop, which also skips the animation).
- Not done: the UI test and the 0/0.5/1.0/2.4 s device capture from Acceptance; no UI test harness drives the outcome screen today, so the timeline is covered by unit tests only.
