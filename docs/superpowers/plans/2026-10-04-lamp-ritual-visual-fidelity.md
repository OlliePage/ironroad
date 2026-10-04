# Lamp Ritual (iPhone) Visual Fidelity Rework Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Make the iPhone lamp ritual screens look like the approved concept renders. The flow, the copy, the rub safety and the tests all stay as they are.

**Why:** On 4 October 2026 the owner compared the native captures against the approved renders and rejected them. The approved design is the developer handover, `design/concepts/items/2026-10-03-lamp-ritual/DEVELOPER-HANDOFF.md`, together with its render package (the `lamp-ritual-iphone-*.png` frames in the same folder). The first build followed the plan's prose, which drew on the early storyboard, and so lost the stone wall, the bronze frame, the framed panels, the reveal composition and the result panel.

**Authority, in order:**
1. The approved frames: `design/concepts/items/2026-10-03-lamp-ritual/lamp-ritual-iphone-{2-choose,3-hold,4-light,4-reduce-motion,5-result,6-edge}.png`.
2. The handover's section 4, "Assets and layout".
3. The render's own layout code, `design/concepts/items/2026-10-03-lamp-ritual/source/render.cjs`. All of its coordinates are in points on a 402 × 874 pt canvas. Translate them into native SwiftUI and keep safe areas, scrolling and Dynamic Type.

The spec's decisions still override the renders in two places: the skill grid keeps `Skill.allCases` order, and the lamp menu keeps Rub, Examine, Cancel.

**Unchanged:** `Apps/Shared/Orchestration/*`, `PhoneLampSpendBook`, the reducer, hold gate, copy and tests from the iPhone plan. All existing lamp UI tests must keep passing. Do not change accessibility identifiers.

## Global constraints

- **Art.** Use only the real lamp and skill pixels (skill icons sampled nearest-neighbour), `IronroadStyle.gameFont` for game text and SF for body copy.
- **Generated plates.** Import `source/stone-background.png` and `source/reward-light.png` into the app's asset catalogue as `LampRitualStone` and `LampRitualRewardLight`. Keep provenance by citing the concept sidecars from a new `Apps/iOS/LampRitual/ASSETS.md`. Ship sizes suited to a phone and no larger than the 851 × 1849 masters. The stone plate already has a bronze perimeter rail baked in, so do not draw a second native border on top of it.
- **Styling tokens, taken from `render.cjs`:**
  - **Panel:** vertical gradient `#303228` (alpha 0.96) to `#161b16` (alpha 0.96); 1 pt border `#777054`, or 1.6 pt `#e0be61` when selected; inner hairline `#bfa77c` at about 14% opacity; corner radius 7; soft drop shadow (black at about 0.67 opacity, blur 8, y offset 3); faint speckle optional.
  - **Progress bar:** track `#0b0d09` with a `#6c6343` border at about 27% opacity. Green fill is a vertical gradient `#9eae54` to `#50632c`. The gold contribution is a horizontal gradient `#c89029` to `#fff3a5` with a `#ffe383` glow, plus the 3 pt glowing end marker already required.
  - **Buttons:** primary is a vertical gradient `#f5ca67` to `#b77724` with a `#ffe398` border and `#271a0c` text. Secondary is `#373229` to `#221e17` with a `#716044` border and cream text. The hold fill is a horizontal gradient `#c98d29` to `#ffe887` with a 1.5 pt `#fff2a0` leading edge. The two-colour hold label from the Task 9 fix stays.
- **Layout proportions, from the 402 × 874 reference:**
  - Lamp hero about 260 pt wide in the upper third.
  - Three tiles 110 × 104 pt with 8 pt gaps, starting at x 28.
  - Drawer panel 364 pt wide with corner radius 19.
  - Result panel 334 × 107 pt.
  - Reveal: a framed skill card 212 × 145 pt near the bottom, the lamp about 272 pt wide high on the screen, and the XP number in the centre at about 59 pt.
  These are starting proportions. Adapt them to the device and to larger text.
- **Legibility fixes stay:** dark reveal XP ink with a halo, and Done hidden during the reveal. Where a render conflicts with a legibility fix already made, keep the fix and note it.

## Review focus

1. **Fidelity.** A reviewer views each native capture beside its approved frame. Background, frame, panel and tile styling, composition and proportions must visibly match. Remaining differences are listed and justified.
2. **The baked rail.** It must not clash with safe areas or the Dynamic Island, and there must be no double border.
3. **Asset weight and provenance.** Image sizes are recorded, provenance is cited, and nothing is loaded from workstation paths.
4. **Behaviour.** No regression: the existing lamp UI tests, the iOS unit suites, the copy policy tests and the Watch build all pass.

---

### Task R1: Import the stone and light plates, and build shared ritual styling

**Files:** create `Apps/iOS/LampRitual/PhoneLampRitualStyle.swift` (panel, bar and button styles from the tokens above) and `Apps/iOS/LampRitual/ASSETS.md`. Add the two image sets to an iOS asset catalogue. Modify `PhoneLampRitualTile.swift` (`PhoneLampRitualBarView` uses the new bar style).

- [ ] Inspect both plates (size and alpha) and choose export sizes. Record them in `ASSETS.md` with the source paths and SHA-256 values from `source/asset-manifest.json`.
- [ ] Add `LampRitualStone` (opaque) and `LampRitualRewardLight` (transparent) image sets. Regenerate the project.
- [ ] Implement `PhoneLampRitualPanel` (a view modifier or container), the bar style and the button styles, matching the tokens exactly.
- [ ] Build iOS and Watch, run `IronroadLampRitualTests`, and commit.

### Task R2: Chooser, tiles, chips and drawer to match frames 2 and 3

**Files:** modify `PhoneLampRitualScreen.swift`, `PhoneLampRitualTile.swift` and `PhoneLampRitualDrawer.swift`.

- [ ] The background is `LampRitualStone`, aspect-filled and ignoring safe areas, with the lamp hero's warm halo over it (`render.cjs` `lampHero`). The "Lesser Lamp" title sits top left and Done top right, as in the frames.
- [ ] Tiles use the panel style at the reference proportions. Each tile shows its name centred at the top, the icon on the left (about 50 × 43), the level on the right in gold at about 24 pt, and a 5 pt bar at the bottom. The LEVEL UP badge is a rounded `#d4ad48` plate with a `#ffeda1` border and dark text, placed as in `render.cjs` `tile`.
- [ ] Quantity chips match frame 2: a gold selected pill and outlined unselected pills.
- [ ] The drawer is the panel style with radius 19 and a grab handle, as in frame 3. It shows a 45 pt skill icon with the name in gold at about 27 pt, the two-line body copy in SF, a 10 pt bar, the level captions with a drawn four-point star when a level is reached, and the secondary hold button with the gold fill.
- [ ] Capture the chooser and the drawer in the simulator. Compare them side by side with frames 2 and 3, and fix differences.
- [ ] Run the lamp UI tests and commit.

### Task R3: Reveal and result to match frames 4, 4 (Reduce Motion) and 5

**Files:** modify `PhoneLampRitualReveal.swift` and `PhoneLampRitualResult.swift`.

- [ ] **Reveal.**
  - The warm radial glows from `render.cjs` sit under `LampRitualRewardLight` at about 95% opacity, positioned as in frame 4. The native animated motes may sit on top. Rays and motes come only from the plate plus the native particle layer, never from a frozen frame.
  - The lamp is about 272 pt wide, slightly rotated, high on the screen.
  - The XP number is centred at about 59 pt with the legibility treatment kept.
  - The framed skill card (panel selected, 212 × 145) sits near the bottom, holding the icon, the skill name, the level and a bar.
- [ ] **Reduce Motion.** Static glows only, as in frame 4's Reduce Motion version, with no plate and no motes.
- [ ] **Result.**
  - The stone background stays, under a darkening.
  - The skill icon is about 130 pt with a glow.
  - The headline is at about 34 pt in gold and the XP at about 54 pt.
  - The progress bar and level captions sit inside a 334 × 107 panel.
  - Primary "Rub another" and secondary "Back to inventory" buttons are at the bottom, as in frame 5.
  - Duplicate and small-gain variants use the same layout.
- [ ] Capture the reveal, the Reduce Motion reveal (simulator Reduce Motion setting on, `TEST_RUNNER_IRONROAD_LAMP_CAPTURES=1`) and the result. Compare them side by side with frames 4, 4 Reduce Motion and 5, and fix differences.
- [ ] Run the lamp UI tests and commit.

### Task R4: Pending and failure states in the same style, then full verification

**Files:** modify `PhoneLampRitualFailure.swift` and the pending overlay in `PhoneLampRitualScreen.swift`.

- [ ] Failure and Check result use the stone background and the panel style for the message box, laid out like frame 6's error panel. Buttons use the new styles.
- [ ] The pending overlay is a panel-styled card over the stone, not a flat grey.
- [ ] Regenerate every capture in `design/reviews/2026-10-03-lamp-ritual-native/` with the capture tests. Add `comparison.png`, which places each approved frame beside its native capture, and update the README with the differences that remain and why.
- [ ] Run the gates: `./scripts/test.sh`, the `IronroadTests` lamp suites, `IronroadLampRitualTests`, the Watch build, `python3 tools/art/validate_art.py`, and `git diff --check`. Update the roadmap note and push. Do not release, mark the PR ready or merge.
