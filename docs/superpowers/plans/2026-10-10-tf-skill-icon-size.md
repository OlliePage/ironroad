# Skills tab icons look small in their tiles → draw them larger in the iPhone Skills grid, keeping their even sizing
Roadmap node: `tf-skill-icon-size` (area character, depends on `ch-icon-equal-area`, feeds `go-collections`).
Status: proposed; no implementation or device verification claimed.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: 9932471a (origin/master, 10 Oct 2026).
Related PRs:
- #295 (merged 4 Oct) "Skill icons sized evenly, with Flexibility as the reference" — roadmap node `ch-icon-equal-area`. Added `Skill.iconScale`, which shrank most icons by 6–15% relative to the old draw. This is the "recent resize" the tester refers to. This plan keeps its relative rule intact.
- #300 (merged) moved `SkillIconScaleTests` to Apple platforms only. Unaffected.
- #331 (open backlog) "A floating resource bar on every screen, and a shell that never clips or squashes" removes the Skills shell exception; it may change the grid's available height and therefore the tile height this plan depends on. Sequencing note below.
- #335 (open backlog) audit re-capture: the Skills grid capture will need refreshing after this change.

## Evidence
Submission markers and content hashes:
- `testflight:local-apple:6817876444:AK7TyvccfP5M-TstLiB0FJc` — evidence_sha256 `cd43031d22068fb333266c70babea618913aeb7be02f92478400d2f9965b1a04`
Affected build, device, date, surface: build 3574 (≈ master dee1d3a8), iPhone18_1 (402 × 874 pt), iOS 27.0.1, 5 Oct 2026 06:40 UTC; iPhone Skills tab.
Observed symptom: the tester says the icons were recently resized, now look too small, and the tiles have room for them to be a bit larger. The screenshot shows the Skills tab: "Power level" heading, a 3-column × 5-row grid of fifteen tiles (name top-right, pixel icon bottom-left, stacked "level / base" on the right, green progress bar along the bottom), then "Total level". In each tile the icon occupies roughly a third of the tile width, with visible empty space between the icon and the level figures and around the icon's own transparent margin; heavier icons (Core, Hamstrings, Glutes) look noticeably smaller than the room allows.
Reproduction: reported only; not reproduced on simulator or device (phase 1 is plan-only, no builds).
Coverage limitations: one device width (402 pt). Narrower phones (375 pt, e.g. SE/mini class) and the larger Pro Max width are not evidenced and must be checked.

## Investigation and proposed change
Verified source:
- `Apps/iOS/PhoneSkillGridScreen.swift:15-16` — row height = max(64, (grid height − 72 − 6·(rows−1)) / rows). On the reported phone this is ≈ 83 pt (measured from the screenshot: tile ≈ 111 × 83 pt).
- `Apps/iOS/PhoneSkillGridScreen.swift:94-95` — the icon box is `.frame(width: 50, height: min(60, max(36, height − 34)))`, i.e. ≈ 50 × 49 pt on this phone. The level stack beside it is a fixed 40 × 38 (`:98`). Tile inner width ≈ 101 pt (5 pt side padding), so ≈ 11 pt of horizontal slack goes unused in the `Spacer`.
- `Apps/iOS/PhoneSkillGridScreen.swift:86-104` — vertical budget: 6 top padding + label (~19) + 2 spacing + icon box + 7 bottom padding. The icon box height, not width, is the binding constraint.
- `Apps/Shared/SkillIcon.swift:4-15, 25-43` — `SkillIcon` applies `Skill.iconScale` via `.scaleEffect`, which does not change layout. All 15 PNGs are 256 × 256 with the drawn art's longest side at 224 px (87.5% of canvas), then scaled 0.85–1.14. Measured from the committed PNGs, the drawn art's longest side ends up at 74–100% of the box: Hamstrings 74%, Core 75%, Glutes 76%, Conditioning 78%, Chest 79% … Flexibility 88%, Calves and Prayer 100% (capped). On a 49 pt box Hamstrings therefore draws at ≈ 36 pt.
- `SkillIcon` is shared by ~45 call sites across iPhone (Home, skill detail, Lamp Ritual, XP Forecast, outcome banners, notification overlay), Watch (skill grid, detail, Lamp Ritual, outcome), the Skills widget, and the level-up notification (`LevelUpSubjectIcon` in `Apps/NotificationSupport/LevelUpNotice.swift:30`). Each sets its own frame. `Tests/IronroadAppOrchestrationTests/SkillIconScaleTests.swift` pins the relative scale table to the PNGs.
- `docs/art/visual-standard.md` has no rule on skill-icon size within a tile; the only settled sizing rule is #295's equal drawn area relative to Flexibility (Ollie, 4 Oct).

Hypotheses:
1. (Confirmed by code + measurement) The grid's icon box was sized before #295, when every icon drew at scale 1.0. #295 then shrank 11 of 15 icons inside the same box, so the grid now under-fills its tile. Nothing else changed: `PhoneSkillTile` is unchanged in layout between build 3574 and master (only a decay-marker overlay was added).
2. (Rejected) Raising the global reference (Flexibility > 1.0) would grow every surface including Watch, widget and notifications, and is capped anyway: Calves and Prayer already fill their canvas, so they could not grow and equal area would break.

Ollie's decisions (10 Oct 2026):
- Scope: the iPhone Skills grid only. Home, skill page, Lamp Ritual, XP Forecast, Watch, widget and notifications keep their current icon sizes.
- Size: he leans towards as large as the tile allows, about +20% linear, and accepts more crowding on 375 pt phones because neither he nor the friends he onboards play on them. He wants to choose the final size from simulator renders before it is committed.

Expected behaviour: in the iPhone Skills grid each icon is visibly larger (provisional target about +20% linear, about +44% area, final size chosen by Ollie from renders) while all fifteen still draw at equal area to each other, none is clipped, and the name, level figures and progress bar stay legible and unobstructed on a 402 pt phone. Other surfaces are unchanged.

Change steps:
- [ ] Produce simulator renders of the iPhone Skills grid on an iPhone 17 Pro-class width (402 pt) at the current icon size, +12%, +16% and +20%, from a throwaway change, and put them in front of Ollie to pick one. Do not commit the throwaway variants.
- [ ] Record Ollie's chosen size in this plan.
- [ ] In `PhoneSkillTile` (`Apps/iOS/PhoneSkillGridScreen.swift:86-104`), give the icon the chosen size. At +20% the box is about 60 × 59 pt on a 402 pt phone, so the room comes from: widening the icon slot into the about 11 pt of horizontal slack (never wider than tile inner width − 40 pt level column, so a 375 pt phone degrades rather than overflows); removing the 2 pt label-to-row spacing; and raising the height to about `min(64, max(36, height − 24))`, which uses the bottom padding and lets the icon's lower edge sit over the progress bar's line (the bar is an overlay 3 pt from the bottom). Keep `.frame` on `SkillIcon`; do not touch `Skill.iconScale` or the PNGs.
- [ ] Check that Calves and Prayer, which already fill their box, stay inside the tile and clear of the name at the chosen size. If they collide, take the height from the bottom rather than overlapping the name.
- [ ] Add one line to `Apps/Shared/releases.json`, e.g. "Skill icons on the Skills tab are drawn larger, filling their tiles."
- [ ] Move `tf-skill-icon-size` to branch/merged with evidence as the contract requires.

Acceptance:
- A layout check over the tile sizes the grid produces at 402 pt and 440 pt widths (five rows): the icon slot plus the 40 pt level column fits the tile's inner width, and the icon box height matches the chosen size (about 59 pt at +20% on 402 pt). This fails today because the box is 49 pt. At 375 pt the tile must still lay out without overflow, though crowding is accepted.
- `SkillIconScaleTests` stays green unchanged, so the relative sizing is preserved.
- Simulator screenshots of the Skills tab at 402 pt and Pro Max width: all fifteen icons at the chosen size, none clipped, Calves and Prayer clear of the name, progress bar still visible.
- No other `SkillIcon` call site changes (a diff check on the other ~45 call sites).
- `python3 tools/art/validate_art.py` passes, and no accessibility code is added.
- Sequencing: if #331 lands first and changes the Skills grid height, re-measure the row height and re-render before applying the chosen size.

Open questions:
1. Final size: current, +12%, +16% or +20% (provisionally +20%). Ollie decides from the simulator renders.
