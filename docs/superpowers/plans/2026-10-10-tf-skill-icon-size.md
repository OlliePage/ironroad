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
- Clearance: every icon sits clear of its progress bar, raised rather than shrunk (Ollie, 10 Oct 2026).
- Size: +16% linear (Ollie, 10 Oct 2026), chosen from simulator renders of the current size, +12%, +16% and +20% on iPhone 17 Pro. At +20% the Calves shoe and the Prayer star touched the progress bar; at +16% every icon stays clear of its bar and numbers.
- Target device: Iron Road is built for iPhone 17 Pro on iOS 27 only (Ollie, 10 Oct 2026), so no layout work for narrower phones.

Expected behaviour: in the iPhone Skills grid each icon is 16% larger (about +35% area) while all fifteen still draw at equal area to each other, none is clipped, and the name, level figures and progress bar stay legible and unobstructed on a 402 pt phone. Other surfaces are unchanged.

Change steps:
- [x] Produce simulator renders of the iPhone Skills grid on an iPhone 17 Pro-class width (402 pt) at the current icon size, +12%, +16% and +20%, from a throwaway change, and put them in front of Ollie to pick one. Do not commit the throwaway variants.
- [x] Record Ollie's chosen size in this plan: +16%.
- [x] In `PhoneSkillTile` (`Apps/iOS/PhoneSkillGridScreen.swift:86-104`), grow the icon box by 16%: 58 pt wide (from 50) and 1.16 × the old height (about 57 pt from 49 on iPhone 17 Pro). The extra height is paid for by the 2 pt name-to-row spacing and the 7 pt bottom padding, so the name and the tile size do not move; growth is capped at those 9 pt. Keep `.frame` on `SkillIcon`; do not touch `Skill.iconScale` or the PNGs.
- [x] Check that Calves and Prayer, which already fill their box, stay inside the tile and clear of the name at the chosen size. (First +16% capture, 10 Oct: the Calves shoe and the Prayer star's lower point sat directly on the progress bar, 0 px gap.)
- [x] Raise every icon clear of its progress bar without shrinking it (Ollie, 10 Oct): keep the icon's slot in the row so the name and level numbers do not move, and draw the icon as a tile overlay anchored 7 pt above the tile's bottom edge, so its box bottom sits 2 pt above the bar's top edge (bar: 2 pt tall, 3 pt from the tile bottom). The icon rises into the empty corner beside the right-aligned name. Measured on the 10 Oct capture: smallest gap above a bar 2.3 pt (Prayer), Calves 2.7 pt, others 5–10 pt; where a name shares columns with an icon the smallest gap is 8.3 pt (Hamstrings); no icon touches its level numbers. No shrinking was needed.
- [x] Add one line to `Apps/Shared/releases.json`, e.g. "Skill icons on the Skills tab are drawn larger, filling their tiles."
- [x] Move `tf-skill-icon-size` to branch (done 10 Oct); merged/live still to come. Move it to branch/merged with evidence as the contract requires.

Acceptance:
- `PhoneSkillTileLayoutTests` (app-hosted, `AppsTests/iOS`): on an iPhone 17 Pro tile height the icon box is 58 × about 57 pt (fails today: 50 × 49), the extra height is fully absorbed by the spacing and bottom padding so the name stays put, and every icon's box bottom sits at least 2 pt above its progress bar's top edge.
- `SkillIconScaleTests` stays green unchanged (relative sizing preserved).
- Simulator capture of the Skills tab on iPhone 17 Pro / iOS 27: all fifteen icons 16% larger, every one with a measured positive gap above its progress bar and clear of its name and level numbers.
- No other `SkillIcon` call site changes.
- No accessibility code added.

Open questions: none. (Calves/Prayer bar contact resolved: Ollie chose to raise all icons, 10 Oct.)
