# Close the 3 October audit: re-capture every screen and prove every finding fixed

**Status, 28 December 2026:** every finding was read against the code on `claude/pl-train-next` and against the
release records, and the register now says what is true: 45 closed, each with the commit that mended it and the
TestFlight build that carries it; F29 and F49 not faults; F32 and F50 decided; F18 open. F18 is mended in
`64f8319db` and waits for a build and its picture. The register's test refuses a closed finding without a commit
and a build.

What is left is Part B's pictures. They need a build, which the Mac this was written on may not make. All 29 are
listed with their exact launch arguments or journey in the audit's `capture-runbook.md`, and
`tools/qa/capture_audit.py` takes them. After them: each finding's `after`, F18, the test that refuses an open
finding, and the pairs on the audit canvas. Everything below this paragraph is earlier than that.

**Status, 15 October 2026:** PR #335 delivers the completed nine-finding Part A
register reconciliation, proposed child node `qa-audit-register-part-a`.
Acceptance for this slice is exactly the nine supported closures, F32's recorded
deferral, explicit notes for incomplete findings, corrected PC0 boxes and the
11 passing register tests described in the
[evidence reconciliation](../../product/2026-10-15-app-audit-reconciliation.md).
Root owns the roadmap reconciliation and final readiness/merge checkpoint.

Parent `qa-audit-closeout` retains the original full brief below as its follow-up
contract. The remaining Part A gaps and all Part B work (sibling reconciliation,
final same-commit captures, canvas pairing, final guard and device/release
qualification) remain unfinished. The 5 October table is historical investigation,
not current proof. Merging this completed slice does not complete the audit.

## Summary

On 3 October the audit photographed every screen a TestFlight player can reach and recorded 50 findings, F01 to F50. Two days later the findings register (the JSON file that lists them) still says 48 are open, one is not a fault and one is unproven, although 17 have since shipped. This work does two things. Right away, it brings the register up to date so it tells the truth, with each shipped finding pointing at the test that guards it and the capture that shows it fixed. At the end, once every other card has landed, it re-runs all 29 captures, puts each new capture beside its old one on the audit canvas, and adds the test that makes the register fail the build while any finding is still open or unproven. It matters because the audit plan defines "done" as exactly that, and today nobody can tell from the file what is left. It waits for the five sibling cards and the font work to land before its final step, but its first half can start at once.

## What the player sees today

Nothing changes on screen; this card is tests, records and captures. The state of the record is what is wrong. `docs/product/2026-10-03-app-audit-register.json` has these statuses today: 48 `open`, 1 `not-a-fault` (F29), 1 `unproven` (F49). The test that polices it, `Tests/IronroadCoreTests/AppAuditRegisterTests.swift`, already exists (the plan's card PC0 delivered it) and already refuses to let a finding be `closed` without a guard (a real test file in the repository) and an after-capture (a real file under `design/reviews/2026-10-03-app-audit/after/`). What it does not yet do is fail while a finding is open. The capture procedure, `design/reviews/2026-10-03-app-audit/capture-runbook.md`, exists too. The canvas is https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES; every artboard on it, such as "Home, top and scrolled" or "Checking a skill", gets an "after" beside its "before".

## Ollie's decisions

- 4 October 2026, on fragments: "pass on fragments for now. not a priority piece of work". F32 (fragment names) therefore becomes `decided`, with that ruling as its recorded decision, rather than staying open.
- 3 October 2026: F29 (Drop between Equip and Examine) is `not-a-fault`, already recorded with its reason in the register.
- 4 October 2026: the resource bar becomes a floating pill on every screen, including Skills and Equipment (see `sh-shell-floating-bar`). The existing after-captures of Skills and Equipment pre-date that, so they will need retaking, not reusing.
- 4 October 2026: no accessibility work in Ironroad (CLAUDE.md). Any plan guard that depends on VoiceOver or larger-text layouts cannot exist; see "What to build".
- Delivery rule: small and often; the register catch-up should ship on its own as soon as it is ready, not wait for the final recapture.

## What to build

**Part A, now: bring the register up to date.**

The real status of every finding, from the shipped table in the shared context, the register, the repository and the sibling briefs. "Closed" below means shipped and, once its guard and after-capture are recorded, `closed` in the register. Guards and after-captures were found by reading the repository on 5 October; the builder must re-check each before writing it, because the register test fails on a path that does not exist.

| Finding | Real status on 5 Oct | Shipped in / owner | Guard test found | After-capture found |
|---|---|---|---|---|
| F01, F04, F05 | In review | draft PR #318 (one connect prompt, Home-first launch, policy-following forecast) | in #318 | none yet |
| F02, F06, F10, F19, F35 | Brief written | `sh-shell-floating-bar` | not yet written | `after/PC5/` |
| F49 | `unproven`; still to reproduce | `sh-shell-floating-bar` | UI test to write | none; runbook has the recipe |
| F03 | Shipped | build 3568 (#285), widget #297 | `Tests/IronroadCoreTests/HomeHeadlineTests.swift` | `after/PC2/13-home.jpg` (phone). The plan also names Watch Home, which has no capture |
| F13, F14 | Shipped | #285 | `AppsTests/iOS/PhoneLevelUpSequenceTests.swift` (confirm the multi-skill icon assertion) | `after/PC8/08-notifications.jpg` |
| F17 | Shipped | #285 | `Tests/IronroadCoreTests/XPFormatTests.swift`, `XPFormatScanTests.swift` | `after/PC2/14-home-scrolled.jpg` |
| F23 | Shipped | #285 | the same two | `after/PC3/17-skill-xp-ledger.jpg` |
| F40 | Shipped | #285 | the same two | `after/PC3/25-log.jpg` |
| F18 | Shipped per the build notes, but see below | #285 | none found | `after/PC4/15-skills.jpg` shows no label |
| F20 | Shipped | #285 | `Tests/IronroadCoreTests/MaximumLevelDenominatorScanTests.swift` | `after/PC4/16-skill-chest.jpg` |
| F21 | Shipped | #285 | none found | `after/PC4/16-skill-chest.jpg` ("10,611 XP to level 70") |
| F22 | Shipped | #285 | `Tests/IronroadCoreTests/PlayerCopyDeveloperWordScanTests.swift` | `after/PC4/16-skill-chest.jpg` ("XP HISTORY") |
| F24 | Shipped | #285 | `Tests/IronroadCoreTests/LiftIconScanTests.swift` | `after/PC3/17-skill-xp-ledger.jpg`; the capture shows a lift with a picture, so only the guard covers the fallback |
| F25 | Shipped | #285 | `Tests/IronroadCoreTests/LedgerRowLineLimitScanTests.swift` | `after/PC3/17-skill-xp-ledger.jpg` |
| F27 | Shipped | #285 | `Tests/IronroadCoreTests/InventoryBadgeLayoutTests.swift` | `after/PC3/20-inventory.jpg` |
| F39 | Shipped | #285 | `AppsTests/iOS/PhoneActivityReceiptPresentationTests.swift` (`testEverySkillNameFitsTheTile`) | `after/PC3/25-log.jpg` |
| F41 | Shipped | #285 | `Tests/IronroadCoreTests/RoutineTitleCaseScanTests.swift` | `after/PC3/25-log.jpg` |
| F43 | Shipped | #285 | `Tests/IronroadCoreTests/ListLinkIndicatorScanTests.swift` | `after/PC4/27-log-collections.jpg` |
| F31 | Shipped on master, not yet in a TestFlight build | #308 | `AppsTests/Shared/FragmentArtTests.swift` | none; the casket capture is not in `after/` |
| F07, F28, F37, F38, F44, F50 | In fix round | draft PR #317 (`sh-house-face`) | its font and typography scans | none yet |
| F30, F33 | Half shipped | after-workout loot box (#310, #307, build 3573); bag path is `sh-detail-screens` | in `sh-detail-screens` | `after/PC6/` |
| F45, F47 | Brief written | `sh-detail-screens` (F47's font half is #317) | to write | `after/PC6/` |
| F15, F16, F36, F42, F48 | Brief written | `sh-energy-truth` | to write | `after/PC7/` |
| F08, F09, F11, F12 | Brief written | `sh-connection-setup` | to write | `after/PC9/` |
| F26, F46 | Brief written | `it-catalogue-drops-and-art` | `CatalogueArtTests`, `ApprovedArmouryRegisterTests` to write | `after/PC10/` |
| F34 | Brief written | `it-wear-armour` | to write | `after/PC10/` |
| F32 | Ruled: parked | Ollie, 4 Oct | none | none |
| F29 | `not-a-fault` | recorded 3 Oct | none | none |

That is 17 shipped (F03, F13, F14, F17, F18, F20, F21, F22, F23, F24, F25, F27, F31, F39, F40, F41, F43), 1 `not-a-fault`, 1 parked, 9 in draft PRs (F01, F04, F05, F07, F28, F37, F38, F44, F50), 22 with a brief and no code (F02, F06, F10, F19, F35, F49, F30, F33, F45, F47, F15, F16, F36, F42, F48, F08, F09, F11, F12, F26, F46, F34), and these add to 50.

Work in this part:

- For each shipped finding with a guard and an after-capture already on disk (14: F03, F13, F14, F17, F20, F22, F23, F24, F25, F27, F39, F40, F41, F43), set `status` to `closed` and record `guard` and `after` as repository-relative paths (the fields `AppAuditRegisterTests` decodes are `guard`, `after`, `reason` and `decision`). Keep `owner`. Add a short `note` naming the PR (the decoder ignores extra fields).
- Do not mark F31 `closed` until an after-capture of a casket with fragment art exists under `after/`. Take it with the runbook once #308 is on the simulator build you capture from (it is already on master).
- F18 needs a decision before it closes. The register's complaint is "Progress bar is unlabelled, so level 88 with a fresh level reads as empty", and in `after/PC4/15-skills.jpg` the Back tile still shows 88/88 over an almost empty bar with no label; the label "N XP to level M" is on the skill page (`Apps/iOS/PhoneSkillDetailScreen.swift:177-186`), not the grid (`Apps/iOS/PhoneSkillGridScreen.swift:106` has `showsTrack: false`). The build notes called F18 labelled, so either the grid still needs a visible label (then F18 stays open and gets a small fix) or the register should record why the skill page's label is the answer. Do not close it on the build notes alone.
- Set F32 to `decided` with the 4 October ruling quoted as `decision`. Leave F29 as it is.
- F21 closes too once it has a guard. Find or write guards for F18 and F21 (none found by name). The plan's PC4 guard for the progress bar was an accessibility-value test ("N percent to level M"); that cannot exist under the no-accessibility ruling, so replace it with a test of the visible label text. Likewise PC3's skill-name guard was written for "default and large type"; the one on disk, `testEverySkillNameFitsTheTile`, should be read to confirm it does not depend on larger-text layouts.
- Tick the stale boxes in the plan, `docs/superpowers/plans/2026-10-03-app-audit-punchcards.md`: the PC0 steps (register test, runbook) are done on disk but still unticked, and `sh-audit-punchcards` is already `merged` in `docs/roadmap/tech-tree.json` with evidence recorded.

**Each card keeps the register current as it lands.** This is a standing rule, not a task for this card to do alone: every sibling brief (`sh-shell-floating-bar`, `sh-detail-screens`, `sh-energy-truth`, `sh-connection-setup`, `it-catalogue-drops-and-art`, `it-wear-armour`, `sh-house-face`, `sh-first-run-truth-core`) has a checklist line to update the register in its own PR with its guard and after-capture. This card's job is to check that they did, and to fix any that did not, before the final step.

**Part B, last: repeat the audit and make the register enforce itself.**

1. Wait until all of `sh-shell-floating-bar`, `sh-detail-screens`, `sh-energy-truth`, `sh-connection-setup`, `it-catalogue-drops-and-art`, `it-wear-armour`, `sh-house-face` and `sh-first-run-truth-core` are merged (their ids are the `depends` list of this node in `docs/roadmap/tech-tree.json`).
2. Update `capture-runbook.md` for what those cards change. Its tap table uses fixed coordinates (for example `Top rail Skills (48, 100)`), names the "XP LEDGER" row (now "XP HISTORY"), has the Connection page with a Prod/Dev choice and Access details, and expects the resource bar docked at the bottom. After the cards land, the bar floats and can be dragged, Connection leads with a setup code, the casket opens a reveal screen, Collections is one screen, and the strength standards are diary tasks. Do the rehearsal, fix the table, then capture.
3. Re-run all 29 captures on the then-current master following the runbook (pass the simulator explicitly, never `booted`, as the runbook warns), plus the two screens the register cites that have no capture: F49 and Watch Home. Save them as 2x JPEGs under `after/final/` with the same names as `before/`. Nine of the 29 originals exist only as PNGs on the build SSD (`02-settings-top`, `03-settings-lower`, `06-settings-access-details` and six more per the runbook); add their before JPEGs to `before/` too so every pair can be shown.
4. Put each after beside its before on the audit canvas. Edit the canvas through the Artifact tool after reading it fresh, as other sessions also publish to artifacts.
5. Add the final guard to `AppAuditRegisterTests`: a test that fails if any finding is `open` or `unproven`, reporting their ids. Land it only in this last PR, because it fails until every finding is settled. Keep every existing rule.
6. Record each finding that closed in Part B with its guard and its `after/final/` capture, then run `./scripts/test.sh`.
7. Release the roadmap node `sh-audit-punchcards` from `merged` to `live` (it is `merged` already), once the after-captures come from the build that is in TestFlight [ASSUMPTION: a TestFlight build cannot run in the simulator, so "from a TestFlight build" means a simulator build of the same commit; if Ollie means a physical phone, the runbook has no recipe for it].

## Out of scope

- Fixing any finding. A finding that cannot be proven closed stays open and is reported, not patched here.
- New findings. Anything noticed during recapture goes to the register as a new id only if Ollie agrees; otherwise it is a separate card.
- The concept proposals P1 to P5 in the register (mixing, the new-best rosette, the fuller skill page, the notice board, bonus weekends) and their own briefs.
- Any accessibility work (CLAUDE.md).
- Touching `docs/roadmap/` by hand; the claim and release commands rebuild the pages.

## Depends on and blocks

- Depends on `sh-shell-floating-bar`, `sh-detail-screens`, `sh-energy-truth`, `sh-connection-setup` (PC5, PC6, PC7, PC9), `it-catalogue-drops-and-art`, `it-wear-armour` (PC10), `sh-house-face` (PC1, draft PR #317) and `sh-first-run-truth-core` (draft PR #318). Part A depends on none of them.
- Blocks the `live` release of `sh-audit-punchcards` and the end of the audit.

## References

- Register: `docs/product/2026-10-03-app-audit-register.json`; its test `Tests/IronroadCoreTests/AppAuditRegisterTests.swift`.
- Plan: `docs/superpowers/plans/2026-10-03-app-audit-punchcards.md`, the sections "How proof works" and "Closing step · Repeat the audit".
- Captures and rig: `design/reviews/2026-10-03-app-audit/README.md`, `before/` (20 JPEGs), `after/PC2`, `PC3`, `PC4`, `PC8`, `routes/`, `capture-runbook.md`; the 29 full-resolution before PNGs on the SSD under `Development/Scratch/ironroad/design-audit/captures/`.
- Canvas: https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES, and its per-screen boards (`Home`, `Skills`, `SkillDetail`, `Inventory`, `Casket`, `Equipment`, `Log`, `Collections`, `Standards`, `Inbox`, `Connecting`, `Findings`, `Status`), local copies listed in the shared writer context.
- Sibling briefs: `docs/superpowers/specs/2026-10-05-sh-shell-floating-bar.md`, `2026-10-05-sh-detail-screens.md`, `2026-10-05-sh-energy-truth.md`, `2026-10-05-sh-connection-setup.md` and the item briefs.
- Reference branch: closed PR #286, `origin/claude/eloquent-mccarthy-pzms2x`; comparison `/Users/olliepage/Developer/ironroad/.claude/state/audit-branch-comparison.md` (its F49 note: the selected tab is a toggle button, a likely cause).
- Shipped-build notes: TestFlight 3568 (#285), 3569 (#292, #295, #297), 3571 (#299, #302), 3573 (#312, #310, #307, #309); #308 on master only.
- Repository rules: `CLAUDE.md`, `HANDOVER.md`, `docs/operations/qa-rig.md`.

## Parent follow-up acceptance and proof

- The register has no `open` or `unproven` finding. Every finding is `closed` (with an existing guard test and an existing after-capture), `not-a-fault` or `decided`, each with its reason or ruling recorded.
- `AppAuditRegisterTests` fails when a finding is open or unproven: prove it by temporarily setting one finding to `open` and watching the test fail, then restoring it.
- All 29 captures plus F49 and Watch Home exist under `after/final/` beside a before for each, and the canvas shows each pair.
- `./scripts/test.sh` is green.
- Part A on its own: the register shows the 14 closed findings (15 once F21's guard is written), F32 decided, and F18 and F31 each with a recorded reason they are still open.
- No release-log line: this card changes tests, records and captures only, which `CLAUDE.md` says to skip.

## Open questions for Ollie

- What does "after-captures from a TestFlight build" mean for the proof? The runbook captures from a Debug build on the simulator; a TestFlight build installs only on a device. The builder will use a simulator build of the same commit unless Ollie wants phone screenshots.
- F18: is the "N XP to level M" label on the skill page enough, or should the Skills grid tile also show some visible sign of progress? The after-capture of the grid still shows a nearly empty bar under level 88.

## Checklist

Completed PR #335 slice (separate from the original parent checklist below):

- [x] Record nine supported closures: F20, F22, F23, F24, F27, F39, F40, F41 and F43.
- [x] Record F32's owner deferral; preserve F29 and leave incomplete compound findings open with their evidence limits.
- [x] Correct the three stale PC0 boxes; validate the final register with all 11 existing register tests.
- [ ] Root: reconcile completed child/unfinished parent roadmap state and complete final review/push/merge checkpoint.

Original parent follow-up checklist:

- [x] Claim the node (`python3 tools/roadmap/claim.py qa-audit-closeout "..."`); check which sibling cards have merged and read the register on current master.
- [x] Part A: record `closed`, `guard` and `after` for the shipped findings with evidence on disk; set F32 `decided`; leave F18 and F31 open with a `note`; add the missing guards for F18 and F21 as visible-text tests; tick the stale plan boxes; run `./scripts/test.sh`.
- [x] Ship Part A as its own small PR (register, tests and plan only).
- [x] Part B, after the siblings merge: confirm each sibling updated its own findings; fix any that did not.
- [ ] Update `capture-runbook.md` for the floating bar, the new Connection page, the casket reveal, Collections and the diary-folded standards; rehearse it. (Rewritten on 28 December; not rehearsed.)
- [ ] Capture all 29 screens into `after/final/`; add the nine missing before JPEGs. (F49 is settled as not a fault, and Watch Home has its picture in `after/PC1/`.)
- [ ] Put each after beside its before on the audit canvas.
- [ ] Add the "no open or unproven finding" test and prove it can fail; `./scripts/test.sh` green.
- [ ] Release `sh-audit-punchcards` to `live` and this node to `merged`; no release-log line is needed.
