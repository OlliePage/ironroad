# Workout detail drops the settled XP notice

Status: implemented on the branch; build and device verification not claimed (see Acceptance).
App: Iron Road, App Store Connect app 6817876444, bundle `uk.co.ollie.ironroad`; inspected source: `master` at `d6588b896` (4 October 2026).
Roadmap node: `sh-settled-xp-card`.

## Evidence

Submission marker: `testflight:local-apple:6817876444:AGNDK3xwA0OYGMV7Eot-OcY`.
Evidence content hash: `9275d6cee09a4d550ba4b7a82e557e62f7f8d1dcac19af339c3b9697fe2d204a`.
Reported 4 October 2026, iPhone on iOS 27.0.1. Comment: "Useless copy taking up space".
Observed: the screenshot circles the Adventure Log workout detail, where a boxed notice reading "WORKOUT XP RECORDED / XP was added when this workout arrived." sits between the "Equipment found in this workout" row and the "XP GAINED" skill split. The card pushes the skill split below the fold.
Private evidence stays in the owner's TestFlight evidence folder and is not committed.

## Investigation

- `Apps/iOS/PhoneAdventureLogScreen.swift:853` `PhoneWorkoutXPContext` draws the card for any workout whose stored policy is `.immediateNeutral`, in both the history row (line 493) and the detail screen (line 652).
- The text comes from `Apps/Shared/RecoveryEnergyPresentation.swift:102` and `:131`. For `.immediateNeutral` + `.neutralUnavailable` (the settled state of every immediate-award workout) it says only that XP was recorded, which the `+XP` figure in the header already shows. It carries no decision, number or action.
- The `.pending` immediate state ("WORKOUT XP PROCESSING") does tell the player something that is not on screen, so it stays.
- `PhoneAdventureLogScreen.swift:537` (VoiceOver label) is left alone; Ironroad carries no accessibility work (CLAUDE.md, 4 Oct 2026).
- #283 edits both files for other lines (`nextWorkoutHeadline`); no overlap with the lines changed here. The loot-box PRs (#307) touch neither.

## Change steps

1. In `PhoneWorkoutXPContext`, show the immediate card only while `outcome.status == .pending`; a settled immediate outcome renders nothing (not the Energy cost row either, as today).
2. Update `PhoneWorkoutHistoryPolicyTests.testStoredImmediateHistoryUsesArrivalCopyWithoutEnergyCost` to assert the notice is absent and that no Energy cost appears.
3. Add a line to `Apps/Shared/releases.json`.

## Acceptance

- A stored immediate-policy workout with status `neutralUnavailable` shows neither "WORKOUT XP RECORDED" nor "XP was added when this workout arrived", in history rows and detail.
- Immediate `pending` still shows "WORKOUT XP PROCESSING"; legacy and evidence policies unchanged.
- `PhoneWorkoutHistoryPolicyTests` passes.

## Open questions

- The processing card repeats its sentence in the skill-split empty message ("Your workout is being processed."). Left as is; removing one is a follow-up if it also reads as noise.
