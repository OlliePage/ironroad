# Lamp result cuts from the lamp to a big skill icon; keep the lamp and bring the skill out on a small card beside the XP

Status: implemented on this branch (compiles for iPhone and Watch; pure stage test passes). Simulator captures, UI tests and device checks are pending and not claimed.
Roadmap node: `tf-lamp-ritual-pacing` (area items, depends on `it-lamp-ritual`).
Owner decisions: 10 October 2026, recorded under "Expected behaviour".
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: `origin/master` 9932471a.
Related PRs:
- OlliePage/ironroad#281 "Design the lamp ritual for iPhone and Watch" (merged 4 Oct 2026). Built the current reveal and result. Its spec, `docs/superpowers/specs/2026-10-03-lamp-ritual-design.md`, is the settled design this plan amends (flow step 4 "light streams into the enlarged skill tile" and step 5 "Result"). Approved frame 5, `design/concepts/items/2026-10-03-lamp-ritual/lamp-ritual-iphone-5-result.png`, shows the big skill icon with no lamp; this plan supersedes that one element of frame 5 by Ollie's TestFlight instruction and keeps everything else in it.
- OlliePage/ironroad#284 "A haptic for every reward" (merged): reveal haptics stay as they are.
- No open PR or plan touches the lamp reveal or result. `docs/superpowers/plans/2026-10-04-tf-loot-opening-animation.md` is a different screen (loot caskets) and is not affected.

## Evidence
Submission marker: `testflight:local-apple:6817876444:AKliVMhR1cVZ8BVi6Ww95xw`
evidence_sha256: `6a17dd10f511a4c3951431f4bd762a2eee7fb9a9583c7b1ccd70a0d4db39de80`

Affected build, device, date, surface: build 3574 (about master dee1d3a8, which already contains the instant-reveal commit c19a963b), iPhone 18,1 at 402 × 874 pt, iOS 27.0.1, 5 October 2026 07:42 UK time; iPhone lamp ritual, reveal into result.

Observed symptom (paraphrase): when the reveal ends, the screen jumps from the lamp straight to the skill's icon so quickly that it jars. The tester wants the lamp to stay at the top of the screen and the skill it was used on to appear on a smaller card beside the XP figure, underneath the large lamp.

Screenshot description: the result screen for a Lesser Lamp. Title "Lesser Lamp" and Done at the top of the stone frame. A large pixel-art Back icon in a warm glow fills the upper middle; no lamp is visible. Below it the headline "Back", then "+235 XP" in large figures, then a framed panel with a progress bar captioned Level 51 and Level 52, and at the bottom the buttons "Use another lamp (2 left)" and "Back to inventory".

Reproduction: reported, not reproduced (plan only; no build or simulator run in this phase). The cause is clear from source, below.

Coverage limitations: one screenshot of the end state only; the jarring moment itself is a transition and is not captured. Whether the tester tapped to skip the light, or let it run its two seconds, is unknown; both paths reach the same hard cut.

## Investigation and proposed change

Verified source (at 9932471a):
- `Apps/iOS/LampRitual/PhoneLampRitualScreen.swift:75-102`: `content` switches on `phase` with no transition or animation. `.applying/.revealing` render `PhoneLampRitualReveal`; `.result` renders `PhoneLampRitualResult`. Changing phase swaps one whole view for the other in a single frame.
- `PhoneLampRitualScreen.swift:46-48`: the title and Done header are absent during the reveal and pop back in on the result, adding to the cut.
- `Apps/iOS/LampRitual/PhoneLampRitualReveal.swift:35-119`: the reveal draws the lamp at render point (201, 255.5), 272 × 179 pt, tipped −0.07 rad; the XP counts up at (201, 451); the skill sits on a 212 × 145 framed card at (201, 698.5). Positions scale from the 402 × 874 render canvas. `.task` at :101-108 counts up for 1.6 s and calls `complete()` at 2 s; a tap calls it at once (:99).
- `Apps/Shared/Orchestration/LampRitualFlow.swift:35,48`: `.revealFinished` moves `.revealing` to `.result` (or `.applying` to `revealDone`, and the server's confirmation then goes straight to `.result`, :38-39). Duplicates skip the reveal entirely (:39, :42).
- `Apps/iOS/LampRitual/PhoneLampRitualResult.swift:19-79`: the result has no lamp. It is a VStack with a 151 pt `SkillIcon` in a glow 136 pt from the top (:23-30), the headline, `+N XP`, the 334 × 107 bar panel and the buttons. It uses fixed paddings, not the reveal's scaled coordinates, so nothing lines up between the two screens.
- Watch: `Apps/watchOS/WatchLampRitualScreen.swift:49-53` switches from the chooser (lamp at about (103, 78)) straight to `reward` (:277-313), which replaces the lamp with a skill icon inside a filling ring at (102.5, 88). Same kind of cut, on a 205 pt wide screen.

Hypotheses: the jar is two things together. First, there is no transition at all, so the lamp, the light and the bottom card vanish in one frame. Second, the result's hero is a different object (a big skill icon) in roughly the lamp's place, so the eye reads it as the lamp turning into something else. Ollie also judged two seconds of light too short and asked for about three.

Expected behaviour (Ollie's instruction, amending #281's spec step 5 and frame 5): the large lamp stays where it was through the reveal and remains the hero of the result. The XP figure also stays put. The skill the lamp was used on comes out as a smaller framed card next to the XP figure, underneath the lamp. The rest of frame 5 is unchanged: headline, progress panel with level captions, the gold level-up colour, the congratulation line, and the two buttons.

Ollie's decisions of 10 October 2026:
- The small skill card goes to the left of "+N XP", on one row under the lamp.
- The light runs longer, about three seconds instead of two, as well as settling into the result without a cut.
- The Watch gets the same idea, adapted to its screen: the lamp stays on the reward, a smaller skill ring sits beside the XP, and the chooser cross-fades into the reward.

Proposed layout (iPhone, render points on the 402 × 874 canvas, scaled as the reveal does):
- Lamp at (201, 255.5), 272 × 179, same tilt as the reveal, with the result's warm glow behind it instead of the skill's.
- A row centred at about y 451: the small skill card on the left (about 96 × 96, the reveal card's panel style, skill icon about 56 pt with the skill name beneath it in the game font) and `+N XP` on the right at about 54 pt (Ollie's decision).
- Headline ("Back", or "Back level 52!" in gold) under the row, then the progress panel and buttons as now, kept above the bottom rail with the existing `railClearance`.

Light duration (Ollie's decision): the XP count-up runs about 2.4 s and the reveal completes at about 3.0 s after the hold, instead of 1.6 s and 2.0 s. A tap still skips at once. The "words appear 1.5 s after the light" rule for a slow server is unchanged, so it now starts from the later end of the light.

Proposed motion (about 0.6 s, starting when the reveal finishes or is tapped):
- The lamp and XP figure do not move: they are the same elements in both phases.
- The reward light, glows and motes fade out over about 0.5 s.
- The reveal's bottom card shrinks from 212 × 145 to the small card and travels up to its place beside the XP (a matched-geometry move), its bar fading out as it goes, because the fresh bar is in the panel below.
- The headline, progress panel, buttons and the title/Done header fade and rise in slightly, staggered 0.1 s after the card starts moving.
- Duplicates, which skip the reveal, show the same result layout directly with a plain fade.

Change steps:
- [x] Amend `docs/superpowers/specs/2026-10-03-lamp-ritual-design.md`: add decision 14 (10 Oct 2026, TestFlight build 3574) "The lamp stays on the result; the skill comes out on a small card to the left of the XP; the light runs about three seconds and settles into the result without a cut; the Watch reward keeps the lamp with a smaller ring beside the XP". Update flow steps 4 and 5 and the Watch W3 line to match, and note that frame 5's large skill icon is superseded. In `design/concepts/items/2026-10-03-lamp-ritual/DEVELOPER-HANDOFF.md`, change "approximately two-second reveal" to about three seconds with a pointer to decision 14.
- [x] Pure test first (`Tests/IronroadAppOrchestrationTests/`): add a small pure layout description shared by reveal and result, for example `LampRitualStage` with the lamp, XP and card anchors in render points, and a test that the lamp and XP anchors are identical in the reveal and result stages and that the result card sits beside the XP and below the lamp's bottom edge. This test fails today because no such shared anchors exist. Keep it value-based, not a change-detector of exact numbers beyond "same in both stages" and "no overlap".
- [x] `PhoneLampRitualScreen.swift`: own one `@Namespace` for the lamp, XP and skill card; animate the `.revealing → .result` and `.applying(revealDone) → .result` phase changes (`withAnimation` around the reduce calls at :85 and wherever `.confirmed` lands after the light), and give the header a fade instead of a pop. Do not change `LampRitualFlow`'s reducer; this is presentation only, and the spend safety rules are untouched.
- [x] `PhoneLampRitualReveal.swift`: lengthen the light in `.task` (:101-108) to a count-up of about 2.4 s and completion at about 3.0 s; name both durations as constants on the shared stage so the capture test reads the same values. Take the lamp, XP and card positions from the shared stage; attach `matchedGeometryEffect` ids to the lamp, the XP text and the card; give the light layers an opacity transition. Check the motes' stream (`PhoneLampRitualMotes`, :6-29) still reads well over the longer light.
- [x] `PhoneLampRitualResult.swift`: replace the large `SkillIcon` hero with the lamp (reuse the reveal's `lamp` view, moved to a shared helper in `PhoneLampRitualStyle.swift`), add the small skill card beside `+N XP`, and position the hero row from the same scaled stage so it lines up with the reveal on every phone height. Keep the duplicate note, headline, panel, congratulation text and buttons with their existing accessibility identifiers (`phone.lamp.ritual.result`, `.rub-another`, `.back`) and add `phone.lamp.ritual.result.skill-card`.
- [x] Watch (`Apps/watchOS/WatchLampRitualScreen.swift`, `reward` at :277-313): keep the lamp near its chooser position (about (103, 66), scaled to about 80 pt) under the reward light. Put a smaller skill ring (about 46 pt ring, 30 pt icon) to the left of `+N XP` on one row below the lamp, with the ring still filling through the gold contribution as now (:85). Keep the reached line, the duplicate note and "Rub another" in order below, all inside the 205 × 251 canvas. Add a 0.4 s cross-fade between the chooser and the reward, with the lamp kept as the shared element (`matchedGeometryEffect`) so it does not jump. Status logic, haptics and the relay are untouched.
- [x] Update the capture test `Tests/iOSUITests/IronroadLampRitualCaptureTests.swift`: its timeline comment (:53-54) and reveal shots (:69-70, now 2.7–2.9 s) move to the longer light, roughly 3.4, 3.7 and 3.9 s from the press, plus two settle shots at about 4.1 and 4.3 s. Keep `testCaptureFailureWithCheckResultAndTheDuplicateResult` for the duplicate result, now with the lamp. Check the 8 s result waits in `Tests/iOSUITests/IronroadLampRitualTests.swift` still leave headroom.
- [x] Add a line to `Apps/Shared/releases.json`, for example "Rubbing a lamp now lets the light linger, and the lamp stays on screen with the skill it fed beside your XP, on iPhone and Watch."
- [x] No accessibility work (Ironroad rule of 4 October 2026): no labels, no Reduce Motion variant.

Acceptance:
- The new pure stage test passes, and fails on master because there are no shared anchors.
- Existing UI tests `testEarlyReleaseSpendsNothingAndAFullHoldShowsTheResult`, `testResultOffersRubAnotherWhichReturnsToTheChooserAtQuantityOne` and `testALostReplyKeepsCheckResultAcrossReopenAndCheckingShowsTheQuietDuplicateResult` still pass; a tap on the reveal still reaches the result and never repeats a spend.
- The reveal lasts about three seconds untouched and still ends at once on a tap.
- Simulator captures on a 402 × 874 iPhone and on a small iPhone (SE height, 667 pt): reveal at 2.7 s, settle mid-way, and result. The lamp occupies the same position in the reveal and the result, the skill card is beside the XP under the lamp, nothing overlaps the stone frame's rails, and the buttons stay above the bottom rail. Compare at full size against frame 4 and amended frame 5.
- Level-up result: gold headline and congratulation line still fit under the row without pushing the buttons onto the rail.
- Duplicate result shows the lamp layout and no light.
- Watch: captures on the 49 mm Ultra and the smallest supported Watch show the lamp, the small ring left of the XP, the reached line and "Rub another" without clipping; the chooser-to-reward change cross-fades with the lamp in place. `AppsTests/watchOS/WatchLampRitualStoreTests.swift` still passes unchanged.
- Simulator results, 10 Oct 2026 (iPhone 17 Pro, iOS 27.0; Apple Watch Ultra 3 49 mm, watchOS 27.0 only): `IronroadLampRitualTests` 4 passed; `IronroadLampRitualCaptureTests` 2 passed; `WatchLampRitualStoreTests` 16 passed (Swift Testing). Level-up and duplicate results clear the buttons with nothing overlapping; the Watch reward shows lamp, 46 pt ring left of the XP and the reached line without clipping. Not run, by decision: other phone sizes, smallest Watch. Not shown in the Watch review fixture: "Rub another" (gated on a fresh bag read the fake relay never triggers).
- Final acceptance is Ollie rubbing a lamp in a TestFlight build and agreeing the cut is gone.

Open questions: none. Exact point sizes above are starting values for the implementer to tune against full-size captures.
