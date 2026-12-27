# Home, Energy and XP Forecast: inventory for the iPad design

> Withdrawn on 26 December 2026: "the iPhone records, the iPad shows". An iPad does everything an iPhone does.
> Where this note says otherwise, the design document wins.

Repo: `/Users/olliepage/Developer/ironroad`, master `cb8044f44`. All paths below are relative to it. `XPF/` means `Apps/iOS/XPForecast/`.

How this was made: every file in this family was read in full, plus the stores, demo fixtures and capture tests behind it. Nothing was built or run. Layout advice, effort and the "unverified" launch arguments are judgement from the code, not something seen on a screen.

Not read: the original XP Forecast design canvas (`https://claude.ai/artifact/7n5zbB6sY8BsK8JX9oWm3k`) answers "not found" from here. The brief's written decisions and the capture tests' board names stand in for it.

## Contents

0. Shared facts: how Home is built, look, sample data, launch arguments
1. Home
2. Bonus weekend banner
3. Energy card
4. Energy detail
5. XP Forecast on Home (week)
6. Plan your week
7. Your routines (picker) and 8. Routine detail
9. The first-time reveal
10. Plan vs rest
11. Session (XP breakdown)
12. Set by set
13. Month
14. Mindful award
15. Hevy status and read status
16. PhoneFoldSection
17. Build order, code changes and traps
18. Problems that would break or mislead on iPad

---

## 0. Shared facts

### 0.1 Is the frame right?

Yes, with two additions from this family:

- **Lay out by the width of the page area, not by device.** Use three bands: **wide** (page 1000 pt or more: both landscapes), **middle** (700 to 999: 13" and 11" portrait), **narrow** (under 700: mini portrait at about 640, and split view). Each screen below gives all three.
- **The resource strip repeats Home's own numbers.** With Hitpoints, Power level, Energy and Kinetics always at the top, Home still needs its Power panel (it carries the route to the next level) and Energy card (it carries the next workout's XP tier and the last change). Keep both; do not draw either as a bare number.

### 0.2 How pages open today

- `PhoneRootScreen` draws one `PhoneShellOverlay` panel over the "well". Every destination visited stays alive, each in its own `NavigationStack`. Home is at `Apps/iOS/PhoneRootScreen.swift:1181-1208`.
- Every push in this family is `NavigationLink { destination }` or `.navigationDestination(item:)` on local state. **There is no path anywhere.** Nothing outside the stack knows which page is open.
- `.phoneShellNavigationDepth(n)` gives a pushed page the panel's own "Back" row and hides the system bar. In a side-by-side layout a page shown in a pane must have no Back row.
- Home's stack is thrown away when the account changes (`.id(settings.configurationVersion)`, `:1208`). The iPad selection must be cleared at the same moment.
- An alert on Home's stack (`:1205-1207`) reports forecast changes that failed: "That change wasn't saved. …", "Not everything was added. …", button "OK". It belongs at the shell or Home root on iPad so it shows whichever pane is open.

### 0.3 What survives a resize already, and what does not

| Held above the screens, survives | Held inside a view, lost |
|---|---|
| `xpForecast` store (`PhoneRootScreen.swift:50`): week shown, chosen day, ticked routines, folder folds, month offset, plans | Which page is open (all of it) |
| Energy, history, skills, sync status stores | Planner: `pickerDay`, `notAdded`, `showsReveal`, `detailPlanID`, `hasOpened` |
| Home block open or folded (`UserDefaults`, per player) | Picker: search text, `detailRoutineID`, `detailPastSessionID` |
| | Session: `opened` (the session it was made for) |
| | Set by set: `edit`, `selected`, `editingWeight` (it saves itself on leaving) |
| | Month: `selected` day |

### 0.4 Colours and type

Background 141109, well 23201A, inset 0A0906, frame 3B3A31, figure yellow FFE93F, cream F2E6C9, muted A89E7E, subdued 6D654E, header 8F8468, progress green 4CE887, warning orange E8A33D, level-up gold F2C94C, decay D8433B, decay text FF6B5B, dark label 241F16, phoneFrame 4B3C27, phoneRail 33291C, selected tile 77502B, bronze 8B6A35, dark bevel 171109, skill stone 4E4E4C, skill edge 312F2D, card border 4A3D2A, dark inner 1B160E, gold card border C8A060. Forecast tiles: done fill 1E3A27 with edge 2F7A4D; selected day fill 5A4A2A (month grid 4B3A1C); today fill 3A2F1A.

Panel outline is RGB (0.77, 0.68, 0.41) at 1.5 pt over a surface of (0.094, 0.125, 0.098) at 68% (`Apps/iOS/WorldMap/PhoneShellOverlay.swift:195-203`).

House type: `IronroadStyle.gameFont`, `.font(.label/.body/.link, size:)`, `.numberText` (house commas). `SectionLabel` is 13 pt capitals with 1 pt tracking. Surfaces: `stoneSurface`, `skillTileSurface(cornerCut: 6)`. Levels: `StackedLevel`.

Forecast language that must not change: **"≈" in a dashed gold box = estimate; solid green = earned; on day tiles a gold border = today and nothing else; bronze fill = the day you tapped; green tile = done; a small sword on a tile = Power rises that day; past days at 55% strength.** Bars are green (earned) plus plain muted gold (planned), no stripes. On a session card in Plan a yellow border means that session raises Power (`XPF/XPForecastPlanScreen.swift:248`).

### 0.5 Art sizes

- Skill icons are 256 px sources, pixel art, drawn nearest-neighbour in a frame, then scaled by `Skill.iconScale` 0.85 to 1.14 (`Apps/Shared/SkillIcon.swift`). They are already drawn at fractional multiples everywhere, so "whole-number multiples" cannot be met for them without new exports. Keep to frames already in use (22, 27, 31, 40, 42, 44x48, 50) and 64 or 128 where bigger.
- `RecoveryEnergyBoot` and `RecoverySleepMoon` are 64 pt art (1x/2x/3x): 64 and 128 pt are clean. Today they are drawn at 43, 72 and 38.
- `EquipmentWeapon` (the sword) is 44 pt art: 44 and 88 are clean. Today 26x34 and 30x38.
- `KineticCoin` is a 1254 px painting, fine at any size. `WorldClosedGate` is 995x1580.

### 0.6 Sample data (the demo fixtures)

Use these numbers in mock-ups; they are what the demo shows.

**`mid`: Wednesday 7 October 2026.** Power 49, total level 659. Week: total 650 › 671, levels 9 › 21, Kinetics 55 › 109. Plan XP this week 217,830. Power 50 on Saturday.

| Day | What | Detail |
|---|---|---|
| Mon 5 | Push A, done | +85,572 XP, coin +21; Chest 54 › 55, Shoulders 59 › 60, Triceps 52 › 54 |
| Tue 6 | Pull A, done | +135,601 XP, coin +34; Power level 49 |
| Wed 7 | today, nothing planned | |
| Thu 8 | Legs A | ≈151,256, coin +38; Back 63 › 64, Quads 62 › 63, Hamstrings 59 › 60, Glutes 53 › 55, Calves 53 › 54; 6 exercises, 1 not estimated |
| Fri 9 | Day 1: Upper | ≈7,808, coin +2; 4 exercises, 3 not estimated |
| Sat 10 | 5 km easy; Mobility flow | ≈58,766, coin +14; second not estimated |
| Sun 11 | nothing planned | |

Legs A exercises: Squat (Barbell) 37,661 (sets W 60x8 then four of 100x6; previous 57.5x8, 97.5x6); Romanian Deadlift (Barbell) 39,617 (3 x 8 · 90 kg); Lying Leg Curl (Machine) 14,452 (3 x 12 · 45 kg); Leg Press (Machine) 40,150 (3 x 12 · 160 kg); Standing Calf Raise 19,376 (3 x 15 · 80 kg); Nordic Curl, "Not yet known to the road". After it: Quads 64 in 1 workout, Back 65 in 7 workouts, Hamstrings 61, Glutes 56, Calves 55 in 1. The routine has a rep range 8 to 10 on the deadlift, a superset of deadlift and curl, a rest of 2:30 on squats and the note "Pause at the bottom."

Month (October): Power 49 to 53, total 659 to 721, next milestone Power 50. Done: 1 Legs A, 3 Running, 5 Push A, 6 Pull A. Planned: 8 Legs A, 9 Day 1: Upper, 10 5 km easy + Mobility flow, then Push A 12/19/26, Pull A 13/20/27, Legs A 15/22/29, 5 km easy 17/24/31.

Plan vs rest by Sunday 11 October: with plan Power 50, total 671; no training Power 49, total 659, decay 4,548 (Endurance 3,680, Conditioning 868).

| Skill | Plan | Rest | | Skill | Plan | Rest |
|---|---|---|---|---|---|---|
| Chest | 55 | 55 | | Glutes | 55 | 53 |
| Back | 64 | 63 | | Calves | 55 | 53 |
| Shoulders | 61 | 61 | | Core | 1 | 1 |
| Biceps | 56 | 56 | | Endurance | 54 | 52 |
| Triceps | 54 | 54 | | Conditioning | 39 | 37 |
| Forearms | 51 | 51 | | Flexibility | 1 | 1 |
| Quads | 63 | 62 | | Prayer | 1 | 1 |
| Hamstrings | 61 | 59 | | | | |

Routines: **Push Pull Legs** (Push A, 5 exercises, ≈87,613; Pull A, 5, ≈130,502; Legs A, 6, ≈151,256); **Running** (5 km easy ≈58,021; Hill intervals ≈28,227); **No folder** (Full Body A, 4, ≈128,598; Mobility flow, 1, "?"; Day 1: Upper, 4, ≈7,808). Past sessions: Pull A, Push A, 5 km easy, Legs A.

Other scenarios: `start` = Monday 5 October, Power 48, 650 › 672, ≈433,418 XP, coin 108, Power 49 tomorrow. `new` = 48 and 650, nothing planned. `missed` = Friday 9, 49/659 to 49/664. `done` and `repeat` also exist (`repeat` adds a recorded swim, ≈24,680).

### 0.7 Launch arguments

Taken from code and UI tests. **None was run for these notes.** All need a DEBUG build.

Base for the forecast (used by the tests as written):
`--ironroad-ui-smoke --ironroad-demo-world --ironroad-xp-forecast-demo=mid`, then tap `phone.navigation.home`. Adding `--ironroad-home-first` should open Home by itself. The forecast is filled, but the rest of Home reads as not connected (Connect prompt, "SETUP" badge, "NO WORKOUTS YET") and the forecast block starts folded: tap `phone.home.forecast.toggle`.

| To see | Arguments |
|---|---|
| Home, as full as one launch gets (unverified) | `--ironroad-ui-smoke --ironroad-demo-world --ironroad-demo-activity-receipts --ironroad-xp-forecast-demo=mid --ironroad-home-first` |
| Home, not connected | `--ironroad-ui-smoke --ironroad-home-first` |
| Bonus weekend banner | `--ironroad-ui-smoke --ironroad-bonus-weekend-proof` (options `--bonus-weekend-off`, `--bonus-weekend-receipt`); Home without the forecast, outside the shell |
| Energy card and detail, in debt at -12 | `--ironroad-ui-smoke --ironroad-energy-debt-review`, tap `phone.navigation.home`, then `phone.energy.card` |
| Session (Legs A), straight there | base + `--ironroad-xp-forecast-nudge=trainingDay:2026-10-08:plan-03` |
| Session with unweighed exercises | base + `--ironroad-xp-forecast-nudge=trainingDay:2026-10-09:plan-18` |
| Plan your week, straight there (unverified) | base + `--ironroad-xp-forecast-nudge=sessionSlipped:2026-10-08` |
| Plan, Picker, Routine, Compare, Month, Set by set | base, then taps given under each screen |
| Reveal | base with `=start`, then `phone.home.forecast.toggle`, `phone.home.forecast.edit`, `phone.forecast.plan.save` |
| "This routine has changed" | base + `--ironroad-xp-forecast-changed-routine=plan-03` |
| Changes refused (the alert) | base + `--ironroad-xp-forecast-refuses-changes` |
| Mindful award | `--ironroad-ui-smoke --ironroad-mindful-detail-proof`, then tap `phone.mindful.award.open` |

---

## 1. Home

**View:** `PhoneHomeScreen`, `Apps/iOS/PhoneHomeScreen.swift:9`; id `phone.home.screen`. Title in the panel: HOME.
**Reached:** Home tab (`phone.navigation.home`), app launch, tapping Hitpoints or Energy in the resource bar, a bonus-weekend push, a forecast push.

### What it shows, top to bottom (`:56-97`)

1. **Connect prompt**, only when no account is connected (`Apps/iOS/PhoneConnectPrompt.swift:7`): padlock 64x64, "NOT CONNECTED", button "CONNECT" (`phone.connect-prompt.action`), which opens Settings at Connection.
2. **Bonus weekend banner**, only while one runs (section 2).
3. **Your progress** (`:117-158`).
   - Heading "YOUR PROGRESS" and a capsule with a dot: "SYNCING", "UPDATED", "CACHED", "OFFLINE" or "SETUP".
   - Left, 92 pt wide: "POWER LEVEL" 15 pt, sword 26x34 and the number at 40 pt (`phone.home.fitness`). Then a thin bronze line.
   - Right (`phone.home.fitness-routes`), one of three:
     - *A plan that raises Power* (`:177-208`): "50 ON SATURDAY" (or "49 TOMORROW"), a green and gold bar, then a link "NEXT · THURSDAY", "Legs A", "+6 levels" in green and a chevron (`phone.home.forecast.next-session`), which opens that session.
     - *Otherwise, routes* (`:210-246`): "NEXT LEVEL: 50" and up to three rows (icon 19, skill, "n XP" muted, "+g" yellow), or "Build several skills together." With the forecast off it also shows "Suggested routes · any one" and the link "All routes & how it works" (`phone.home.fitness-wiki`) to the Wiki tab.
     - *At 99*: "LEVEL 99", "Your Power is at its highest level."
4. **XP Forecast** (section 5). On for all players since 4 October 2026.
5. **Energy card** (section 3).
6. **Recent progress** (`:277-293`): heading "RECENT PROGRESS" (or "STRONGEST SKILLS" when there is no latest workout) with "CURRENT LEVELS" opposite. Three tiles: skill name on its own row, icon 44x48, stacked level, then "+n XP" green or "n%" muted; a 3 pt green progress line along the foot; at least 94 pt high. With the forecast off the tile is the older one (icon 60x66, "n% TO NEXT"). **The tiles do nothing when tapped.**
7. **Latest workout** (`:296-343`): heading "LATEST WORKOUT" with "ADVENTURE LOG" (or "SYNCING") opposite. One card, the whole of it a link (`phone.home.latest-workout`) to the workout page:
   - 50x50 icon of the leading skill; title 20 pt; "Sat 10 Oct, 18:00  |  5 exercises  |  1h 5m" (plus "summary only" where true); XP figure over "XP", or "PENDING", or "XP RECORDED".
   - Boot 23, "n Energy cost", "WORKOUT XP" with the multiplier (`phone.home.energy-multiplier`), then a note at 11 pt (`phone.home.energy-note`).
   - Up to four skill rows (icon 27, name, XP, 3 pt share bar), then "+ n more skills", or "This saved workout does not include a skill breakdown."
8. **Notice** with a "!" (`:816`): "Showing the saved Adventure Log. …", "Skill levels could not refresh. …", or the cache's own error.

Pull to refresh reads workouts and the forecast.

### Other states of Latest workout

| State | Heading and text |
|---|---|
| Not connected | "NO WORKOUTS YET" / "Once Ironroad is connected, your latest workout appears here." |
| Loading | "CHECKING THE LOG..." / "Waiting for the latest scored workout." |
| Error | "LOG UNAVAILABLE" / the message |
| Empty | "TRAIN, THEN COME BACK" / "Your next session shows up here by itself." |

### What makes it iPhone-shaped

- One column capped at 520 pt (`:83`), centred: on a 1270 pt page, 750 pt is empty.
- Everything competes for the first screen, so the forecast is folded and pushes a page for each step.
- Power column fixed at 92 pt (`:136`); routes shrink from 15 to 13 pt to fit beside it.
- Only three skill tiles (`:383`, grid `:285`); only four skill rows on the workout (`:577`), then a count.
- `XPForecastHomeBlock`, `PhoneEnergyCard` and the workout card each push over Home (`:186`, `:305`, `PhoneEnergyCard.swift:11`).
- Pull to refresh is the only way to refresh.

### iPad

**Idea:** Home is a dashboard on the left that stays put, and a work area on the right that shows the page behind whichever card is chosen. The chosen card is joined to the work area by the bronze outline, the same device the rail uses for tabs.

**Wide, 13" landscape (page about 1270x960)**

- Left column, 430 pt, scrolls by itself if it must. In order: connect prompt or bonus banner when they apply; Your progress; XP Forecast as its existing one-line folded header (in the `mid` demo: "XP FORECAST", "+21 levels", coin "+109", "650 › 671"); Energy card; Recent progress, three tiles; Latest workout with **every** skill row and no "+ n more". Notice at the foot.
- Right work area, the rest (about 800 pt), scrolls by itself. It always shows something.

| Tap on the left | Work area shows |
|---|---|
| XP Forecast (default) | The forecast week, always open (section 5) |
| "NEXT · THURSDAY" line in Your progress | The forecast with Thursday chosen and that session's breakdown open |
| Energy card | Energy detail (section 4) |
| Latest workout | The workout page, `PhoneWorkoutDetailScreen` (`Apps/iOS/PhoneAdventureLogScreen.swift:539`); laid out by the Log family |
| "All routes & how it works" (forecast off only) | Wiki tab, as now |

- Default on opening: XP Forecast. With the forecast off: the latest workout, or Energy if there is none. Not connected: the forecast's own unread state would only repeat the connect prompt, so show the prompt alone, centred in the work area, and leave it out of the left column.
- The left column's selected card keeps its selection when the player changes tab and comes back.

**Wide, 11" landscape (about 1100x760).** Same, with 380 pt left and about 700 right. The left column is taller than the page (roughly 950 pt with all rows), so it scrolls. Order matters: Your progress, forecast line and Energy must fit in the first 760.

**Middle, portrait (930x1300 and 730x1130).** No left column: 380 beside 550 leaves neither enough room. Stack instead, using the height:

1. Your progress, full width: Power on the left third, bar and next session on the right.
2. XP Forecast, full width, open.
3. Energy card beside Recent progress (half each at 930; at 730 Energy 300 and tiles 410).
4. Latest workout, full width, skill rows in two columns.

At 930x1300 this should fit on one page without scrolling (estimate: 130 + 620 + 130 + 300). A tap pushes a page inside the same panel with a Back row, and that page is itself two-pane where it has the width.

**Narrow (mini portrait, 640).** The same stack in one column, forecast open, Energy above Recent progress. No 520 cap; 600 is fine.

**Pointer and keyboard.** Hover lights the stone on a card that can be opened. Up and down move between cards; Return opens. Command-R refreshes. Context menu on Latest workout: open it in the Log.

**Left as is:** the skill tiles do not open a skill today. Making them open that skill in the Skills tab is a small behaviour change that would be welcome, but it is new; treat it as optional.

### Code

Effort **L** (it carries the routing for the whole family).

- Add a routes enum: forecast week, forecast month, plan(day), session(planID), sets(planID, exerciseID), compare, energy, workout(id). Hold `selection` and `path` beside `xpForecast` in `PhoneRootScreen`, not in Home, so the iPhone shell can rebuild the same place as a stack and the iPad shell as panes.
- Replace the view-based links (`:186`, `:305`, `PhoneEnergyCard.swift:11`, and all of `XPF/`) with value links into that path.
- Split `body` into the pieces it already is (`headlinePanel`, `progressPanel`, `latestWorkoutPanel`, `PhoneHomeNotice`), which today are private members. Move the forecast's `syncForecast()` (`:93-115`) to the shell: it configures the store in Home's `onAppear`, so nothing would configure it if another tab opened first on iPad.
- `PhoneHomeLatestWorkoutCard` needs a row limit parameter (nil = all).
- Reusable as they are: the headline panel's three right-hand variants, skill tile, state panel, notice, connection badge, connect prompt. The progress bars use `GeometryReader` proportionally (`:498`, `:551`, `:760`) and are safe at any width.
- Dead code to ignore: `PhoneHomeHeadlineNumber` (`:416`), `unseenOutcomeCount`, `openOutcomeInbox`, `outcomeSyncMessage`.

**Demo:** `--ironroad-ui-smoke --ironroad-demo-world --ironroad-demo-activity-receipts --ironroad-xp-forecast-demo=mid --ironroad-home-first` (unverified).

---

## 2. Bonus weekend banner

**View:** `PhoneBonusWeekendBanner`, `Apps/iOS/PhoneBonusWeekendBanner.swift:6`; id `phone.home.bonus-weekend`. Top of Home while a bonus weekend runs; it removes itself when the time is up. Not tappable.

**Shows:** a 158 pt high picture of the closed gate under 66% black with a moving shine; "IT’S HERE"; "BONUS WEEKEND" 24 pt; "Every workout earns half again"; "Until …" with the end time; a 66x94 pennant "1.5×" over "XP"; 3 pt bronze border. `PhoneBonusWeekendReceiptLine` (`:74`) is a one-line version on workout pages.

**iPhone-shaped:** fixed height 158 (`:50`) with a picture that fills the width (`:14-17`). At 1270 pt the 995 px wide picture would show a thin blurred slice.

**iPad:** keep it at the width of the column it sits in: 430 wide by 158 high at the top of Home's left column. In portrait give it the full width but cap the picture at its natural width, anchored right behind the pennant, with the stone colour to its left. Do not make it taller.

**Code:** **S**. One width rule on the picture. Reusable.

**Demo:** `--ironroad-ui-smoke --ironroad-bonus-weekend-proof`

---

## 3. Energy card

**View:** `PhoneEnergyCard`, `Apps/iOS/PhoneEnergyCard.swift:4`; id `phone.energy.card`. On Home. Tap opens Energy detail.

**Shows, left to right:** ring 62x62 with the boot (43) inside; "ENERGY"; the balance at 31 pt with "/100"; the band in its colour: "ENERGIZED", "READY", "RECOVERING", "LOW"; one headline: "NEXT WORKOUT · FULL XP", "FULL XP FOR NOW" or "NEXT WORKOUT · <TIER> · n× XP". On the right the latest change: icon 25 with "+24 from sleep", "… Deep sleep bonus", "… from a standard night", "−n after <workout>" or "… from rest"; if there is none, "REST RESTORES" / "WORKOUTS SPEND". Then a chevron. At least 92 pt high.

**Other states:** without full access, "Connect fully in Settings → Connection to use Energy." In debt, the number is negative and red and the ring is empty.

**iPhone-shaped:** little. It is a row meant to be about 370 wide; stretched to 900 it would be mostly gap.

**iPad:** unchanged at 380 to 430 wide in Home's left column. When Energy detail is open beside it, turn the chevron off and join the card to the pane with the bronze outline. In portrait it takes half the width beside Recent progress.

**Code:** **S**. Its `NavigationLink` (`:11`) becomes a value link or a selection button. The drawing is reusable.

**Demo:** `--ironroad-ui-smoke --ironroad-energy-debt-review`, then tap `phone.navigation.home`

---

## 4. Energy detail

**View:** `PhoneEnergyDetailScreen`, `Apps/iOS/PhoneEnergyDetailScreen.swift:4`; id `phone.energy.detail`. From the Energy card.

**Shows, top to bottom:**

1. **Balance** (`phone.energy.balance`): ring 112 with the boot at 72; number 42 pt and "/100"; band; the same headline as the card.
2. **"RECENT CHANGES"** and one row per change (`phone.energy.history.<id>`): icon 31, title 13 pt, detail and time 10 pt, signed change 17 pt, "61 → 88" 9 pt. Empty: "Workouts, elapsed rest and connected sleep will appear here." (`phone.energy.history.empty`).
3. **"HOW ENERGY WORKS"** (`phone.energy.explanation`): one paragraph from `EnergyExplainer` (`Sources/IronroadCore/RecoveryEnergyPresentation.swift:338`), which changes with the rules in force.
4. **"SLEEP RECOVERY"** (`phone.energy.sleep`): moon 38; "Not enabled", "Unavailable", "Enabled — no sleep data yet", "Using Apple Health sleep" or "Needs attention"; "Manage this optional connection in Settings."
5. **Error** (`phone.energy.error`) when there is one.

**iPhone-shaped:** 520 cap (`:36`); four panels in one column, with the explanation below a long list; system type at 9 to 12 pt; its own solid background (`:12`), so it hides the panel's stonework.

**iPad:** two columns inside the work area.

- *Wide:* left 320: Balance, How Energy works, Sleep recovery, any error, all in view. Right, about 460: Recent changes, which scrolls alone; its heading stays put.
- *Middle:* the same split at 930 (340 and 560) and 730 (300 and 400).
- *Narrow:* one column in today's order, but Sleep recovery directly under Balance.
- The rows' small type should go to the house sizes (13 for title and detail, 11 to 12 for time). That is a type change at the same words, sensible on both devices.
- The ring can grow to 160 with the boot at a clean 128.
- Nothing here is tappable today, so no default selection is needed.

**Code:** **S to M**. All panels are private subviews of one file; only the arrangement changes. Use the shared destination background. One caution about the numbers themselves: see problem 1 in section 18.

**Demo:** `--ironroad-ui-smoke --ironroad-energy-debt-review`, then tap `phone.navigation.home` and `phone.energy.card`

---

## 5. XP Forecast on Home (the week)

**View:** `XPForecastHomeBlock`, `XPF/XPForecastHomeBlock.swift:7`; the day is `XPForecastDayPanel` (`:281`). On Home between Your progress and Energy.

### What it shows

**First use, folded** (`:36-55`): gold band "✦ XP FORECAST ✦" with a chevron. **Open** (`:175-211`): a round medallion with the sword and "48 › ?"; seven tiles M T W T F S S, each "?"; "See what your week will earn"; button "Set up ›" (`phone.home.forecast.set-up`), which opens Plan your week.

**With a plan, folded** (`:89`): "XP FORECAST", levels, Kinetics and total for the week, chevron (`phone.home.forecast.toggle`). In the `mid` demo: "+21 levels", coin "+109", "650 › 671".

**With a plan, open** (`:112-266`):

1. "XP FORECAST" and a chevron.
2. A switch, "WEEK" and "MONTH" (`phone.home.forecast.month`, which *pushes* the month), and a pencil (`phone.home.forecast.edit`), which opens Plan.
3. ‹ "This week · 5–11 Oct", a house button, › (`phone.home.forecast.week.previous`, `.today`, `.next`).
4. Seven tiles, 70 pt high, one letter each (`phone.forecast.day.N`): skill icon and "+4", or a plus.
5. The chosen day: "THURSDAY", or "MONDAY · DONE".
   - Done: the titles, "+85,572" in solid green, coin "+21", then "Chest 54 › 55" rows and "Power level 49".
   - Planned, for each session: title 19 pt, "≈ 151,256" dashed (or "Not estimated"), coin, chevron (`phone.home.forecast.session.<planID>`), "1 not estimated", then its level-ups.
   - One button "XP breakdown ›" (`phone.home.forecast.breakdown`): one session opens that session; several open Plan on that day. Ollie decided this on 10 October.
   - Empty: "Nothing planned" or "A rest day", and "+ Add to day" (`phone.home.forecast.add`).
6. Totals: "TOTAL LEVEL 650 › 671", "LEVELS 9 › 21", "KINETICS 55 › 109".
7. "Against a week of rest", "+12 levels ›" (`phone.home.forecast.compare`). Absent for a week that is over.

**Other states:** "WORKING IT OUT..." / "Reading your plan."; "FORECAST UNAVAILABLE" / message / "Try again" (`phone.forecast.retry`).

Messages come from `message(_:)` in the store, such as "Connect Ironroad in Settings to plan your week."

### What makes it iPhone-shaped

- The fold itself: it exists to save height.
- One-letter weekdays and 70 pt tiles (compact strip).
- One day at a time, with the session behind a button.
- Month, Plan, Session and Compare are all pushes from here (`:135`, `:155`, `:193`, `:247`, `:301`, `:319`, `:360`).

### iPad

**Wide.** This is Home's work area and the heart of the iPad app.

- **Header row:** "XP FORECAST"; WEEK | MONTH, which swaps the area in place; the period arrows in the middle; pencil at the right.
- **Strip across the full width:** the *full* tile used on Plan (84 pt, "THU" and the date), seven across at about 105 each.
- **Below, two panes.** Left about 330 (300 at 11"): the chosen day, exactly as the day panel says it, session rows acting as the selector. Right about 440 (380 at 11"): the breakdown of the chosen session (section 11 content), so "XP breakdown ›" is not needed and is hidden. A day with one session selects it. A day with several selects the first; the others are one tap away, which honours the "one button per day" decision without a trip to Plan. A done or empty day gives the whole width to the day panel.
- **Foot, always in view:** the three totals, and "Against a week of rest +12 levels ›", which opens Compare in this area.
- No fold. First use shows the teaser, large and centred, and "Set up ›" opens Plan in this area.
- **Default day:** the store already picks one (today, or the nudge's day).

**Middle.** Same block, open, full width, inside Home's stack: strip, then the day panel beside the totals and rest line (at 930, 520 and 370; at 730, 420 and 280). Session breakdown pushes. The day panel can be tall: with five level-ups let them run in two columns.

**Narrow.** The iPhone's open block, wider, with the full tiles and no fold.

**Pointer and keyboard.** Left and right move the chosen day; Command-left and right move the week; T returns to today. Hover on a tile shows its bronze edge, not gold, since gold means today.

**Drag:** a planned session can be dragged from the day panel to another day from today on. `store.move(planID:to:)` already does this and keeps the player's set changes, but no screen calls it (`XPF/XPForecastPhoneStore.swift:616`). It is a new thing the player can do, so it is question 2 in section 19.

### Code

Effort **M**.

- Lift the open/closed state out of the block. The iPad never reads or writes `store.isHomeBlockOpen` (`XPF/XPForecastPhoneStore.swift:182`); it is the player's saved choice for the folding block, which the same iPad still shows in a window under 700. `open(_ nudge:)` also sets it (`:242`), which is harmless.
- `.navigationDestination(item: $store.nudgeDestination)` (`:22`) pushes over Home. On iPad the same value must set the selection.
- Drop the `.id(...)` at `:380`; it exists only because the link is view-based.
- Reusable as they are: `XPForecastPeriodNavigator`, `XPForecastWeekStrip` (full or compact), `XPForecastDayTile`, `XPForecastDayPanel` (add "hide breakdown button" and "selected session"), the totals row, `XPForecastPowerMedallion`, `XPForecastStateView`. All stretch.

**Demo:** `--ironroad-ui-smoke --ironroad-demo-world --ironroad-xp-forecast-demo=mid --ironroad-home-first`, then tap `phone.home.forecast.toggle`. First use: `=new`.

---

## 6. Plan your week

**View:** `XPForecastPlanScreen`, `XPF/XPForecastPlanScreen.swift:6`; id `phone.forecast.plan`. Title "PLAN YOUR WEEK".
**Reached:** "Set up", the pencil, "+ Add to day" on Home or Month, "XP breakdown" on a day with several sessions, and the push for a session that slipped.

### What it shows

1. ‹ "This week · 5–11 Oct" house › (`phone.forecast.plan.week.*`). It cannot go back past this week.
2. Seven full tiles, "WED" and date (`phone.forecast.plan.day.N`).
3. "WEDNESDAY 7" with "NOTHING PLANNED", "REST DAY", the earned figure or the estimate.
4. The day:
   - *Done:* card "<titles>", "Done. This day shows what was earned."
   - *Empty:* icon in a circle, "A rest day, for now" (or "A rest day"), "+ Add to day" (`phone.forecast.plan.add`).
   - *Sessions* (`:177-250`), a card each: icon, title 23 pt, "6 exercises · 1 not estimated", estimate; a bar for the leading skill, "Quads … to 64"; "XP breakdown ›" (`.breakdown`); "Remove" in red (`.remove`). Extra lines when true: "Repeats your session from Sat 3 Oct." (`.repeats`); "This routine has changed since you planned it." with "Update" (`.update`); "This routine was deleted; the saved copy still counts."
   - Dashed "+ Add another" (`.add-another`). A finished today can still take another session.
5. Footer link "THIS WEEK" (or "THAT WEEK"), "Power 49 › 50", "≈ …", coin (`phone.forecast.plan.compare`), to Compare.
6. "Save" (`phone.forecast.plan.save`). **Everything is already saved when it is added.** Save closes the page, or plays the reveal the first time.

**Other states:** "WORKING IT OUT..." / "Reading your week."; "FORECAST UNAVAILABLE". Changes that fail raise the alert in 0.2: "That change wasn't saved. …", "Your plan is full. Remove something from it first.", "To save plans, reconnect with a full setup code in Settings → Connection."

### What makes it iPhone-shaped

- 520 cap from the shared `XPForecastScreen` (`XPF/XPForecastComponents.swift:359`).
- Routines live in a full-height sheet (`:57-67`) that covers the week you are filling.
- One day at a time; adding to three days means opening the sheet three times.
- The reveal is a full-screen cover (`:68`).

### iPad

**Wide.** The planner takes the whole page, replacing Home's left column (it is a task, and it needs the width). A Back row, or tapping Home in the rail, returns to the dashboard.

- **Top:** title, week arrows, and the strip across the full width.
- **Left pane, about 700 at 13" (560 at 11"):** the chosen day as today. Session cards two across when there are two or more.
- **Right pane, 420, always open: "Your routines"** (section 7) for the chosen day, headed "ADD TO WEDNESDAY 7". Tick and Add, or drag a routine onto a tile or the day. Tapping another day changes the heading; ticks stay.
- **Foot, pinned:** the "THIS WEEK" line and Save.
- "+ Add to day" and "+ Add another" are not needed while the pane is open; hide them. On an empty day the day pane keeps "A rest day, for now".
- A past or finished day: the pane stays, its Add is off. Today, even when done, still takes a session.
- "XP breakdown ›" replaces the *day* pane with the session, with Back in that pane; the routines stay.

**Middle, 930.** Same, at about 500 and 400. **730:** 370 and 330 is too tight for 23 pt titles beside estimates. Use the iPhone's flow: strip, day, and routines as a sheet, centred and about 560 wide, not full screen. **Narrow:** the same.

**Pointer and keyboard.** Drag a session card to another tile (question 2). Context menu on a card: XP breakdown, Remove. "Remove" has no confirmation today; with a pointer and a keyboard shortcut a slip is easier. So leave the Delete key out unless Command-Z can undo it.

### Code

Effort **L** with the picker.

- The `.task` at `:44` changes the store's week and day, which Home also reads. In a stack that is hidden; side by side it would make Home's strip jump. As the planner replaces the dashboard on iPad, it is safe, but run it on *entering* the planner, not each time the pane rebuilds after a resize. `hasOpened` is view state and would be lost, so lift it with the route.
- Lift `detailPlanID` and `pickerDay` into the route; keep `notAdded` with whichever view performs the add.
- Session cards, headings, footer and buttons are reusable.

**Demo:** `--ironroad-ui-smoke --ironroad-demo-world --ironroad-xp-forecast-demo=mid --ironroad-home-first`, then `phone.home.forecast.toggle`, `phone.home.forecast.edit`. Direct (unverified): add `--ironroad-xp-forecast-nudge=sessionSlipped:2026-10-08`.

---

## 7. Your routines (the picker)

**View:** `XPForecastRoutinePicker`, `XPF/XPForecastPlanScreen.swift:318`; id `phone.forecast.picker`. A sheet at full height with its own `NavigationStack`, from "+ Add to day" and "+ Add another".

### What it shows

1. "ADD TO WEDNESDAY 7", "Your routines", ✕ (`.close`).
2. Tally: "SELECTED" "≈ n XP" and "+ n routines not estimated"; "THIS WEEK" (or "THAT WEEK") "≈ n" and coin. The figures count up as you tick.
3. Search "Search routines and past sessions" (or "Search routines"), and a refresh button with the time of the last read (`.refresh`).
4. Folders, folded at first, remembered per player: glyph, name, "7 routines · 2 ticked" (`phone.forecast.picker.folder.f1`, `.f2`, `.none`).
5. Rows: tick box, icon 42, title 23 pt, "5 exercises", "≈ n" or "?", › for the routine (`phone.forecast.picker.detail.<id>`).
6. "Past sessions", "4 sessions", or "No past sessions in the last 90 days" (`.folder.past`). Activities recorded in Apple Health have no ›.
7. "Add" (`.add`).

**Other states:** "READING YOUR ROUTINES..." / "This can take a moment the first time."; "ROUTINES UNAVAILABLE"; "SHOWING THE LAST COPY" with the reason; "NO ROUTINES YET" / "Save a routine in your workout app and refresh to see it here."

### iPhone-shaped

A sheet; folders folded to save height; its own back button, because it sits outside the panel (`:60-64`).

### iPad

- **As the planner's right pane, 420 wide.** Header, tally and search stay put; folders scroll; Add pinned at the foot. No ✕.
- **Folders open** on first use where the pane is tall enough for all of them. The demo has 8 routines: at about 64 each plus three headings, roughly 620, which fits a 13" page and not an 11" one. If the player has folded one, respect it.
- › shows the routine (section 8) in this same pane with Back.
- **730 and narrow:** a centred sheet about 560 wide.
- **Drag:** each row can be dragged to a day. A row that is one of several ticked carries them all.
- Command-F goes to search; Return adds.

### Code

**L** together with the planner.

- **Estimates depend on the day.** `loadLibrary(for:)` (`XPF/XPForecastPhoneStore.swift:489`) sends two requests and the server replays history for each. The sheet does it once per opening. A permanent pane must reload when the chosen day changes: wait about half a second after the last tap, keep the old figures on screen until the new ones arrive (the store already does), and skip the read for days that cannot be planned.
- The picker takes `day` once and ends by calling back (`:57`). It needs to follow a changing day and to stay after Add. Ticks (`pickedRoutineIDs`) are in the store and are cleared by a successful add already.
- Add must say what failed: `addPicked(to:)` returns the message the sheet passes to `notAdded`; in a pane show it at once.
- Rows, folder headings, tally and states are reusable.

**Demo:** as Plan, then `phone.forecast.plan.add` (choose an empty day such as Wednesday 7). With a recorded swim: `=repeat`.

---

## 8. Routine detail

**View:** `XPForecastRoutineScreen`, `XPF/XPForecastRoutineScreen.swift:6`; id `phone.forecast.routine`. From › in the picker.

**Shows:** the routine's name and its folder; the estimate and "1 not estimated"; a card per exercise: title 21 pt, "8–10 reps · Rest 2:30", estimate or "Not estimated", its sets as wrapping chips ("W 60×8", "100×6"), the reason, notes in italics; "SUPERSET" above a pair; button "Add to Wednesday", which ticks the routine and goes back.
**Other states:** "READING THE ROUTINE...", "ROUTINE UNAVAILABLE".

**iPhone-shaped:** 520 cap; otherwise it stretches (the chips wrap by a real layout, `:134`).

**iPad:** in the planner's right pane, 420 wide, with Back to the list; exercise cards in one column, button pinned at the foot. In the sheet at 560 the same. No layout of its own is needed.

**Code:** **S**. Takes a routine or past session id, day and callback. It reads by itself, so give it `.id(routineID)` in a pane.

**Demo:** as the picker, then open folder `phone.forecast.picker.folder.f1` and tap `phone.forecast.picker.detail.r-legs-a`.

---

## 9. The first-time reveal

**View:** `XPForecastRevealScreen`, `XPF/XPForecastRoutineScreen.swift:172`; id `phone.forecast.reveal`. A full-screen cover the first time a player presses Save with a plan; once per player.

**Shows:** on black, a gold-edged card: the "✦ XP FORECAST ✦" band; the medallion; seven day tiles that light one at a time every 0.75 s; Power "48 › 50" with "Power, tomorrow" naming the day it rises; then "LEVELS", "TOTAL LEVEL", "KINETICS"; and "Continue" (`phone.forecast.reveal.continue`), which works once the sequence ends.

**iPhone-shaped:** the card is capped at 520 and pinned to the top (`:253`): on a 13" screen it would sit high with a black field below.

**iPad:** a 560 pt card centred over the page, dimmed to about 70% black, not a black screen. The tiles can be 64 wide. Every size gets the same card; at 640 it has 40 pt either side. Return presses Continue. When it closes, land on Home's week with the plan in it.

**Code:** **S**. Present it from the shell or the planner's root as an overlay. If the window is resized mid-way the animation state is lost, which would replay it; hold "showing the reveal" with the route.

**Demo:** `--ironroad-ui-smoke --ironroad-demo-world --ironroad-xp-forecast-demo=start --ironroad-home-first`, then `phone.home.forecast.toggle`, `phone.home.forecast.edit`, `phone.forecast.plan.save`.

---

## 10. Plan vs rest

**View:** `XPForecastCompareScreen`, `XPF/XPForecastRoutineScreen.swift:282`; id `phone.forecast.compare`. From "Against a week of rest" on Home and the "THIS WEEK" line in Plan.

**Shows:** "PLAN VS REST", "BY SUNDAY 11 OCTOBER"; two cards, "WITH PLAN" and "NO TRAINING", each with Power 38 pt, Total level, XP earned, Decay, Kinetics; a bar "DIFFERENCE" "+12 levels", "Power +1", coin; "SKILL BY SKILL", "PLAN · REST" and a 44 pt row for all fifteen skills, with "Rest: −3,680 XP" (or "Both: −n XP") where Decay bites.

**iPhone-shaped:** 520 cap; fifteen rows of 44 (660 pt) below two cards: always a long scroll.

**iPad:** everything at once.

- *Wide, in Home's work area (about 800):* cards side by side with the difference bar under them, full width; then the skills in **two columns** (eight and seven rows, about 350 pt high). Fits 960 without scrolling; at 760 it scrolls a little.
- *Middle:* the same as a pushed page. *Narrow:* the skills in one column.
- Keep the skill order. No group headings.

**Code:** **S to M**. It takes only the payload and calendar, so it can be shown anywhere. The list becomes a two-column grid.

**Demo:** base with `=mid`, then `phone.home.forecast.toggle`, `phone.home.forecast.compare`.

---

## 11. Session (XP breakdown)

**View:** `XPForecastSessionScreen`, `XPF/XPForecastSessionScreen.swift:7`; id `phone.forecast.session`. From a session row or "XP breakdown ›" on Home, a card in Plan, a planned day in Month, "NEXT · THURSDAY" in Your progress, and the training-day push.

**Shows:**

1. "LEGS A", "THURSDAY 8 OCTOBER".
2. "≈ 151,256 XP · coin +38".
3. Only if something was left out, one notice: "UNWEIGHED" or "NOT ESTIMATED", with a row per exercise. A missing weight has "Add weight ›" (`phone.forecast.session.gaps.<id>`), which opens the set screen. Others say why, or "No forecast available". Ollie set this wording on 10 October.
4. "LEVEL UPS": up to six tiles in three columns: skill, icon, new level green, "+1", "64 in 1 workout". None: "NONE THIS TIME", "No level-ups this time, but every skill below moves closer."
5. "Power 49" row with the sword.
6. "EXERCISES" and "XP": a row each, "Squat (Barbell)", "4 × 6 · 100 kg" (or "No weight yet"), its XP, › (`phone.forecast.session.exercise.<id>`), to set by set. Activities show as "Cardio" with no ›.
7. The assumptions: "Assumes your Energy stays where it is today.", "Rep ranges count from the bottom of the range."

**iPhone-shaped:** 520 cap; three tiles a row (`:59`), six at most (`:133`); the notice is a small scroller of its own, four rows high (`XPF/XPForecastComponents.swift:412-424`), which is awkward inside a pane that scrolls; the exercise you change is on another page from the total it changes.

**iPad: session and sets side by side.**

- *Opened from Home's week (wide):* the breakdown is already in the right pane of the work area (section 5), about 440 wide, level tiles three across. Tapping an exercise gives the session the whole work area: **left about 380 (330 at 11"):** title, estimate, notice, level-ups two across, Power, exercises, assumptions; **right about 400 (360 at 11"):** the sets of the chosen exercise (section 12). A Back row returns to the week.
- *Middle (930, 730):* pushed page, the same two panes: 440 and 460, or 350 and 350.
- *Narrow:* one column, sets push, as now.
- **Default exercise:** the first with "No weight yet", otherwise the first.
- The notice shows all its rows; no inner scroller.
- An exercise that cannot be estimated is not selectable, as now.
- Up and down move between exercises.

**Code:** **M**.

- `@State private var opened` (`:11`) keeps the session the view was *made* with and re-reads it by id. In a pane that shows Thursday and then Friday it would stay on Thursday. Give the pane `.id(planID)`.
- If the plan is removed while its page is open, Plan and the push route clear their own link (`XPF/XPForecastPlanScreen.swift:89-93`, `XPF/XPForecastPhoneStore.swift:415`); from other links the page keeps showing the session it opened with. In a pane, clear the selection when the plan has gone.
- Split the body into "figures and level-ups" and "exercises" so Home's pane and the two-pane page share them. Give `XPForecastGapNoticeView` a "show all rows" option.

**Demo:** `--ironroad-ui-smoke --ironroad-demo-world --ironroad-xp-forecast-demo=mid --ironroad-xp-forecast-nudge=trainingDay:2026-10-08:plan-03`. Unweighed: `…:2026-10-09:plan-18`.

---

## 12. Set by set

**View:** `XPForecastSetScreen`, `XPF/XPForecastSessionScreen.swift:173`; id `phone.forecast.sets`. From an exercise, or "Add weight ›".

**Shows:** the session's name; "Squat (Barbell)" 22 pt and its live XP in gold (`.xp`); "Best estimate n kg" where known, and "(+n)" against the plan; "YOUR PLAN ONLY". A table: "SET", "PREVIOUS", "KG", "REPS", "XP". Warm-ups are "W". Tapping a weight or a rep count opens an editor under that row: "−2.5 kg" and "+2.5 kg" (or "−1 rep", "+1 rep"), 92x50 with the XP each would change; "Warm-up", "Normal", "Failure", "Drop", each with "now" or its difference. Then "+ Add set  (+n XP)" and "Reset".
**Other states:** "NOT ESTIMATED" / "This exercise has no sets that can be estimated." or "Update the app to try changes here." An exercise with no weight opens with its first empty weight ready; nothing is filled in for the player.

**iPhone-shaped:** column widths fixed for 360 pt: 34, flexible, 54, 44, 70 (`:277-320`); the editor pushes later rows down.

**iPad:** the right pane of the session page.

- At 400 to 460 the table fits as drawn. Give KG and REPS 72 each and rows 48 so they are easy to hit.
- Keep the editor under its row; there is room for all sets of a normal exercise plus the editor.
- With a keyboard: Tab moves KG, REPS, next row; up and down step by the same 2.5 kg and 1 rep as the buttons; Return closes. Typing a figure would be new behaviour; the buttons are the only way today. Leave it out unless asked for.
- The title row drops the session's name, which is already on the left.
- On its own (narrow) it is the iPhone page.

**Code:** **M**, and the one place in this family where a careless split would **damage data**.

- `edit` is made once in `onAppear` for one exercise (`if edit == nil`, `:255-257`), and saved in `onDisappear` (`:270`) and when the app goes to the background (`:269`). If the pane changes exercise without a new identity, the old exercise's sets stay on screen under the new title and are saved against it. Use `.id(planID + exerciseID)`; the outgoing view then disappears and saves properly.
- Changes save only on leaving. Beside the session, that means the total, the level-ups and the exercise's own XP on the left stay old while the figures on the right move. Either save a moment after the last tap (each save makes the server re-score), or label nothing and accept it until the player picks another exercise. Recommended: save about a second after the last change, through the existing `store.save(_:planID:)`.
- Do not present two of these for one plan at once.

**Demo:** the session arguments above, then tap `phone.forecast.session.exercise.` + the first exercise's id (the tests use the first element with that prefix).

---

## 13. Month

**View:** `XPForecastMonthScreen`, `XPF/XPForecastSessionScreen.swift:514`; id `phone.forecast.month`. From MONTH on Home's block. Title "XP FORECAST".

**Shows:** ‹ "This month · October 2026" ›; "MON" to "SUN" and a grid, cells at least 50 high, each with the date, an icon at 20 and "done", "+n" or "today"; a legend "Done", "Planned", "Free" (dashed), "Power up"; an end card: "END OF MONTH" with Power and "Total 721", "NEXT MILESTONE" "≈ Power 50 · Oct". Tapping a day adds its detail **below all of that**: "DONE"; or "PLANNED", title and estimate, "This session takes Power to 50", to the session; or "NOTHING PLANNED", "Rest day · Sunday 11", "+ Add to day".
**Other states:** "WORKING IT OUT..." / "Reading your month."; "FORECAST UNAVAILABLE".

**iPhone-shaped:** 50 pt cells with no room for a name; the tapped day appears at the very bottom, off screen; nothing is chosen at the start; it is a page, though the switch that opens it looks like a toggle.

**iPad: a proper calendar.**

- *Wide, in Home's work area (about 800):* the grid at about 520 (cells 74x84) with the legend under it; right, 260: the chosen day, then the end-of-month card. At 11" (about 700): grid 430 (cells 61x76), right 250. WEEK | MONTH swaps in place.
- Cells of 84 have room for the date, icon at 31 and the figure. Session names do not fit at 74 wide and are in the day pane.
- *Middle, 930:* pushed page; grid 620 (cells 88x96), day 290. At 88 wide the title ("Legs A") fits under the icon on one line, cut short if long. It is the same data the day detail shows.
- *730:* the grid at full width, and beneath it the chosen day beside the end card.
- *Narrow:* as the iPhone, with the chosen day directly under the grid, above the end card.
- **Default:** today in the current month; the 1st otherwise.
- Tapping the session in the day pane opens it as in section 11. Double-click on a day goes to that day's week.
- Arrow keys move the day.

**Code:** **M**. `selected` is view state: lift it. Cells take their height from a constant. The grid, legend, end card and day detail are separate pieces of one file.

**Demo:** base with `=mid`, then `phone.home.forecast.toggle`, `phone.home.forecast.month`; tap `phone.forecast.month.day.10-31` for a planned day.

---

## 14. Mindful award

**View:** `PhoneMindfulAwardDetailScreen`, `Apps/iOS/PhoneMindfulAwardDetailScreen.swift:24`. Title "Mindful session". **Not opened from Home.** It is pushed from a Prayer entry in a skill's training history (`Apps/iOS/PhoneSkillDetailScreen.swift:1993`), so the Skills family decides where it sits.

**Shows:**

- "AWARD RECEIPT": Prayer XP awarded, Occurred, Award ID, and "This is the XP recorded by Ironroad. The original session duration can differ from credited time because of overlaps, sleep and daily limits."
- "ORIGINAL HEALTH RECORD": Source app, Source bundle, Started, Ended, Duration, Health sample ID, Device, and a note. Or one message in its place: "Reading the original Health record…"; "Mindful minutes are disabled. Enable them in Settings to inspect the original Health record." (`phone.mindful.health-unavailable`); older award, unavailable, removed or read-failed versions, each ending "Your saved award receipt is shown above."
- "The connection changed. Return to training history to open an award from the current account."

**iPhone-shaped:** 560 cap (`:83`); system type; and copy that names the iPhone (`:11-20`, `:150`, `:156`).

**iPad:** the two panels side by side from 700 pt, stacked below. In the Skills detail pane (likely 450 to 600 wide) that means stacked, which is fine; drop the cap. "Shown above" must stay true, so do not put the receipt to the right.

**Code:** **S**. See problem 9 on the wording.

**Demo:** `--ironroad-ui-smoke --ironroad-mindful-detail-proof`, then tap `phone.mindful.award.open`

---

## 15. Hevy status and read status

**Views:** `PhoneWorkoutSyncStatusView` (`Apps/iOS/PhoneWorkoutSyncStatusView.swift:6`) and `PhoneReadStatusView` (`Apps/iOS/PhoneReadStatusView.swift:3`). **Neither is on Home.** Both are in Settings, under diagnostics (`Apps/iOS/SettingsScreen.swift:1013-1027`). Home uses only the sync snapshot, for the XP policy.

**Hevy status shows:** "HEVY STATUS"; one line such as "Hevy check complete", "Waiting for the first Hevy check.", "Checking for missed workouts.", "Hevy isn't connected to this server.", "Showing saved source status." or "Waiting for source status."; "Last source contact: …", "Last completed check: …", "Last workout import: …" or "No workout import recorded yet."; "n queued · n processing · n waiting to retry". Failures: "Hevy could not be checked. Ironroad will retry.", "Hevy returned an incomplete workout list. Ironroad will retry.", "A discovered workout is waiting to be processed. Ironroad will retry."
**Read status shows:** "Last updated …" or "Waiting for your workout progress.", and "Updating…", "Update unavailable", "Waiting for progress" or "Up to date".

**iPad:** nothing of their own. They fill whatever width Settings gives them; keep that to about 600 so lines stay readable.

**Code:** **none**. **Demo:** none in this family (they need a connected account).

---

## 16. PhoneFoldSection

**View:** `Apps/iOS/PhoneFoldSection.swift:28`. A stone rail with a title and a chevron. Not used on Home itself; it is the shared fold on the activity receipt (`PhoneActivityReceiptView:126`), the workout result (`PhoneWorkoutOutcomeScreen:465` "WORKOUT XP BY SKILL" or "SKILL XP", `:550` "WORKOUT DETAILS"), the skill page (`:752` "XP ADJUSTMENTS") and the Log (`PhoneAdventureLogScreen:2388`, `:2390`).

**iPad:** the frame's rule, "things folded only for lack of room are open", applies to every use. Add one environment value, "folds stay open". With it, the section draws its title as a plain heading with no chevron and no button, and its content always. Set it in the iPad shell from 700 pt. "XP ADJUSTMENTS" is bookkeeping rather than something short of room; the Skills and Log families should choose for it.

**Code:** **S**. One file. Keep the toggle's identifier only where there is still a toggle; UI tests that tap it need the iPhone shell.

---

## 17. Build order and traps

1. **Routes and selection above the screens.** Without this, going from two panes to one loses the player's place in every screen here. Suggested shape: an observable `HomeNavigation` in `PhoneRootScreen` with `card` (forecast, energy, workout), `forecastPage` (week, month, plan, compare, session) and the ids each needs.
   - Wide to narrow: the card's page becomes a pushed page if the player had chosen something; if it is only the default, show plain Home.
   - Narrow to wide: the pushed page becomes the selection.
2. **Take the shell out of the screens.** `XPForecastScreen` (`XPF/XPForecastComponents.swift:323`) supplies title, subtitle, scroller, 520 cap, padding and back button for eight screens. Give it a "pane" form: no cap, no back button. That alone makes every forecast screen usable in a pane.
3. Home's split and the forecast week (sections 1 and 5).
4. Session and sets (11, 12), with the identity rules.
5. Planner and routines (6, 7, 8), the largest single piece.
6. Month, Compare, Energy, Reveal, banner.

Traps:

- **Identity.** Session by `planID`, sets by `planID + exerciseID`, routine by routine id.
- **One shared week.** Home's strip, the planner's strip and the nudges all move `store.weekOffset` and `store.selectedDay`. That is right for one place at a time; do not show Home's strip and the planner's together.
- **Energy tier.** Home tells the forecast which tier to assume when Energy changes (`PhoneHomeScreen.swift:91`). Move it with `syncForecast()`.
- **Bottom gap.** The panel adds `fadeHeight + 52` under all scrolling content for the floating resource pill (`Apps/iOS/WorldMap/PhoneShellOverlay.swift:217`). The iPad has no pill; without a change every pane ends in an empty band.
- **Tapping the open tab closes the page** in the iPhone shell. In the iPad rail it must do nothing, or return to the tab's first page.
- **Tests.** The capture tests tap `phone.home.forecast.toggle` and `.breakdown` first; both disappear on iPad. Keep every other identifier so the same tests can run with a different opening.
- **No scan test covers a width cap**, but several cover fonts, numbers and links (`Tests/IronroadCoreTests/*ScanTests.swift`, `XPForecastScreenScanTests.swift` among them). New files under `Apps/iOS` are scanned too.
- **Windows.** The project does not declare support for several windows. Keep it that way: two windows would share one forecast store and fight over the week.

### Effort at a glance

| Screen | Effort |
|---|---|
| Home split and routing | L |
| Bonus banner | S |
| Energy card | S |
| Energy detail | S to M |
| Forecast week | M |
| Plan your week, with routines pane | L |
| Routine detail | S |
| Reveal | S |
| Plan vs rest | S to M |
| Session | M |
| Set by set | M |
| Month | M |
| Mindful award | S |
| Hevy status, read status | none |
| Fold section | S |

---

## 18. Problems that would break or mislead on iPad

Each is from reading the code; none was reproduced.

1. **The iPad would keep its own Energy, and could settle workout XP with it.** This is the most serious one, and it is not a layout matter.
   - Energy is worked out on the device from a local file created at first launch, starting at 100 (`Apps/iOS/RecoveryEnergyPersistence.swift:59-64`; `Sources/IronroadCore/RecoveryEnergy.swift:60`, `:795`), with sleep read from that device's Apple Health and the sleep switch off until turned on there. So a new iPad shows a different Energy from the iPhone.
   - Each device also answers the server's request for "Energy before this workout" (`Apps/iOS/RecoveryEnergyStore.swift:848`, `:1166`). The first answer stands: a later, different one is refused as a conflict and dropped (`submitPersistedXPAttestation`, the `.conflict` case). An iPad opened first after a workout could therefore fix that workout's XP multiplier from the wrong balance.
   - The server applies the same rule from its side: a finished workout only accepts the same answer again (`Sources/IronroadPersistence/SQLiteRecoveryEnergyXPStore.swift:207`).
   - Both devices also upload readings, and nothing in the upload marks one device as the main one (`Sources/IronroadPersistence/SQLiteRecoveryEnergySnapshotStore.swift`).
   - The server has no route that gives a reading back: `WebhookRouter.swift` only accepts them (`:1380`). The Watch gets Energy from the phone directly, which an iPad cannot do. So showing the iPhone's Energy on an iPad needs a small new server read. That is outside "nothing invented" and needs a yes.
   - The forecast assumes the device's own Energy tier (`PhoneHomeScreen.swift:91`), so the two devices could show different estimates for one plan.
   - Safest first step: on iPad, do not send answers or readings at all (`finalizePendingWorkoutXP` and the upload), so the iPhone stays the only judge. I found nothing in the docs that settles which device should own Energy.
2. **Set changes could be saved to the wrong exercise** if the sets pane is reused when another exercise is chosen (`XPF/XPForecastSessionScreen.swift:255-270`). Section 12.
3. **The session pane would keep showing the first session** (`XPF/XPForecastSessionScreen.swift:11`). Section 11.
4. **The player's place is lost on every resize**: all links are view-based and no path exists (`PhoneHomeScreen.swift:186`, `:305`; `XPF/XPForecastHomeBlock.swift:22`, `:135`, `:155`, `:193`, `:247`, `:301`, `:319`, `:360`; `XPF/XPForecastPlanScreen.swift:83`, `:278`).
5. **A push about training opens over Home** instead of choosing a pane (`XPF/XPForecastHomeBlock.swift:22`).
6. **Routine estimates are for one day** and would be wrong beside another day unless re-read (`XPF/XPForecastPhoneStore.swift:489`).
7. **Figures beside the set editor stay old** until the editor closes, because it saves only then (`XPF/XPForecastSessionScreen.swift:269-270`).
8. **"Remove" has no confirmation** (`XPF/XPForecastPlanScreen.swift:177-250`).
9. **Copy that names the iPhone** would be wrong on an iPad: "Credited on this iPhone…", "Scored on this iPhone…", "Read from Apple Health on this iPhone" (`Apps/iOS/PhoneMindfulAwardDetailScreen.swift:11-20`, `:150`, `:156`). The award may well have been credited on the phone, so "this device" would also be wrong for some.
10. **The app is built for iPhone only, upright only** (`project.yml:101-102`).
11. **The bonus picture blurs and crops** at iPad widths: no nearest-neighbour setting, stretched to fill (`Apps/iOS/PhoneBonusWeekendBanner.swift:14-17`).
12. **Energy detail paints its own solid background** (`Apps/iOS/PhoneEnergyDetailScreen.swift:12`), which would sit as a slab inside the translucent panel.
13. **No single launch shows all of Home filled in.** The forecast demo leaves the rest of Home "not connected". For screenshots, a combined demo is needed, or the unverified arguments in 0.7.
14. **An older rule says iPhone 17 Pro only** (`docs/superpowers/plans/2026-10-10-tf-skill-icon-size.md`, "Target device"). Ollie's iPad request replaces it; the doc should be updated when the iPad work lands so an agent does not act on it.

## 19. Questions for the owner

1. When a player has both, should the iPhone alone settle Energy, with the iPad only showing the iPhone's latest figure? (Problem 1.) Suggested: yes. It needs one small server addition; until then the iPad would show its own figure or none.
2. May a planned session be dragged to another day on iPad? The iPhone has no way to move one: you remove it and add it again. The code for moving exists and is unused.
