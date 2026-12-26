# Skills family: iPhone today, iPad proposal

> Withdrawn on 26 December 2026: "the iPhone records, the iPad shows". An iPad does everything an iPhone does.
> Where this note says otherwise, the design document wins.

Repo read: `/Users/olliepage/Developer/ironroad`, commit `cb8044f44` (26 Dec 2026). Read-only study: nothing was built, run or tested. Paths below are relative to the repo unless absolute. "pt" is SwiftUI points.

Contents

- A. The whole Skills page on iPad (read this first)
- B. Decisions already made by Ollie that bind this family
- C. Screens 1 to 9, one section each
- D. State and routing to build
- E. Tests that pin this code
- F. Launch arguments
- G. Problems
- H. Questions for the owner

---

## A. The whole Skills page on iPad

### A1. The idea

On iPhone a player taps a tile, reads a page, taps a lift, reads a page, taps Back twice. Four levels deep in the worst case (grid, skill, XP history, Set XP). On iPad three of those levels are on screen at once and nothing covers anything:

1. **Grid**: all 15 skills, "Power level N", "Total level: N". Never scrolls. Never leaves.
2. **Skill page**: the selected skill. Scrolls.
3. **Record**: whatever is open from that skill. By default its XP history; a lift's record when a lift is tapped. Scrolls. Deeper pages push inside this column only.

The proposal fits inside the agreed frame (left stone rail, page title and four resources in the top strip, one large page). Nothing found here suggests that frame is wrong.

### A2. Layout by size

Page sizes are the frame's. Outer padding 16 (14 on the narrow ones), gap between columns 16 (14). Tile gap stays 6.

| Size | Page | Arrangement | Widths |
|---|---|---|---|
| 13" landscape | 1270x960 | three columns | grid 430, skill 392, record 384 |
| 11" landscape | 1100x760 | three columns | grid 356, skill 346, record 334 |
| mini landscape (about 1040x690) | | three columns | grid 320, skill 340, record 320 |
| 13" portrait | 930x1300 | grid across the top, two columns below | grid 898 wide by 372 tall; columns 441 each, 888 tall |
| 11" portrait | 730x1130 | same | grid 702 by 348; columns 343 each, 742 tall |
| mini portrait | 640x1060 | same | grid 612 by 336; columns 298 each, 684 tall |
| Short and middling window (width under 1000, height under 900) | | grid 3x5 at left, one column at right | grid 300 to 340, the rest to the skill page; a record opens over the skill column with Back |
| Narrowest iPad window (about 700 wide, page about 600) | | as mini portrait if tall; if short, as the row above | |
| Under 700 window | | the iPhone shell, unchanged | |

Rule for the builder, on the **page** size and not the device: 

- width >= 1000: three columns
- width >= 600 and height >= 900: grid on top, two columns below
- otherwise: grid at left (3x5), one column at right

298 pt is safe for the phone's own views: they already fit 293 pt inside the padding on the smallest iPhone, and 320 pt on an iPhone 17 Pro. This only holds if the columns drop the phone pages' own 14 pt side padding (`PhoneSkillDetailScreen.swift:77`, `:550`).

### A3. The grid block, 3x5 and 5x3

15 tiles divide evenly both ways. The order never changes: Chest, Back, Shoulders, Biceps, Triceps, Forearms, Quads, Hamstrings, Glutes, Calves, Core, Endurance, Conditioning, Flexibility, Prayer. **No group headings.** In landscape it reads as three across, exactly as on iPhone. In portrait it reads as five across, three down.

| Size | Tile (w x h) | Icon box | Name | Level |
|---|---|---|---|---|
| iPhone 17 Pro today | about 112x83 | 58x57 | 16 | 20 |
| 13" landscape, 3x5 | 139x168 | 80 | 20 | 24 |
| 11" landscape, 3x5 | 114x128 | 64 | 16 | 20 |
| mini landscape, 3x5 | 102x114 | 58 | 16 | 20 |
| 13" portrait, 5x3 | 174x96 | 64 | 18 | 24 |
| 11" portrait, 5x3 | 135x88 | 58 | 16 | 20 |
| mini portrait, 5x3 | 117x84 | 58 | 16 | 20 |

Measured widths in the game font: "Conditioning", the longest name, is 71 pt at 16, 80 at 18, 89 at 20. It fits on one line at every size above.

How the icon and level fit side by side: the tile loses 10 pt to its own padding, the level box is 40 wide at 20 pt and needs about 48 at 24 pt. So 80 + 48 = 128 just fits the 129 pt inside a 139 pt tile, and 64 + 40 = 104 just fits the 104 pt inside a 114 pt tile. A narrower grid column than given above needs a smaller icon. The mini landscape tile (102 wide) is the width the smallest iPhone already has. On the 88 and 84 pt tall tiles a 64 pt icon would rise into the line of the name and touch "Conditioning"; keep 58 there.

Tile heights are computed, not fixed: (column height - 72 - 24) / 5 in landscape. 72 is today's constant for the two lines and their gaps (`PhoneSkillGridScreen.swift:16`).

### A4. Selection

- **Nothing chosen yet:** open on the skill last viewed since launch, else Chest (first tile). The page is never half empty.
- **Selected tile:** the existing bronze outline, 1.5 pt, colour (0.77, 0.68, 0.41), the same line the shell draws round its selected tab. Fill of the tile unchanged. No tick, no label.
- **Selected row** in the skill column (a lift, or "XP HISTORY"): same bronze outline. Exactly one row is selected on a lifting skill.
- **Default record:** XP history. The skill page already loads that data on opening (`PhoneSkillDetailScreen.swift:93-96`), so it costs no extra request.
- Choosing another skill resets the record column to XP history and its scroll to the top. Choosing the same skill again does nothing.
- Leaving the tab and coming back keeps the selection. The iPhone deliberately returns to the grid instead (`PhoneRootScreen.swift:1060-1063`); on iPad the grid is always there, so that reset has no purpose.

### A5. Which phone screens disappear as separate screens

| iPhone | iPad |
|---|---|
| Skill page pushed over the grid | column 2 |
| XP history pushed over the skill page (11 lifting skills) | column 3, open by default |
| XP history inline under the skill page (Endurance, Conditioning, Flexibility, Prayer) | column 3, same as the rest; no longer inline |
| Lift record pushed | column 3, replaces XP history until another row is chosen |
| Set XP, workout, mindful award, exercise, sets | pushed inside column 3 with the existing "Back" row |
| Power level card | same card, anchored under the button that opened it |

In the one-column arrangements, column 3's content opens over column 2 with "Back", and the inline history on the four other skills stays inline as on iPhone.

### A6. Connection, loading and error for the page as a whole

- **Not connected:** the grid stays (level 1 tiles, as on iPhone). Columns 2 and 3 become **one** panel with the existing connect prompt: padlock, "NOT CONNECTED", button "CONNECT". Do not show "Training history unavailable", "LIFTS UNAVAILABLE" and "HISTORY UNAVAILABLE" side by side with two "TRY AGAIN" buttons. The prompt is no longer drawn above the grid.
- **Loading, first time for a skill:** hero and the three standing boxes come from the grid's data and are instant. The chart, lifts and history each show their own loading words in place.
- **Failed:** each block keeps its own message and its own "TRY AGAIN", in place, as today.
- **Pull to refresh** works in every column and refreshes the same things it does today. Cmd-R does the same.

### A7. Pointer and keyboard (small, useful, nothing more)

- Hover: tiles, lift rows and history rows brighten slightly (`.hoverEffect(.highlight)`), only where a click does something. A history row that opens nothing must not react.
- Hover on the chart shows that week's figure, the same as a tap does now.
- Arrow keys move the selected tile (left, right, up, down through the visible grid); Return is not needed because selection is immediate. Load the skill's data only once the selection rests (about 250 ms), see problem G2.
- Cmd-R refreshes. Cmd-[ goes back inside column 3.
- No drag and drop and no context menu here: there is nothing to move and no hidden action to reveal.

### A8. Size of the work

| Piece | Size |
|---|---|
| The page itself: arrangement, selection, route, keeping place across 700 pt | L |
| Grid at new shapes | M |
| Power level card | S |
| Skill page as a column | L (counted with the page: models have to be lifted) |
| XP history as a column | M |
| Set XP | S |
| Lift record | S |
| Mindful award | S |
| Workout page and its children, opened from here | S here, its own layout belongs to the Log family |
| New best pieces | none |
| DEBUG fixture that fills history, chart, boosts and decay | M |

---

## B. Decisions that already bind this family

- **No redesign of the grid.** Ollie rejected "group headings, reordered tiles and extra scrolling" before PR #110 (`docs/lessons-learned.md:85-94`, 19 Sep 2026). "Do not turn internal roles into visible sections without an explicit presentation request."
- "Total level" stays with the Skills grid; a scan test checks it.
- **One row per lift, not per piece of equipment** (`docs/product/2026-09-27-lift-grouping.md`). Equipment marks (BB, DB, CB and so on) were dropped by Ollie on 28 Sep 2026 "as adding nothing". Do not bring them back because there is room.
- **Never-tried lifts and the filter bar were dropped** (Ollie, 28 Sep 2026): Hevy is where new exercises are found. Do not bring them back.
- **XP adjustments wait in a closed fold** after the history (Ollie, 10 Oct 2026; comment at `PhoneSkillDetailScreen.swift:739`). This fold is a decision, not a lack of room. Keep it closed on iPad.
- **Icons 16% larger, each clear of its progress bar** (Ollie, 10 Oct 2026; `PhoneSkillGridScreen.swift:86-93`). Keep the clearance at every tile size.
- **Every skill icon has the same drawn area** (`SkillIcon.swift:18-24`). Keep the scale table.
- **The twelve weeks are a line graph, not bars.** The level reads current over base. (`docs/superpowers/specs/2026-10-05-sh-skill-page-history.md`.) That file's header still says "Not built"; the feature is built.
- **The page reports; it never tells the player what to train**, and "nothing pauses atrophy" except the Settings pause. No new hint, suggestion or advice on the iPad page, however much room there is.
- XP history behind a row on lifting skills came from a plan and was marked as an assumption (D9, `docs/superpowers/plans/2026-09-27-sh-skill-records.md:40`), because the lifts list took its place on a phone. It is not recorded as Ollie's own ruling, so showing both on iPad does not contradict one.
- No accessibility work. Keep every `.accessibilityIdentifier`.

---

## C. Screens

### Screen 1. Skills (the grid)

**View:** `PhoneSkillGridScreen`, `Apps/iOS/PhoneSkillGridScreen.swift:4`; tile `PhoneSkillTile` `:81`. Hosted in its own `NavigationStack` at `Apps/iOS/PhoneRootScreen.swift:1209-1223`, with an identity made of the connection version and `skillsPresentationID`.

**Reached by:** the Skills tab; the "View levels" and "View skill" outcome actions (`PhoneRootScreen.swift:1103`); the home-screen Skills widget. The shell draws the title "SKILLS".

**Shows, top to bottom**

1. Only when not connected: `PhoneConnectPrompt` (`Apps/iOS/PhoneConnectPrompt.swift:7`): 64 pt padlock, "NOT CONNECTED", button "CONNECT" (opens Settings at Connection).
2. One row, 32 tall: active pet badge, 28 pt, only if a pet is chosen; then a full-width button "Power level N", 22 pt yellow (`phone.skills.fitness`), which opens the Power level card.
3. Grid, three columns, 6 pt gaps, 15 tiles (`phone.skills.grid`, each `phone.skills.<skill>`).
4. "Total level: N", 16 pt yellow, on a black 24% strip with a hairline above (`phone.skills.total-level`).

**Tile:** name, top right, 16 pt yellow; skill icon, bottom left, raised above the bar; current level over base level with a cream slash, 20 pt, right; 2 pt progress line along the bottom, green, red when decaying, no track; 12 pt pet glyph at bottom right if that skill's pet is owned; red down arrow at top left when decay starts within a day (`decayWarning`, marker id `phone.skills.<skill>.decay-marker`). Cell: olive at 30%, 6 pt corners, muted 50% stroke. **There is no selected look today.**

**Other states:** no loading indicator, no "last updated", no error words apart from the connect prompt; a failed refresh keeps the last numbers silently. Pull to refresh.

**iPhone-shaped**

- `columnCount = 3`: `PhoneSkillGridScreen.swift:13`
- height formula, minimum 64, 72 pt of fixed furniture: `:15-16`
- tile opens by push (`NavigationLink`): `:33`
- icon capped at 60 high and fixed 58 wide: `:108-110`
- level box fixed 40x38: `:127-128`
- name fixed at 16: `:84`
- 68 pt bottom margin for the floating resources, from the shell: `Apps/iOS/WorldMap/PhoneShellOverlay.swift:217`

**iPad, landscape:** column 1. "Power level N" on top, 3x5 tiles filling the height, "Total level: N" at the bottom. No scrolling at any landscape size. Tap selects and fills column 2; nothing is pushed.

**iPad, portrait:** the same block across the full width, 5x3. "Power level N" at the top left with the pet badge, "Total level: N" on the strip under the tiles. Always visible; the two columns below scroll.

**The pet badge** stays beside "Power level N" in both.

**Change, M**

- Pull the block out of the `ScrollView` into a `SkillGridBlock(columns:rows:size:selection:onSelect:)` used by both shells, or give the screen `columns` and an optional `selection` binding. The phone passes 3 and nil and keeps its links.
- Give `PhoneSkillTile.Layout` a size class: icon box, name size, level size and level box from the tile's size. Keep the phone's numbers byte-for-byte at heights 70, 83 and 95; a test pins them.
- Add an `isSelected` outline to the tile.
- `phone.skills.grid` and every tile identifier unchanged. Iron rule: no `phone.skills.group.*`.
- Reusable as is: `StackedLevel`, `SkillProgressBar`, `SkillIcon`, `PhonePanelCell`, `PhoneActivePetBadge`, `PhoneConnectPrompt`, `PixelIcon`.

**Launch:** `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-demo-skills` (sample levels: Chest 62, Back 64 with a pet, Conditioning decaying). Level 1: `--ironroad-ui-smoke --ironroad-demo-skills`.

---

### Screen 2. Power level guide (floating card)

**View:** `PhoneFitnessGuide`, `Apps/iOS/PhoneFitnessGuide.swift:27`; placed by `PhoneRootScreen.swift:418-443` with `FloatingResourcePosition.guideFrame` (`ShellChrome.swift:68`).

**Reached by:** "Power level N" on Skills, Power level in the floating resources, and the same button on other tabs. A tap outside closes it (`phone.fitness.dismiss`); so does changing tab.

**Shows:** weapon art; "NEXT POWER LEVEL" ("POWER LEVEL" at the top); "N → N+1"; divider; "Suggested routes · choose any one"; up to three routes (25 pt skill icon, name, "1,234 XP", "+2 levels"); button "All routes & how it works" (opens the Wiki). Other wordings: "You have reached the highest Power level." and "Train several skills together to reach your next Power level."

**iPhone-shaped:** fixed 264 wide (`PhoneFitnessGuide.swift:71`); positioned against the phone's well in the `phone.shell` coordinate space.

**iPad:** the same card, anchored under whichever button opened it: "Power level N" on the grid, or Power level in the top strip. Width 300 so the longest route is on one line; it never becomes a sheet or a full page. Tapping a route could select that skill's tile on this page, but it does nothing today, so leave it.

**Change, S:** give the strip's Power level an anchor; place in the iPad page's coordinate space; `width` as a parameter. The view is reusable.

**Launch:** the grid's arguments, then tap "Power level N".

---

### Screen 3. Skill page

**View:** `PhoneSkillDetailScreen`, `Apps/iOS/PhoneSkillDetailScreen.swift:10`. Id `phone.skill.<skill>.detail`.

**Reached by:** tapping a tile.

**Shows, top to bottom**

1. "Back" row (drawn by the shell).
2. **Hero** (`:157`): 44 pt icon in a 56 pt stone tile; skill name in capitals, 24 pt; "CURRENT LEVEL" ("MASTERED" at the cap); level over base, 28 pt, red when below the peak; 6 pt progress bar with a track; "1,234 XP to level 63".
3. **Three boxes** (`PhoneSkillStandingRow`, `Apps/iOS/PhoneSkillTrainingHistory.swift:5`), each label, value, caption:
   - "PEAK": the level; "At peak", "1 level below", "N levels below"; unknown is "—", "Not available"
   - "DECAY": "Safe" with "N days until decay" or "No training yet"; "Decaying" with "N XP lost" or "XP lost unavailable"; "Paused" with "In Settings"; unknown "—", "Not available"
   - "MEMORY": "Active", "Double XP to peak"; "None", "Nothing lost"; unknown "—", "Not available"
4. **Chart card** (`PhoneSkillTrainingHistory`, same file `:40`): "LAST 12 WEEKS" and "TRAINING XP"; the selected week, "Week of 21 Dec", and its figure, "1,320 XP"; a gold line, 112 tall, twelve points each with an invisible button; captions such as "5 Oct" on the left and "This week" on the right. Without data: "Training history unavailable".
5. **Lifting skills (11):** lifts card, then a row "XP HISTORY" with a chevron (`phone.skill.<skill>.xp-ledger`).
   **Endurance, Conditioning, Flexibility, Prayer:** the XP history rows themselves (screen 4) with no hero.
6. **Boosts**, only if there are any: "ACTIVE BOOSTS & BUFFS", "N ACTIVE"; rows with a 42x38 initials tile, title, detail, and "KIND  ·  ENDS 3 Jan, 14:00". Known sources: worn equipment, "Lifting outfit", "Neglect bonus" ("+N% Chest XP until it is within N levels of your lifting average").

**Lifts card** (`PhoneSkillLiftsSection`, `Apps/iOS/PhoneSkillLiftsSection.swift:11`; row `PhoneLiftRowContent` `:158`): "YOUR CHEST LIFTS" and "6 LIFTS"; possibly "Still counting your older Hevy history." or "Older Hevy history couldn't be read yet; counts may be low."; rows, most-done first: 46 pt picture (dashed box if none), name 15 bold, "best 112.5 kg" or "Best: bodyweight" at 10 pt, count 20 pt over "TIMES" at 8 pt. Empty: "Nothing logged here yet." Loading: "Reading your lifts…" Error: "LIFTS UNAVAILABLE", "Your lifts couldn't be loaded. Try again shortly.", "TRY AGAIN".

**Written but never seen:** the boosts panel's loading, error and empty wordings ("CHECKING ACTIVE EFFECTS...", "BOOST STATUS UNAVAILABLE", "NO ACTIVE EFFECTS", "Base XP rates apply. Active boosts appear here.") cannot appear, because the panel is only drawn when there is a boost (`:74`). Do not design them.

**iPhone-shaped**

- one stack, capped 560 with 14 pt sides: `PhoneSkillDetailScreen.swift:57-78`
- pushes for XP history `:125` and lifts `PhoneSkillLiftsSection.swift:77`
- chart fixed 112 tall `PhoneSkillTrainingHistory.swift:129`; its no-data text 110 `:79`
- labels at 8 to 11 pt system font: `PhoneSkillLiftsSection.swift:22, 69, 96, 105, 185, 192, 205`
- all four data models created from the first skill it is given: `PhoneSkillDetailScreen.swift:17-19, 31-50`

**iPad, landscape:** column 2, 340 to 392 wide, scrolls. Order as today: hero, three boxes, chart, lifts, "XP HISTORY", boosts. Hero icon at 64 in an 80 tile; chart 180 tall; lift pictures at 64 (or 32), never 46. "XP HISTORY" keeps its row and shows the bronze outline while column 3 holds the history. Tapping a lift moves the outline to it and swaps column 3. On the four non-lifting skills this column is hero, boxes, chart and boosts only.

Move the boosts block up to directly under the three boxes only if a designer needs it for balance; the order on iPhone is last.

**iPad, portrait:** left column under the grid, same content and rules, 298 to 441 wide.

**Text:** 8 to 11 pt captions come up to the house sizes already used elsewhere in the family (12 to 15). That is restoring legibility at arm's length, not scaling the page.

**Change, L**

- Split the body into `SkillPageContent(snapshot:ledger:lifts:decayPause:selection:onOpen:)` with no scroll view, no cap and no navigation. The phone screen wraps it in what it has now.
- Lift the three models out into a per-skill cache (section D).
- Replace the two `NavigationLink`s by `onOpen(route)`; the phone's `onOpen` pushes.
- `PhoneSkillLiftsSection` gains `selectedKey` and `onSelect`.
- Reusable as is: hero, `PhoneSkillStandingRow`, `PhoneLiftRowContent`, boost rows. Chart needs a height parameter and a loading state.

**Launch:** the grid's arguments, then tap a tile (hero and boxes are filled; chart and lifts say unavailable). One lift, no shell round it: `--ironroad-diaries-review-lifts --ironroad-selected-art 062AB91A --ironroad-selected-art-surface skill` (Calves; also `0E4523F4` Forearms, `91237BDD` Calves). Nothing fills the chart or boosts.

---

### Screen 4. XP history

**View:** `PhoneSkillXPLedgerScreen` (private), `Apps/iOS/PhoneSkillDetailScreen.swift:535`; rows `PhoneSkillLedgerEntryRow` `:759`; fold `SkillLedgerAdjustmentFold` `:741`; message panel `:1595`.

**Reached by:** "XP HISTORY" on a lifting skill; inline on the other four.

**Shows**

1. **Hero** (`:566`), pushed version only: 62 pt icon, "CHEST XP HISTORY", "TRAINING HISTORY", total figure over "TOTAL XP".
2. "TRAINING HISTORY" and "NEWEST FIRST".
3. **Rows.** Marker 42 pt (exercise picture, dumbbell, "XP", arrow, skill icon or heart). Headline 18 pt: the exercise, or "Energy check", "Decay", "Granted XP", "Recorded activity", "Mindful session", "Mobility session", "Health workout", "Workout XP". Under it "LEG DAY | 3 OCT 2026", with the time added when the row opens nothing. Right: "+1,234", 23 pt, over "CHEST XP". Second line: a kind ("EARNED", "GRANTED", "DECAY", "ADJUSTED", "BONUS"), a detail ("5 CONTRIBUTING SETS", "Level kept", "Energy verified", "Original result · removed", "Original bonus XP", "Saved balance change", "After the grace period ended", "Explicit award, not tied to an exercise", "Recorded in Apple Health", "Exercise detail wasn't recorded", "No exercise detail"), and at the right "VIEW SETS" or "VIEW DETAILS" with a chevron, "EXPLICIT AWARD" or "SUMMARY ONLY".
4. Fold "XP ADJUSTMENTS", closed, if there are any.
5. Button "LOAD OLDER HISTORY" ("LOADING…"), or the panel "OLDER ENTRIES REMAIN", "Older XP remains included in your total balance."

**A row opens:** Set XP (screen 5) if its sets are known (`:649`); otherwise the workout (screen 8) (`:671`); a mindful award (screen 7) (`:690`, `:1985`); otherwise nothing. There is no screen in the phone app called a workout trace; these three are what the ledger leads to.

**States**

- "LOADING TRAINING...", "Loading each saved Chest XP contribution."
- "SAVED TRAINING" with the error and "TRY AGAIN", above the rows it already had
- "NO ITEMISED HISTORY", "The balance is real, but no individual exercise rows are available for this skill."
- "NO XP ENTRIES YET", "Complete a scored workout that trains Chest and its exercise XP will appear here."
- "HISTORY UNAVAILABLE" with the error and "TRY AGAIN"
- errors: "Your training history isn't available yet. Check Settings." (not connected); "Older history could not be loaded. Try again."; the shared server messages

**iPhone-shaped:** capped 560 (`:549`); two-line rows; everything pushes; the inline version sits in a stack that builds every row at once (`:58`, `:71`).

**iPad, landscape and portrait:** column 3, open by default, scrolls on its own. The hero stays, so the column says what it is: at 384 pt "CONDITIONING XP HISTORY" (209 pt wide at 22) fits beside the 64 pt icon and the total on one or two lines, as on iPhone. "TRAINING HISTORY" / "NEWEST FIRST" stays pinned at the top while rows scroll. Rows keep their two lines; there is no gain in one long line at these widths. Rows that open something push inside the column, with "Back".

**Change, M**

- Take the screen and its content out of `private`. Keep the row struct in `PhoneSkillDetailScreen.swift`: a scan test looks for it there.
- One lazy stack in both versions.
- Destinations through the route (section D), not inline `NavigationLink` closures, so a window crossing 700 pt can rebuild the same place.
- `dismiss()` cannot close a column: `:1094` and the shell Back row need an explicit close action.

**Launch:** none fills it. `--ironroad-ui-smoke --ironroad-demo-set-ledger` opens screen 5 directly, not this list.

---

### Screen 5. Set XP

**View:** `PhoneSkillSetLedgerScreen` (private), `Apps/iOS/PhoneSkillDetailScreen.swift:1039`; set row `:1438`; model `:1347`.

**Reached by:** a history row marked "VIEW SETS".

**Shows**

1. Hero: 66 pt picture in a 78 pt frame; "EXERCISE 3"; title 21 pt; workout title; date such as "WED 2 SEP 2026" with the time; "+141" over "BICEPS XP".
2. "SET KEY" with coloured dots: "SKILL XP", "SCORED · 0 XP", "UNSCORED".
3. "SET-BY-SET XP" and "6 RECORDED SETS".
4. Rows: number box 42 pt; "12 kg  ×  15 reps" (or reps, metres, time, "No recorded metrics"); "WARMUP", "DROP SET", "NORMAL"; "+32" over "BICEPS XP", or "—"; then "CONTRIBUTED XP", "NO BICEPS XP" or "NOT SCORED"; "RPE 7.5"; the server's reason if unscored.
5. Footer: "TOTAL BICEPS XP", "CHECKED AGAINST HISTORY" with a seal, "+141".

**States:** "READING THE SETS...", "Loading the saved set-by-set XP history."; "SHOWING LAST LOADED SETS"; "NO SET DETAIL", "No recorded sets were found for this exercise."; "SET HISTORY UNAVAILABLE"; "Connection settings changed. Reopen the history from the refreshed account."; plus the resolver's own messages. Retry "TRY AGAIN".

**iPhone-shaped:** capped 560 (`:1079`); `dismiss()` when the connection changes (`:1094`). Set rows already choose a one-line form when there is width (`ViewThatFits`).

**iPad:** pushed in column 3 with "Back" to the history. Same order. The set rows take their one-line form by themselves where it fits. Picture at 64. Column 2 stays put, so the player can still see the lift among the others.

**Change, S:** not private; explicit close action; keyed to the entry's id so another row cannot show the last row's sets.

**Launch:** `--ironroad-ui-smoke --ironroad-demo-set-ledger` (Cable Curl, 6 sets, a debug banner on top).

---

### Screen 6. Lift record

**View:** `PhoneLiftRecordScreen`, `Apps/iOS/PhoneLiftRecordScreen.swift:11`.

**Reached by:** a lift row on the skill page (`PhoneSkillLiftsSection.swift:78`) and Log, Lifts (`PhoneAdventureLogScreen.swift:157`).

**Shows**

1. Hero: 48 pt picture in a 56 pt box; name 22 pt; "CHEST · SINCE 14 JAN 2021", or only the skill.
2. "LIFETIME COUNT": three columns "TIMES", "SETS", "REPS", 24 pt; "Next: your 1,000th Bench Press" (or "…rep") with "488 to go" and a gold bar.
3. Two tiles: "BEST E1RM", "112.5 kg" or "Best: bodyweight", "Estimated from working sets"; "LIFETIME VOLUME", "12.5 t", "Weight × reps, every working set".
4. "Counts towards" with diary rows (icon, "Diary · Hard", task): **only when opened from the Log**.
5. "MILESTONES": "500th Bench Press" with its date, if any.
6. "HISTORY": per workout "14 Sep 2026" and "12.5 kg × 10  ·  …" ("+10 kg" added, "−20 kg" assisted, "12 reps", "1 set"); a new best adds the rosette and "New best · 110 → 116.7 kg estimated 1RM".

**States:** "Reading your history…"; "Your history couldn't be loaded. Try again shortly." with "TRY AGAIN".

**iPhone-shaped:** capped 560 (`:52`); 9 to 11 pt labels (`:106, 119, 174, 218, 264, 274, 282, 302, 310, 328, 336, 359`); connection read from the environment (`:19`); history loaded once per connection, not per lift (`:20, :67`).

**iPad:** column 3, replacing XP history while its lift is outlined in column 2. Same order, one column: at 298 to 441 pt a side-by-side split would cramp it. Tapping another lift swaps it in place and scrolls to the top. No "Back" when it was opened as the column's first page; the way back to XP history is its row in column 2. In the one-column arrangements it opens over the skill page with "Back".

In the Log family's page the same view has more room; there "LIFETIME COUNT", the tiles and "MILESTONES" can sit beside "HISTORY" above about 700 pt.

**Change, S:** `.task(id:)` must include the lift key, or give the view an identity from the key; a `showsBack` flag; the picture at 64.

**Launch:** `--ironroad-ui-smoke --ironroad-lift-history-review` (Drag Curl, two workouts). With "Counts towards": `--ironroad-ui-smoke --ironroad-diaries-review-lifts` and the environment variable `IRONROAD_LIFTS_REVIEW_PUSH_KEY=bench press` (its history says it couldn't be loaded).

---

### Screen 7. Mindful session award

**View:** `PhoneMindfulAwardDetailScreen`, `Apps/iOS/PhoneMindfulAwardDetailScreen.swift:24`; row link `PhoneSkillDetailScreen.swift:1985`.

**Reached by:** a "Mindful session" row in Prayer's history.

**Shows**

1. "AWARD RECEIPT": Prayer XP awarded, Occurred, Award ID; note "This is the XP recorded by Ironroad. The original session duration can differ from credited time because of overlaps, sleep and daily limits."
2. "ORIGINAL HEALTH RECORD": Source app, Source bundle, Started, Ended, Duration, Health sample ID, Device, and a note.

**States in place of the second panel:** "Reading the original Health record…"; "Mindful minutes are disabled. Enable them in Settings to inspect the original Health record."; "This older award has no exact Health record link on this iPhone. Your saved award receipt is shown above."; and others. After a connection change: "The connection changed. Return to training history to open an award from the current account."

**iPhone-shaped:** capped 560 (`:83`); says "this iPhone" at `:11`, `:13`, `:19`, `:156`.

**iPad:** pushed in column 3 with "Back". Two panels stacked. The long identifiers wrap; let them be selected with the pointer. An iPad has its own Health data, which may not hold a session recorded through the phone, so the "no exact Health record" message will be the common one there, and it must not say "this iPhone".

**Change, S:** device name in four strings (a wording fix that makes them true, not a rewrite).

**Launch:** `--ironroad-mindful-detail-proof`, then tap the row (Health is off).

---

### Screen 8. Workout page, opened from a history row

**View:** `PhoneWorkoutDetailScreen`, `Apps/iOS/PhoneAdventureLogScreen.swift:539`. **Owned by the Log family**; only what matters here is noted.

**Reached from Skills by:** a history row marked "VIEW DETAILS" (`PhoneSkillDetailScreen.swift:671-693`), which passes only an id, a title and an end time, so the page is empty until it has loaded.

**Shows:** hero "WORKOUT"; new bests; "XP GAINED" / "TAP A SKILL" tiles; "EXERCISES" / "N RECORDED". It pushes `PhoneExerciseDetailScreen` (`:1201`: "EXERCISE N", "XP GAINED" / "SKILL SPLIT", "SETS" / "TAP FOR XP SOURCE"), `PhoneWorkoutSkillSourcesScreen` (`:1299`: "XP SOURCES" / "LARGEST FIRST") and `PhoneSetDetailScreen` (`:1503`). Failed: "WORKOUT UNAVAILABLE", "Open this workout again from your current Log."

**iPhone-shaped:** capped 700 (`:613`); keeps the opened summary in its own state (`:543`), so a second workout in the same place shows the first.

**iPad, here:** pushed in column 3 at that column's width, unchanged, with "Back". Not a jump to the Log tab: that would lose the player's place. The full two-pane workout layout belongs to the Log page.

**Change, S here:** route value plus an identity from the workout id.

**Launch:** `--ironroad-ui-smoke --ironroad-demo-activity-receipts`, open Adventure Log, tap "Full body". Add `--ironroad-skill-sources-review` for the bonus lines, or `--ironroad-new-best-review` for a new best on Deadlift.

---

### Screen 9. New best pieces

**Views** in `Apps/iOS/PhoneNewBestRosette.swift`: rosette `:14` (24, 32 or 20 pt), one-line sentence `:43`, workout block `PhoneWorkoutNewBests` `:59`, card `:94`, one-off sheen `:162`. Used on the workout page, set and exercise rows, and lift record. Not a screen of their own.

**Shows:** heading "NEW BEST" or "3 NEW BESTS" with "TAP A LIFT" (past three, "ESTIMATED ONE-REP MAX"); card: lift name or "NEW BEST", "+6.7 kg", the set, "Estimated one-rep max 110 kg → 116.7 kg".

**iPad:** unchanged. In a workout pane over about 700 wide the cards can go two across; in column 3 they stay one across. The rosette is a 1254 px painting drawn at 20 to 32 pt, so it is not pixel art and has no whole-number size; leave it.

**Change:** none.

**Launch:** `--ironroad-ui-smoke --ironroad-demo-activity-receipts --ironroad-new-best-review`, open Adventure Log, tap "Full body".

---

## D. State and routing to build

One owner held **above** the switch between the iPhone shell and the iPad shell, for the run of the app:

```swift
@MainActor final class SkillsPageState: ObservableObject {
    @Published var skill: Skill?            // nil on the phone's grid
    @Published var record: SkillsRecord?    // nil = XP history (iPad) or the skill page itself (phone)
    @Published var path: [SkillsRoute]      // pushes above the record
}
enum SkillsRecord: Hashable { case xpHistory, lift(key: String) }
enum SkillsRoute: Hashable { case sets(entryID: String), workout(id: String, entryID: String), mindful(entryID: String) }
```

(Names are suggestions.) Notes:

- Destinations today are built inside `NavigationLink { }` closures with whole values. Routes hold ids, and the screen looks the entry up in the skill's loaded history. If it is not there any more, fall back to the history.
- Growing past 700: grid only becomes the default selection; skill page becomes column 2; a pushed history or lift becomes column 3; a page above that stays pushed in column 3. Shrinking does the reverse: the deepest open page is on top, with Back leading through the skill page to the grid. If the player never chose anything on iPad, shrinking shows the grid, not Chest's page.
- The phone resets the Skills stack when the tab is reopened (`PhoneRootScreen.swift:1060-1063`, tested). Keep that on the phone only.
- A connection change must still clear everything (`:1223`): reset `path` and `record`, keep `skill`.
- "View skill" from an outcome only opens the tab today. It carries no skill to select, so on iPad it opens the tab on the last selection. Selecting the named skill would be a new behaviour; not proposed.

**Models.** `PhoneSkillLedgerViewModel` (`PhoneSkillDetailScreen.swift:249`) and `PhoneSkillLiftsViewModel` (`PhoneSkillLiftsSection.swift:237`) are per skill; `PhoneDecayPauseStore` is not and should exist once. Keep a small dictionary of the first two by skill in the page's owner, dropped on a connection change. Going back to a skill then shows its rows at once and refreshes quietly behind them.

**Refresh.** Opening a skill page today also refreshes all workout progress (`:97-102`). On iPad do that when the tab opens and when the app becomes active, not on each tile. On selecting a tile: load that skill's history and lifts if not yet loaded, after the selection has rested about 250 ms.

**Deep pages.** `PhonePanelNavigation` (`Apps/iOS/WorldMap/PhoneShellNavigationDepth.swift:61-80`) draws Back and calls `dismiss()`. Inside column 3's own `NavigationStack` that works for pushed pages. The column's first page must not ask for a depth above root, or it will draw a Back that does nothing.

---

## E. Tests that pin this code

- `HomeHeadlineTests`: the text `Total level: \(viewModel.totalLevel)` must be in `PhoneSkillGridScreen.swift`.
- `LedgerRowLineLimitScanTests`: `struct PhoneSkillLedgerEntryRow` must be in `PhoneSkillDetailScreen.swift`, every `Text` in it line-limited.
- `LiftIconScanTests`: `InterfacePixelArt.lift` must be used there.
- `ListLinkIndicatorScanTests`: every `NavigationLink` in `Apps/iOS` needs `.phoneLinkIndicatorHidden()`.
- `RoutineTitleCaseScanTests` (`:53`, `:57`), `XPFormatScanTests`: XP through the shared formatter.
- `typography-allowlist.txt`: every system-font line is listed. A new one fails; a removed one must be taken off the list. Raising the small captions touches this file.
- `SkillIconScaleTests`: the icon scale table.
- `AppsTests/iOS/PhoneSkillTileLayoutTests`: tile layout at heights 70, 83 and 95.
- `AppsTests/iOS/PhoneWorkoutPresentationTests` (`:319`, `:353`, `:639`), `PhoneWorkoutSyncPresentationTests:86`, `PhoneOutcomePresentationTests:47`, `PhonePersonalBestPresentationTests:330`, `PhoneWorkoutHistoryPolicyTests:57`: construct these views directly; keep the initialisers or add defaults.
- UI tests on iPhone: `IronroadUISmokeTests:131-135` (no `phone.skills.group.*`, Prayer reachable without scrolling, grid over 65% of the panel) and `:192-213`; `IronroadNativeReviewTests:372-378`, `:450-500`; `IronroadSkillHistoryAcceptanceTests`; `IronroadDecayWarningAcceptanceTests`; `testSkillsReturnsToOverviewWhenReopened`. Several assert the skill page is **not** there beside the grid, which is right on iPhone and wrong on iPad: iPad needs its own UI tests, not looser phone ones.

---

## F. Launch arguments

| To see | Arguments |
|---|---|
| Grid, sample levels | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-demo-skills` |
| Grid, lower levels | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-lamp-ritual-review --ironroad-demo-skills` |
| Grid, level 1, not connected | `--ironroad-ui-smoke --ironroad-demo-skills` (the connect prompt appears only after a refresh has failed) |
| Power level card | grid, then tap "Power level N" |
| Skill page, hero and boxes | grid, then tap a tile |
| Skill page with one lift, no shell | `--ironroad-diaries-review-lifts --ironroad-selected-art 062AB91A --ironroad-selected-art-surface skill` |
| Lift record with history | `--ironroad-ui-smoke --ironroad-lift-history-review` |
| Lift record with "Counts towards" | `--ironroad-ui-smoke --ironroad-diaries-review-lifts`, environment `IRONROAD_LIFTS_REVIEW_PUSH_KEY=bench press` |
| Set XP | `--ironroad-ui-smoke --ironroad-demo-set-ledger` |
| Mindful award | `--ironroad-mindful-detail-proof`, then tap the row |
| Workout page | `--ironroad-ui-smoke --ironroad-demo-activity-receipts`, Adventure Log, "Full body" |
| Workout page, new best | add `--ironroad-new-best-review` |
| Workout page, bonus lines | add `--ironroad-skill-sources-review` |
| Filled XP history, filled chart, boosts, decay arrow, adjustments fold | **none** |

These were read from the code, not run. For the last row, build a DEBUG fixture: `PhoneSkillDetailScreen.init` already accepts `ledgerRequest`, `liftsRequest` and `decayPauseStore` (`PhoneSkillDetailScreen.swift:21-30`), and `DiarySamples.reviewLifts(now:)` supplies believable lifts. Without it the iPad page cannot be photographed with its columns filled, which is the whole point of it.

---

## G. Problems

1. **Old skill under a new name.** `PhoneSkillDetailScreen.swift:31-50` builds its models once, from the first skill. Swap the skill in a column and the hero changes while the history and lifts stay on the old skill. Same trap at `PhoneLiftRecordScreen.swift:20, 67`, `PhoneSkillDetailScreen.swift:1046` and `PhoneAdventureLogScreen.swift:543`. Fix with an identity per skill, lift, entry and workout, or with the cache in section D.
2. **A full refresh on every tile.** `PhoneSkillDetailScreen.swift:97-102` refreshes all progress each time a skill page appears. Rare on a phone; on iPad every tap or arrow key would do it.
3. **The chart says "unavailable" while it is loading.** `PhoneSkillTrainingHistory.swift:76-79` has no loading state, so the words would flash on every tile. Hold the card's shape and say nothing until the read has finished.
4. **`dismiss()` does nothing in a column.** `PhoneShellNavigationDepth.swift:70`, `PhoneSkillDetailScreen.swift:1094`.
5. **The place is lost on returning to the tab.** `PhoneRootScreen.swift:1060-1063` and `:1223`. Right on iPhone, wrong on iPad and when resizing.
6. **Private views.** `PhoneSkillDetailScreen.swift:370, 535, 1039, 1595` cannot be used from a new iPad file, and scan tests hold some code in that file (section E).
7. **560 pt caps** leave a phone-shaped strip in a wide page: `PhoneSkillDetailScreen.swift:76, 549, 1079`, `PhoneLiftRecordScreen.swift:52`, `PhoneMindfulAwardDetailScreen.swift:83`.
8. **Art sizes.** Exercise pictures are true 64x64 pixel art. All 301 were measured: 221 files are 64 px, and the 80 files at 256 px are the same grid drawn in clean 4 px blocks. They are shown today at 42, 46, 48 and 66 pt, which gives uneven pixels. On iPad (2x) the even sizes are multiples of 32: **32, 64, 96 or 128 pt**. Skill icons are different: of the 15, only Flexibility sits on a 4 px block; the other 14 change colour at almost every pixel, so they have no large pixels to keep even, and the equal-area scale (`SkillIcon.swift:13`, 0.85 to 1.14) rules out an exact multiple anyway. For them pick the size by eye from the table in A3 and check on a device, since they are drawn with smoothing off (`SkillIcon.swift:10-11`).
9. **The same lift shows different things.** `PhoneSkillLiftsSection.swift:78` passes no diaries, so "Counts towards" appears from the Log but never from Skills. On iPad, where both are a tap away, it will be noticed. Leave as is or pass the diaries; the second changes the iPhone too.
10. **"This iPhone"** in `PhoneMindfulAwardDetailScreen.swift:11, 13, 19, 156` is untrue on iPad.
11. **68 pt of empty space** at the bottom of every scroll view, for the floating resources: `Apps/iOS/WorldMap/PhoneShellOverlay.swift:217`. Not needed when the resources are in the top strip.
12. **Slow long histories.** The inline history builds every row at once (`PhoneSkillDetailScreen.swift:58, 71`).
13. **Nothing fills the history, chart or boosts for a screenshot** (section F).
14. **Unused code**, safe to ignore: `PhoneSkillXPFact` `PhoneSkillDetailScreen.swift:1650` and `PhoneSkillLedgerRow` `:1680` are declared and never used; boost loading, error and empty states cannot be reached (`:74`).
15. **The app is iPhone only, portrait only:** `project.yml:101-102`.

---

## H. Questions for the owner

1. In portrait, the same 15 skills in the same order sit five across and three down, so the whole grid stays in view above the skill page. Is that all right, given that an earlier rearrangement of this page was turned down? (Landscape keeps three across. If the answer is no, portrait keeps 3x5 at the left with one column beside it.)
2. On a lifting skill the iPhone keeps XP history behind a row. On iPad it would be open beside the lifts from the start. Is that right, or should that column wait until a lift or "XP HISTORY" is tapped?
