# Challenges tab family: iPad notes

Read from `/Users/olliepage/Developer/ironroad` at `cb8044f44` (master). Paths below are relative to that folder. "Root" means `Apps/iOS/PhoneRootScreen.swift`.

How this was checked: by reading the code, the docs, the tests and the content database. Nothing was run on an iPad. Every iPad size here is arithmetic from the page sizes in the brief, so treat widths as starting points to check on a real build.

## Contents

1. Summary of the design
2. Facts that apply to every screen
3. Screen A: Challenges frame and the two-way switch
4. Screen B: Achievements (the diary list)
5. Screen C: A diary's page
6. Screen D: Task sheet
7. Screen E: Visitors board
8. Screen F: Visitor encounter (full screen) and arrival banner
9. Screen G: Diary reward chest (full screen)
10. Screen H: Open clue scroll (inside Inventory)
11. Screen I: Loading, not connected, switched off, failed
12. Next door: the diary celebration
13. State to lift, and what happens when the width changes
14. Problems, with file and line
15. Tests and scans a builder must satisfy
16. Real content for mock-ups
17. Launch arguments

---

## 1. Summary of the design

| Screen | iPhone today | iPad | Effort |
|---|---|---|---|
| A. Challenges frame | Full-width switch above one screen | Same switch, about 340 wide, fixed top-left of the page | S |
| B + C. Diary list and diary page | List, then a pushed page | List on the left, open diary on the right, always both. The diary opens as a two-column book when wide enough | M |
| D. Task sheet | Half-height sheet | Popover beside the task, about 400 wide | S |
| E. Visitors board | One scroll with a strip of the painting | Whole painting beside the notice in landscape, above it in portrait | M |
| F. Encounter | Full-screen cover, painting over words | Still full screen. Painting beside words in landscape, larger in portrait | M |
| G. Reward chest | Full-screen, chest 280 | Still full screen. Centred, chest up to 420 | S |
| H. Clue scroll | Dimmed card over the bag | Lies in Inventory's detail pane, or stays a centred card | S |
| I. States | One message | One centred message across the page, never two empty panes | S |

The proposed iPad frame (rail, top strip, one page) works for this family. It needs one addition: **the rail must carry the visitor marker on Challenges.** Today that is a 9 pt dot on the tab icon, shown while a visitor is on the road (Root:403, :1691-1696, identifier `phone.navigation.quests.visitor-dot`).

Nothing here needs new wording, new data or a new game feature.

---

## 2. Facts that apply to every screen

**How the tab is wired.** Root:1249-1275 builds `PhoneNoticeBoardScreen` for `ShellDestination.quests`. The tab reads "Challenges" ("CHALLENGES" compact) with the icon `NavQuests`. Its identifier is `phone.navigation.quests`.

**Destinations stay mounted.** The iPhone shell keeps visited screens alive in a ZStack (Root:1124), so scroll positions survive tab changes. The iPad shell must keep that.

**The floating resource island goes.** On iPhone it covers the foot of each page (44 pt high, `Apps/iOS/WorldMap/PhoneShellOverlay.swift:4-27`). On iPad the four resources sit in the top strip, so these pages can use their full height.

**Pixel art and iPad screens.** iPads draw 2 pixels per point; the iPhones the app was tuned for draw 3. `DiaryCrestView` is a 36-cell crest (`Apps/iOS/DiaryCelebrationPixelArt.swift:285-286`):

| Where | Scale in code | iPhone (3x) | iPad (2x) | Use on iPad |
|---|---|---|---|---|
| List row, `PhoneDiaryViews.swift:246-247` | 2/3 (24 pt) | 2 pixels a cell | 1.33, uneven | **1 (36 pt)** |
| Diary page header, `:388-390` | 4/3 (48 pt) | 4 pixels a cell | 2.67, uneven | **2 (72 pt)** |

**Paintings.** The road, its foreground and the two Roadwarden figures are 1024x1536 (2:3 portrait) in `Apps/iOS/RoadwardenAssets.xcassets`. At 2x they are pixel-for-pixel at 512x768 pt. Caskets are 1024 (open, lit) and 1254 (closed). Lamps are 1254. The paintings are smooth, not pixel art, so any size is allowed, but anything wider than 512 pt or taller than 768 pt is enlarged:

| Place | Size in points | Enlargement |
|---|---|---|
| Board, 11-inch landscape | about 445x670 | None |
| Board, 13-inch landscape | about 580x870 | 1.13 times |
| Encounter, 13-inch landscape | 688x1032 | 1.34 times |
| Portrait, filling a 1,032 pt window | 1032 wide | 2 times, visibly soft |

So **keep every painting to about 690 pt wide**, which is 1.35 times. No larger master was found in `design/` (the candidates there are also 1024x1536). Look at 1.35 times on a 13-inch screen before settling.

**Type.** Lists, sheets and visitors use the house bitmap face through `IronroadStyle.font(...)` and `gameFont(size:)`. The diary parchment and the reward chest use the system serif and body faces; those lines are allow-listed (section 15). Keep the sizes. Use the room for columns, not larger words.

**Colours used here.** Page `background` 0x141109; list tile `phoneTile` 0x4E4E4C; selected tile `phoneSelectedTile` 0x77502B; edge `phoneBronze` 0x8B6A35; parchment and pale text `cream` 0xF2E6C9; yellow `figure` 0xFFE93F; green `progress` 0x4CE887; orange `lagging` 0xE8A33D; empty bar 0x2A2620; dark ink `darkLabel` 0x241F16; quiet text `muted` 0xA89E7E; section label `header` 0x8F8468; gold `levelUp` 0xF2C94C; red `decay` 0xD8433B; card `phoneRail` 0x33291C; dark well 0x23201A. On parchment: done green 0x3F6B3A, done text 0x6E6048, secondary 0x5A4A30, struck red 0x8B1A10.

---

## 3. Screen A: Challenges frame and the two-way switch

**Player's name:** Challenges.
**View:** `PhoneNoticeBoardScreen`, `Apps/iOS/PhoneDiaryViews.swift:24-84`. The switch is `StoneTwoWaySwitch`, `Apps/Shared/StoneTwoWaySwitch.swift`.
**Reached by:** the Challenges tab; the stored actions `.viewVisitor` and `.viewDiary` (Root:1204 onwards); a tapped diary push (Root:608-620); an encounter reaching its board stage, which selects Visitors.

### What it shows

1. Two equal stone tiles side by side: **"Achievements"** and **"Visitors"** (game face 11). Selected is brown with a bronze edge and yellow words; the other is dark with quiet words. 16 pt side margins, 10 above, 6 below, tiles at least 32 high.
2. Under it, the chosen section: Screen B or Screen E.

Behaviour to keep:

- Opens on Achievements. A newly arrived visitor also resets it to Achievements (`ChallengesPresentation.updateVisitor`, `Apps/Shared/Orchestration/RandomEventPresentation.swift`).
- Both sections are permanent. Visitors has a board even when nobody is there. Ollie settled this, so do not merge them or hide one.
- On iPhone, tapping Achievements while a diary is open goes back to the list (`:48`). It is the only way back, on purpose (Ollie, 28 September).
- `.task` refreshes the diaries when the screen first appears (`:62`).
- `openDiaryID` (from a push) selects Achievements and opens that diary (`:70-83`).

Identifiers: `notice-board.tab-switch`, `notice-board.tab-switch.achievements`, `notice-board.tab-switch.visitor`.

### What makes it iPhone-shaped

- `StoneTwoWaySwitch.swift:33`: each tile is `maxWidth: .infinity`, so on a 1270 page each would be about 615 wide.
- `PhoneDiaryViews.swift:34`: the open diary is private view state.
- `PhoneDiaryViews.swift:48`: one tile doubles as a back button.

### iPad layout, both orientations

- The switch keeps its look at a fixed width of about **340 pt**, at the page's top-left, 20 pt in. It sits in the same place for both sections and never scrolls. Its left edge lines up with the diary list below it.
- Height it uses: 48 pt. The space to its right stays empty. Do not fill it.
- Tapping Achievements only selects the section; there is nothing to go back from. The open diary stays open.
- Keyboard: left and right arrows move between the two while the switch has focus.

### Code changes: S

- Wrap the switch in `.frame(maxWidth: 340, alignment: .leading)` in the iPad layout only.
- Run the `onTap` reset only in the iPhone layout.
- `StoneTwoWaySwitch` is reusable as it is.

**Launch arguments:** as Screen B.

---

## 4. Screen B: Achievements (the diary list)

**Player's name:** Achievements. The heading reads "Achievement Diaries", drawn in capitals.
**View:** `PhoneAchievementsScreen`, `PhoneDiaryViews.swift:89-227`; rows are `DiaryListRowView`, `:237-274`; the bar is `DiaryProgressBarView`, `:279-310`.
**Reached by:** Challenges, which opens on it.

### What it shows, top to bottom

One scroll, 16 pt padding, 8 pt between items.

1. **Notices strip**, only when there are unseen notices (`:207-226`). A dark rounded well with up to the latest three lines, 13 pt. Ordinary lines are cream; tier lines are green. Examples:
   - "Well done! You have completed an easy task in the Road Diary."
   - "Congratulations! You have completed all of the easy tasks in the Road Diary."
   - More than three tasks at once: "You have completed N diary tasks."
2. **"ACHIEVEMENT DIARIES"** on the left, and the total on the right in yellow, such as "57/200" (game face 15).
3. **One tile per diary**, ten today, each about 48 pt tall:
   - 24 pt crest, gold when the whole diary is done; name (13, cream, green when done);
   - a gold capsule **"REWARD"** when a reward is waiting;
   - the count, such as "15/29" (yellow, green when done);
   - under them a 7 pt bar in four equal parts, one per tier: green for done, orange for part done, dark for empty.
4. **"LAST FINISHED"**, only when something is finished: up to three tiles, each with the task's words (15) and "Barbell · 12 Sep 2026" (13, quiet). A tap opens that diary.
5. **A red line** at the foot when an action failed, such as "Couldn't reach the server. Try again when you're connected." or "This task has changed since your last refresh. Refreshing…"

There is no pull-to-refresh. Loading, not connected and failed states are in section 11.

Identifiers: `notice-board.achievements`, `.achievements.total`, `.achievements.notices`, `notice-board.diary-row.<id>`, `notice-board.diary-reward-tag.<id>`, `notice-board.last-finished.<id>`.

### What makes it iPhone-shaped

- `:113` and `:162`: a `NavigationStack` that replaces the list with the diary.
- `:156`: everything stretches to the full width. On a 1270 page a tile would hold a 57 pt name at one end and "15/29" at the other, above a bar about 1,200 pt long.
- `:246-247`: the crest's two-thirds scale is uneven on iPad (section 2).
- `:132-138`: rows are `NavigationLink`s and have no selected look.

### iPad layout

List and diary are side by side **at every iPad width**.

| Page | List | Gap | Diary | Diary columns |
|---|---|---|---|---|
| 13-inch landscape, 1270 | 320 | 20 | about 890 | 2 |
| 11-inch landscape, 1100 | 300 | 20 | about 740 | 2 |
| 13-inch portrait, 930 | 290 | 20 | about 580 | 1 |
| 11-inch portrait, 730 | 240 | 16 | about 440 | 1 |
| mini portrait, 640 | 230 | 16 | about 360 | 1 |
| narrowest iPad window, about 608 | 230 | 16 | about 330 | 1 |

(20 pt outer margin on wide pages, 16 on narrow ones.)

- **Left column** scrolls by itself, in today's order: notices, heading and total, ten tiles, Last finished, failure line.
- Height: ten tiles with gaps are about 552 pt, and with the heading and Last finished the column is about 800. It fits on a 13-inch in landscape when there are no notices, and on both 11-inch and 13-inch in portrait. On an 11-inch in landscape all ten diaries show and Last finished needs a scroll.
- **Tile:** the crest grows to 36 pt and spans both the name line and the bar. The tile stays about 48 tall. The narrowest list that holds "Calisthenics", the REWARD capsule and "12/24" on one line is about 215 pt, measured in the game font, so do not go below 230.
- **Selected tile:** `phoneSelectedTile` with a 1 pt bronze edge, the same look as the selected switch tile. Everything else on it is unchanged.
- **Tap a diary:** the right pane changes and the list does not move.
- **Tap a Last finished row:** opens its diary, scrolls to that task and marks the diary's tile as selected. The scroll is an improvement; today it opens at the top.
- **Pointer and keys:** hover lightens a tile. Up and down arrows move through the diaries when the list has focus.

**When nothing has been chosen,** show in this order: the diary last opened; the first with a reward waiting; the first in the list. This default is not a choice by the player, so if the window shrinks to iPhone width they get the list, not a page they never opened.

### Code changes: M, together with Screen C

- Pull the scroll content (`:114-157`) into its own view that takes a "select" action and an optional selected id. iPhone keeps `NavigationLink`; iPad uses `Button`.
- Give `DiaryListRowView` an `isSelected` flag and a crest scale, both defaulting to today's look.
- Lay the panes out with a plain `HStack`. `NavigationSplitView` brings system sidebars and toolbars that would break the stone frame.
- Lift the open diary out of the view (section 13).
- Reusable as they are: `DiaryProgressBarView`, `DiariesPresentation.listRows`, `.total`, `.lastFinished`, `DiaryCopy.noticeLines`.

**Launch arguments:** `--ironroad-ui-smoke --ironroad-diaries-review-shell --ironroad-diaries-review-achievements`

---

## 5. Screen C: A diary's page

**Player's name:** the diary's own name, such as "Barbell".
**View:** `PhoneDiaryPageScreen`, `PhoneDiaryViews.swift:317-461`. Task rows are `DiaryTaskSwipeRow` `:530-606` around `DiaryTaskContentView` `:489-522`. Claim is `DiaryClaimButton` `:465-483`.
**Reached by:** tapping a diary or a Last finished row, or a diary push.

### What it shows, top to bottom

One long cream parchment card with a bronze edge and soft shadow, 16 pt from the screen edges and 20 pt inside.

1. **Heading:** 48 pt crest; the name in large bold serif; the motto in italics, such as "The big lifts on the bar."; then "13 of 21 tasks".
2. **Four tiers**, Easy, Medium, Hard, Elite, with a thin bronze rule between them. Each has:
   - the tier name in serif, a green tick when complete, and "4 of 6 tasks" at the right; the line is green when complete;
   - its **tasks** (below);
   - its **reward row:** 36 pt item picture, "Reward", the item names joined with commas ("Radiant Lamp, Mountain Hood"; " × N" for more than one), then one of "Claimed 13 Sep 2026", a stone **"Claim"** button, or nothing if not yet earned.

**A task row:**

| State | Looks like | Tap | Swipe |
|---|---|---|---|
| Open | Empty box, dark words, chevron. A thin bronze progress bar if there is partial progress | Opens the task sheet | None |
| Done | Green ticked box, struck-through brown words, then green evidence: "3 Sep 2026 · Bench Press (Barbell), 80 kg × 5" | Nothing | Left shows a red **"Untick"** |
| Unticked by the player | Empty box, red "Unticked · Swipe right to restore" | Opens the task sheet if it has one | Right shows a green **"Restore"** |
| Saving | Faded, small spinner instead of the chevron | | |

A failed action shows an alert with the message and "OK" (`:357-362`).

Identifiers: `notice-board.diary-page.<id>`, `notice-board.diary-task.<taskID>`, `notice-board.diary-reward.<diary>.<tier>`. Scroll targets: the task id, and `reward-<tier>`.

### What makes it iPhone-shaped

- `:332-337`: one column at any width. At 1,200 pt a 40-character task would sit at the left of an empty line.
- `:388-390`: uneven crest scale on iPad.
- `:352-356`: a half-height sheet.
- `:538`, `:630-643`: Untick and Restore exist only as a drag. A finger swipe or a click-and-drag works on iPad; a two-finger trackpad swipe does not drive a `DragGesture`.
- `:349-350`: no back control, because iPhone uses the switch. Correct on iPad too.

### iPad layout

- Fills the right pane and scrolls by itself. The list stays put.
- **Pane about 640 or wider: an open book, two columns.** The heading runs across the top. **Easy then Medium on the left, Hard then Elite on the right**, with the same thin bronze rule upright between them. Barbell, the longest, splits 14 and 15 tasks; every other diary is within four.

  | Page | Column width | Text |
  |---|---|---|
  | 13-inch landscape | about 410 | Most tasks take one or two lines |
  | 11-inch landscape | about 335 | About the same as a large iPhone |

- **Narrower: one column**, today's order. It is about 540 pt on a 13-inch in portrait, 400 on an 11-inch and 320 on a mini, which matches a 390 pt iPhone.
- The columns belong to one parchment and scroll together. Do not make each a separate scroller.
- The heading crest is 72 pt. The other text sizes are unchanged.
- **Tap an open task:** the popover in Screen D opens beside it.
- **Untick and Restore:** keep the swipes, and add a context menu with the same single word. That gives long-press and right-click. Hover tints the row slightly.
- When the diary changes, start at the top. Returning to one opened earlier may also start at the top.

### Code changes: M, together with Screen B

- Split `parchment` (`:365-383`) into heading and tier blocks, then arrange the blocks in one or two columns from the pane's width. `tierBlock` and `rewardRow` can be used as they are.
- Use `.id(diary.id)` on the page so scroll and half-open swipes reset with the diary.
- Add a crest scale parameter.
- In a two-pane layout, show an action failure once. Keep this page's alert and hide the list's red line (`:151-153`).
- `ScrollViewReader` ids work in both arrangements.

**Launch arguments:** the Screen B arguments plus the environment value `IRONROAD_DIARY_REVIEW_PUSH_ID=barbell`, and optionally `IRONROAD_DIARY_REVIEW_SCROLL_ID=<task id or reward-easy>`.

---

## 6. Screen D: Task sheet

**Player's name:** none on screen; it opens with the task's own words.
**View:** `PhoneDiaryTaskSheet`, `Apps/iOS/PhoneDiaryTaskSheet.swift` (whole file, 93 lines). Presented at `PhoneDiaryViews.swift:352-356`.
**Reached by:** tapping an open task.

### What it shows, top to bottom

Dark background, 20 pt padding, one scroll.

1. The task's words (20), such as "Squat your body weight for five reps in one set."
2. A quiet detail line when there is one: "Uses your body weight on the day."
3. An orange progress bar and words such as "8 of 10 lifts", when partly done.
4. "Counted: Barbell Squat, Bench Press", when specific things have counted.
5. A brown card, **"WHAT WOULD EARN IT"**:
   - the exercise name;
   - the example as a sentence in yellow (18);
   - one row for each number: a minus plate, the figure (24, yellow) over its unit in capitals, and a plus plate. Plates read like "−2.5 kg" and "+1 rep". A plate at its limit fades; a number that cannot change has no plates. Every step still earns the task.
   - A combined-lifts task has several named weights and a repetitions row, so it is the tallest.
6. One quiet note when it applies. The full set: "Add your body weight in Settings to count this"; "Any working set counts. Warm-ups don't."; "Sets with added weight don't count."; "Any mix of these adds up."; "The sets can be on different days."; "Any length counts."; "Worked out from your body weight, 82.4 kg."; "40,000 kg to go."; "Still to log: Pilates, Stretching."; "Runs, walks and hikes all count."
7. **"EXERCISES THAT COUNT"** or **"ALSO COUNTS"**, a list of names, ending with "and N more" when cut short.

Identifiers: `notice-board.diary-sheet`, `.example`, `.more.<n>`, `.less.<n>`.

### What makes it iPhone-shaped

- `PhoneDiaryViews.swift:354`: `.medium` and `.large` heights. On iPad the system shows a sheet as a card in the middle of the window, which covers the diary the player is reading.
- `PhoneDiaryTaskSheet.swift:10-15`: the stepped numbers are set once, in `init`. If one view is reused for another task, the old numbers stay.
- Step plates are a fixed 92x50 (`XPForecastSessionScreen.swift:724`). A row needs about 300 pt.

### iPad layout, both orientations

- **A popover about 400 wide** with its arrow on the tapped row, as tall as its content up to about 640, then scrolling. The diary and list stay visible.
- From the left column it opens to the right; from the right column, to the left. In portrait the system will choose; it may cover the list.
- Contents, order, sizes and words are unchanged.
- Tapping outside closes it, as does Escape. Tapping another task closes this one first.
- The row that opened it keeps a light tint while it is open.
- Below 700 pt it is today's half-height sheet.

A permanent third pane was considered and left out. It would squeeze the two diary columns, and it would be empty until a task is tapped.

### Code changes: S

- Keep the existing `.sheet(item: $openedTask) { task in` line for iPhone width, so `presentation-allowlist.txt:12` still matches. Add a `.popover` on the task row for iPad, driven by the same `openedTask`. The scan looks only for `.sheet(` and `.fullScreenCover(`.
- Only one of the two may be active at a width; drive both from the same layout flag.
- Give the sheet `.id(sheet.id)`.
- Lift `openedTask` with the open diary (section 13).

**Launch arguments:** none opens it directly. Use the Screen C arguments and tap an open task. `barbell.hard.bench-150pc` shows a weight and reps; `dumbbell.medium.four-one-side` shows "Counted"; `mobility.medium.six-weeks` has a number that cannot change.

---

## 7. Screen E: Visitors board

**Player's name:** Visitors.
**View:** `PhoneRandomEventBoard`, `Apps/iOS/PhoneRandomEventViews.swift:114-236`. Its paper is `EventParchment` `:424-453`; the painting is `RandomEventRoadScene` `:385-422`.
**Reached by:** Challenges, then Visitors. The encounter also shows this view at its board and stamp stages, so changes here change both.

### What it shows

A brown board with a 3 pt bronze edge, 16 pt from the screen edges, in one scroll.

**A visitor is here:**

1. A 230 pt strip of the road at sunset with the Roadwarden cropped to head and chest. A visitor with no painting has a 24 pt dark strip.
2. A parchment with two bronze pins:
   - name, such as "The Roadwarden" (22), and the arrival line (below);
   - the family: "Endurance", "Strength", "Core" and so on;
   - a tick box and the challenge: "Cover 8 km in one outing";
   - for the Roadwarden, "Best outing"; then "4.6 / 8 km" and a 9 pt green bar;
   - one status line: "Leaves in 7 days", "Leaves in less than a day", "No visit time limit", "Checking progress" or "Challenge verified";
   - a rule;
   - lamp icon 48, "Greater lamp", "Guaranteed reward";
   - keepsake icon 48, "Roadwarden's Boots", "Possible keepsake" or "Keepsake collected".
3. When verified, a full-width **"Continue"** fixed at the foot. It opens the encounter.

Other progress labels: "12 / 20 minutes", "3 / 5 efforts", "40 / 60 seconds", "20 / 25 kg · 5 times".

**Stamp** (inside the encounter): the painting drops to 120 pt and a tilted green "COMPLETE" (30) lands above the name.

**Leaving:** the painting, the name and the farewell line, with a "Return" button.

**Nobody here:** a parchment, "The road is quiet." and "Travellers appear when they have business with you."; a 230 pt strip of the empty road; then "There is nothing to hurry."

Arrival and farewell lines (`Sources/IronroadCore/RandomEvents.swift:153-193`):

| Visitor | Arrival | Farewell |
|---|---|---|
| The Floating Llama | "A llama drifts down beside you, a little above the ground." | "The llama drifts off into the mist. Till next time." |
| The Roadwarden | "A roadwarden falls into step with you and eyes the horizon." | "The roadwarden moves on. Till next time." |
| The Stoker | "A stoker looks up from the furnace and hands you the shovel." | "The stoker banks the furnace and moves on. Till next time." |
| The Quarryman | "A quarryman puts down a barrow and looks you over." | "The quarryman hefts his barrow and moves on. Till next time." |
| The Ironbelly | "The Ironbelly plants both feet in the road and waits." | "The Ironbelly unclenches and moves on. Till next time." |
| The Willow | "A willow bends low over the path, though there is no wind." | "The willow straightens and moves on. Till next time." |

**Only the Roadwarden has a painting.** No `Visitor*Backdrop` image exists. The live server has the Roadwarden switched on; the lifting visitors stay off until their names and paintings are approved (`fly.toml:62,66`).

Identifiers: `event.board`, `event.quiet`, `event.continue`, `event.proof-status`, `event.complete-stamp`.

### What makes it iPhone-shaped

- `:127-128`, `:143-144`: a 230 pt strip. Filled to 1,240 pt wide, the painting would be 1,860 tall, so the strip shows about an eighth of it.
- `:408`: the Roadwarden is drawn at 1.85 times the strip's height to make a bust.
- `:433`: the parchment has no maximum width.
- `:492`: Continue and Return are as wide as the page.

### iPad layout

**Landscape: painting left, notice right.**

- The brown board with its bronze edge fills the page under the switch.
- The painting is at full height in its true 2:3 shape, about **580x870 on 13-inch** and **445x670 on 11-inch**. It shows the whole Roadwarden standing on the road, as the encounter does.
- The parchment is to its right, up to **600 wide**, centred in the space and top-aligned with the painting. On 11-inch it is about 560. Contents and order are unchanged.
- Continue or Return is under the parchment, up to 420 wide and always visible. If the parchment is taller than the page, it scrolls and the button stays.
- The painting never scrolls.

**Portrait: painting above, notice below.**

- The painting is centred at the top, about 45% of the page height: 690x580 on 13-inch (centred on the brown board, at the width limit in section 2) and 690x500 on 11-inch. The Roadwarden shows full length.
- The parchment is under it, centred, up to 620 wide. The button is under that. On 13-inch everything should fit without scrolling.

**Nobody here:** the same two arrangements with the road empty. The parchment holds the two quiet lines; "There is nothing to hurry." sits under it. The painting makes the quiet state worth looking at, with nothing added.

**A visitor with no painting:** the parchment is centred, up to 640 wide, on the brown board. No empty picture frame.

**Stamp:** nothing shrinks. "COMPLETE" lands above the name as now.

There is nothing to select on this screen.

### Code changes: M

- Add a side-by-side arrangement chosen from the page's shape. `noticePaper`, `rewardRow`, `EventParchment` and the progress bar stay as they are.
- Use `RandomEventRoadScene(portrait: false)` for the full figure. In that mode the cloth moves; today's board is still. Moving is fine at this size, but `RoadwardenMotes(still:)` and the cloth both follow the same flag, so split it if a still board is wanted.
- Cap `EventAction` at 420 in these layouts only.
- The shader's sway is capped at 3 to 4 pt, so it is safe at larger sizes. The dust motes have fixed sizes (0.8 and 1.7 pt) and will look finer on a large painting.

**Launch arguments:** `--ironroad-ui-smoke --ironroad-visitor-qualification` with environment `IRONROAD_VISITOR_QUALIFICATION=roadwarden-board`, then tap Visitors. Other values: `arrival`, `quarryman` (no painting), `stamp`, `farewell`, `departure`, `expiry`, `bare`, `diary-overlap`. For the quiet board alone: `--ironroad-roadwarden-proof --roadwarden-beat=quiet`.

---

## 8. Screen F: Visitor encounter (full screen) and arrival banner

**Player's name:** none; it carries the visitor's name.
**View:** `PhoneRandomEventEncounter`, `PhoneRandomEventViews.swift:238-383`. Shown by Root:562-570. The banner is `PhoneRandomEventArrivalBanner` `:101-112`, shown by Root:639-643.
**Reached by:** itself, when a visitor arrives at a safe moment: the banner for 0.7 seconds, then the cover. Also Continue on the board after a challenge is met.

### What it shows

**Banner:** a cream strip across the top: "A visitor has arrived" and the visitor's name.

**Every stage:** "IRONROAD" top-left, **"Skip"** top-right, and one full-width button at the foot.

| Stage | Picture | Words | Button |
|---|---|---|---|
| Arrival | Road and full figure | Name; "You've travelled far. Fancy going further?" (others: their arrival line) | Continue |
| Challenge | Same | Name; "Cover 8 km in one outing"; "Endurance"; "Greater lamp"; "Roadwarden's Boots — possible" or "Keepsake collected"; "Leaves in 7 days" | Continue |
| Board | The cover closes and the game opens Challenges on Visitors (Root:1027-1032), so the player normally sees Screen E in the tab | Screen E | None until verified |
| Stamp | Screen E, "COMPLETE" | Screen E | Continue |
| Casket | Closed casket | Visitor's name (small); "A promise kept"; "Your reward awaits." | Open casket |
| Opening | Lid lifts, 0.7 s | Same | Continue |
| Lamp | The lamp over a gold glow | Lamp name; "Added to your inventory" | Continue |
| Keepsake (only if won) | The item over the glow | "A rare keepsake" (gold); item name; "Cosmetic"; "Added to your inventory" | Continue |
| Farewell | Road; Roadwarden waving | "The road is yours."; "Until our paths cross again." | Return |
| Leaving unfinished | Same | The visitor's farewell line | Return |

An unverified event past the scenes, or a keepsake stage with nothing won, falls back to the board (`:268-271`). The last stage returns the player to the screen they came from.

Identifiers: `event.<stage>`, `event.skip`, `event.continue`, `event.open-casket`, `event.reward-in-bag`, `event.arrival-banner`.

### What makes it iPhone-shaped

- `:279-281`: the scene is never taller than 350 pt. On iPad that is a wide, shallow band under empty space.
- `:302`: the reward area is fixed at 300 high.
- `:367-370`: the glow is fixed at 280x220.
- `:313-315`, `:492`: the button is the full width of the window.
- `:107`: the banner is the full width of the window.

### iPad layout

It stays full screen, over the rail and strip. It is a moment, and the arrival rules depend on it being one.

**Arrival, challenge, farewell in landscape:** the painting fills the left at full window height in its 2:3 shape (about 688x1032 on 13-inch, 556x834 on 11-inch). On the right, centred vertically, the parchment is up to 560 wide with the button under it, up to 420. "IRONROAD" sits above the right side; "Skip" stays top-right.

**In portrait:** the painting is centred, up to 690 wide, and takes about 60% of the height. On an 11-inch or mini that is nearly the full width. The parchment (up to 620) and button are centred below. No scrolling is needed.

**Without a painting:** the parchment and button are centred, up to 620.

**Casket, lamp and keepsake, both orientations:** one centred column, with the casket or lamp up to **512 pt** in landscape on 13-inch and about 420 on 11-inch. 512 pt is the open casket's true size at 2x. The glow grows in proportion. The button is up to 420 wide, about 24 pt under the words, not stuck to the window's foot.

**Banner:** up to 460 wide, centred at the top of the page.

**Keys:** Return presses the button. Leave Escape out; Skip moves one stage on and is easy to misread as "close".

Skip does the same as the button: it moves on one stage and never skips a challenge or a reward (Root:1041-1044).

Nothing is selected. If the window changes size, the stage stays the same because it lives in the store, not the view.

### Code changes: M

- Two arrangements for scene stages; larger limits for the reward stages. Derive the limits from the space available so iPhone values stay exactly as they are.
- Make the glow a proportion of the stage: 280/300 wide, 220/300 high, radius 145/300.
- Widen the scene cap only when the layout is iPad. `PhoneRoadwardenPresentationTests` renders at 320x568 and must not change.
- Reusable: `RoadwardenCasketRig` (square, any size), `RoadwardenCharacterRig`, `EventParchment`, and all stage logic.

**Launch arguments:** `--ironroad-roadwarden-proof --roadwarden-beat=<beat> --roadwarden-grade=<lesser|standard|greater|radiant>`. Beats: `ordinary`, `interruption`, `arrival`, `challenge`, `board`, `progress`, `verified`, `stamp`, `casket`, `opening`, `lamp`, `cosmetic`, `farewell`, `return`, `pending`, `quiet`, `recovery`. This adds a review bar (Previous, Preview, Next) that players never see. For the casket alone: `--ironroad-loot-casket-review`, with `--loot-casket-progress=0.5` or `--loot-casket-animate`.

---

## 9. Screen G: Diary reward chest (full screen)

**Player's name:** "Barbell Diary rewards".
**View:** `PhoneDiaryRewardChestScreen`, `Apps/iOS/PhoneDiaryRewardChestScreen.swift` (336 lines). Shown inside `PhoneDiaryCelebrationView.swift:186-189`.
**Reached by:** Continue on a finished-tier page of the diary celebration. The Claim button on a diary's page does **not** open it; it claims in place.

### What it shows, top to bottom

1. "IRONROAD" (serif), top-left.
2. "Barbell Diary · Easy" (quiet serif), then "Barbell Diary rewards" (bold serif).
3. The closed casket. When opened, the lid lifts and one or two rewards rise and settle side by side above it.
4. "Your reward awaits."; then the reward names and "Added to your inventory."; or, in red, "Couldn't reach the server. Your reward waits in the diary."
5. A full-width button: "Open chest", "Opening…", then "Continue" (faded until everything has landed).

Identifiers: `phone.diary.chest`, `.open`, `.continue`, `.added`, `.failed`.

### What makes it iPhone-shaped

- `:272`: `scale = min(1, height / 402)`, so the chest never grows past 280 pt.
- `:118-120`: the stage is at most 402 high.
- `:125-126`: the button spans the window.

### iPad layout, both orientations

- Still full screen. One centred column up to **560 wide**, centred vertically.
- The stage grows to **1.5 times**: 603 high, chest 420, each reward 210 wide. The casket art stays below its true size, so it is sharp. An 11-inch in landscape has about 834 pt of height, less about 190 for the words and button, so it also gets close to 1.5.
- The Mountain Hood is pixel art and already rounds down to whole pixels (`:287`): 7 becomes 10 at 1.5 times.
- The button is up to 420 wide, under the words. Return presses it.

### Code changes: S

- Give `Layout` a largest scale that defaults to 1, and pass 1.5 on iPad. `PhoneDiaryRewardChestLayoutTests` (widths 280 to 400, heights 300 to 402) then holds unchanged. Add cases at 1.5.
- Raise the stage's height limit to match.
- The rise path has a fixed 24 pt arc (`:163`); scale it too.

**Launch arguments:** `--ironroad-ui-smoke --ironroad-diary-celebration-review` with environment `IRONROAD_DIARY_CELEBRATION_REVIEW_KIND=tier`, `IRONROAD_DIARY_CELEBRATION_REVIEW_TIER=easy|medium|hard|elite`, and one of `IRONROAD_DIARY_CELEBRATION_REVIEW_CHEST=closed` or `IRONROAD_DIARY_CELEBRATION_REVIEW_OPENED_MS=6000`. `IRONROAD_DIARY_CELEBRATION_REVIEW_CLAIM=succeed|fail` picks the result of tapping. Use `KIND=elite` for two rewards.

---

## 10. Screen H: Open clue scroll (inside Inventory)

**Player's name:** "Clue scroll".
**View:** `PhoneClueScrollParchment`, `Apps/iOS/PhoneClueScrollViews.swift:40-98`, over the bag at `PhoneInventoryScreen.swift:202-206`.
**Reached by:** tapping a clue scroll in the bag (`use(_:)`, `PhoneInventoryScreen.swift:471`). It is not on the Challenges tab, although the scroll's slot uses the Challenges icon. A finished scroll becomes a casket, which opens Inventory's sealed chest page instead.

### What it shows

The bag dims to 55% black. On a parchment at most 420 wide:

1. "Clue scroll" (blue, 21).
2. The clue (22).
3. Named skills, when the clue has them (16).
4. "1 of 3" (20) and a blue bar.
5. "Judged on your next qualifying session." (16)

There is no button. A tap anywhere closes it. Identifier `phone.inventory.clue-scroll`.

The slot picture is `PhoneClueScrollArt` in the same file. In "More items" the names are "Clue scroll, 1 of 3" and "Clue casket, ready to open".

### What makes it iPhone-shaped

Little. The 420 limit (`:90`) already suits iPad. The dimming and "tap anywhere" exist because it covers the bag.

### iPad layout

- **If Inventory gets a detail pane:** the scroll lies there, 420 to 480 wide, with no dimming, while the bag stays usable. Its slot shows as selected. Choosing another item replaces it.
- **If it does not:** keep today's card, centred over the bag page only, not the rail.
- Both orientations are the same. Escape closes it.

Whoever designs Inventory should decide which.

### Code changes: S

- Split the parchment from its dimmed backdrop so either can be used.
- `LevelUpParchment` draws one grain dot for every 45 square points each time it renders. Keep it at card size; do not stretch it over a tall pane.

**Launch arguments:** `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-review-art-slots --ironroad-demo-inventory`, then tap the scroll. Add `--ironroad-review-casket-opens` for a casket that opens. The UI tests use this same list (`Tests/iOSUITests/IronroadUISmokeTests.swift:835, :877`).

---

## 11. Screen I: Loading, not connected, switched off, failed

**View:** `PhoneDiaryViews.swift:140-150` and `Apps/iOS/PhoneConnectPrompt.swift`.

| State | Shows |
|---|---|
| Loading for the first time | A cream spinner, 40 pt down |
| Not connected | Dark card: 64 pt pixel padlock, "NOT CONNECTED", button "CONNECT", which opens Settings at Connection |
| Diaries off on the server | "The diaries are not switched on yet." |
| Refresh failed with nothing saved | "The diaries couldn't refresh. Check the connection and try again." |

"Connect Ironroad to see your diaries." exists in `DiaryCopy` but is not shown; the card replaces it. If a refresh fails and an older book is held, the list stays.

Visitors has no states of its own. With no connection it shows the quiet board.

**iPhone-shaped:** the card and its button stretch to the full width (`PhoneConnectPrompt.swift:22`), and messages sit top-left.

**iPad layout, both orientations:** one message across the whole page under the switch, centred, never an empty list beside an empty diary. The card is at most 420 wide. The padlock stays 64 pt; it is 16 cells, so each is exactly 8 pixels on iPad.

**Code changes: S.** Choose the state before splitting into panes. The card is shared by other tabs, so agree one width for all of them.

**Launch arguments:** `--ironroad-ui-smoke`, then tap Challenges, for not connected. None for the other three.

---

## 12. Next door: the diary celebration

`Apps/iOS/PhoneDiaryCelebrationView.swift` (1,323 lines) is not in this family's file list, but it is what leads to the chest. If nobody else has it, note:

- It is drawn for a 390x844 stage. The task card spans the window less 12 pt each side (`:310-311`), so it would be over 1,300 wide on iPad.
- The chat box and buttons are full width; the hero bar is capped at 300 and its text at 330; the close cross sits at the window's width less 56.
- Simplest good answer: a centred stage about 560 wide with the background filling the window, matching the chest that follows it.
- Its crests are drawn at scales 4, 3, 2 and 1, which are all even on iPad.

---

## 13. State to lift, and what happens when the width changes

If the iPad shell is a separate view tree, anything held in these views is lost when the window crosses 700 pt. Move this up beside `challengesPresentation` (Root:52):

| State | Now | Why |
|---|---|---|
| Which section is showing | Root:52 | Already safe |
| Open diary | `PhoneDiaryViews.swift:34`, private | Lost on a shell change |
| Whether the player chose it | Not recorded | Needed so a default never becomes a pushed page on iPhone |
| Open task | `PhoneDiaryViews.swift:326`, private | Popover and sheet must swap without closing |
| Stepped example numbers | `PhoneDiaryTaskSheet.swift:10`, private | Nice to keep; losing them is harmless |
| Encounter stage | The random events store | Already safe |
| Chest phase | Private to the chest screen | The cover must stay mounted across a resize, or an opened chest could look closed again |

**Rules**

- Wide to narrow: a diary the player chose becomes the pushed page. Otherwise the list.
- Narrow to wide: the pushed diary becomes the selected one. If only the list was open, use the default.
- Tapping Achievements on iPhone clears the choice, as now.
- Both covers belong to the root, above whichever shell is showing, so a resize does not dismiss them.

`ChallengesPresentation` is the natural home. It is in `Apps/Shared/Orchestration/RandomEventPresentation.swift` and has tests in `RandomEventPresentationTests`.

---

## 14. Problems, with file and line

**Wrong or misleading on iPad**

1. `Apps/iOS/PhoneDiaryViews.swift:246-247` and `:388-390`: crest scales of 2/3 and 4/3 give uneven pixels on every iPad.
2. `Apps/iOS/PhoneDiaryViews.swift:34` and `:326`: the open diary and open task are private and are lost if the shell changes.
3. `Apps/iOS/PhoneDiaryViews.swift:151-153` with `:357-362`: with both panes showing, one failure appears twice, as a red line and an alert.
4. `Apps/iOS/PhoneDiaryViews.swift:630-643`: Untick and Restore need a drag; a two-finger trackpad swipe will not do it.
5. `Apps/iOS/PhoneDiaryTaskSheet.swift:10-15`: stepped numbers carry over if the view is reused for another task.
6. `Apps/iOS/PhoneRandomEventViews.swift:127-128` and `:143-144`: a 230 pt strip shows about an eighth of the painting at full width.
7. `Apps/iOS/PhoneRandomEventViews.swift:279-281`, `:302`, `:367-370`: fixed limits leave the scenes, casket and lamps small.
8. `Apps/iOS/PhoneRandomEventViews.swift:107`, `:492` and `Apps/Shared/StoneTwoWaySwitch.swift:33`: the banner, buttons and switch stretch to any width.
9. `Apps/iOS/PhoneDiaryRewardChestScreen.swift:272`: the chest never grows.
10. `Apps/iOS/PhoneRandomEventViews.swift:69-83`: five of six visitors have no painting, so their pages need a layout without one.

**Several windows**

11. `project.yml:100` (`UIApplicationSceneManifest_Generation`): the built app's Info.plist has `UIApplicationSupportsMultipleScenes = true`. That was read from the trial iPad build, whose settings file changes only the device family and orientations. On iPad a player could open two Ironroad windows. Each would have its own root screen, and arrivals and celebrations are gated per root (Root:562-593, :650-674), so one could play in both. Either allow one window or share the gate. Reading suggests this; it was not tried.
12. `Apps/iOS/PhoneRandomEventViews.swift:500-506`: the check for a system sheet looks only at key windows, so it can miss one in a second window.

**Not for this family, but noticed**

13. `project.yml:101-102`: the app is iPhone only and portrait only today.
14. `ipad/now/19-challenges-scrolled.jpg` in the scratch folder shows an old Challenges screen, a strength-standards list that no longer exists. Do not draw from it.
15. `docs/product/2026-09-22-diaries.md` still says seven diaries and 125 tasks. The content database has ten and 200.

---

## 15. Tests and scans a builder must satisfy

**Source scans in `Tests/IronroadCoreTests`**

- `presentation-allowlist.txt:12` lists the exact line `.sheet(item: $openedTask) { task in`. A new `.sheet(` or `.fullScreenCover(` fails, and so does removing a listed one without removing its entry. A new entry needs Ollie's decision. `.popover(` is not scanned.
- `typography-allowlist.txt:72-87` lists the system-font lines in the diary and chest files by their exact text. Moving a line within its file is fine; editing it, or moving it to a new file, is not.
- `ListLinkIndicatorScanTests`: every `NavigationLink` in `Apps/iOS` needs `.phoneLinkIndicatorHidden()`.

**App tests:** `PhoneDiaryRewardChestLayoutTests`, `PhoneRoadwardenPresentationTests` (320x568 frames), `PhoneRandomEventStoreTests`, `PhoneDiaryStoreTests`, `PhoneDiaryCelebrationQueueTests`.

**Shared logic tests:** `DiariesPresentationTests`, `RandomEventPresentationTests`.

**UI tests:** `IronroadAchievementsTabTests` (including `IronroadVisitorLifecycleUITests`), `IronroadDiariesPolishTests`, `IronroadRoadwardenAcceptanceTests`, `PhoneDiaryCelebrationUITests`. They find things by the identifiers listed above, so keep every one. On iPad a diary's row and page exist at the same time, so a test that waits for the list to vanish needs an iPad version.

---

## 16. Real content for mock-ups

From `content/ironroad-content.sqlite`: 10 diaries, 200 tasks.

| Diary | Motto | Easy | Medium | Hard | Elite | All | Elite cosmetic |
|---|---|---|---|---|---|---|---|
| Barbell | "The big lifts on the bar." | 6 | 8 | 8 | 7 | 29 | Barbell Vest |
| Dumbbell | "Two bells, two sides." | 6 | 6 | 5 | 5 | 22 | Twin Bell Gloves |
| Calisthenics | "Your own body is the weight." | 6 | 6 | 7 | 5 | 24 | Chalk Cape |
| Core | "Everything passes through the middle." | 4 | 5 | 5 | 4 | 18 | None |
| Road | "Distance and pace on foot." | 4 | 6 | 5 | 5 | 20 | Marathon Leggings |
| Hills | "What goes up." | 4 | 5 | 4 | 4 | 17 | Mountain Hood |
| Water | "Swim, row, paddle." | 4 | 6 | 6 | 5 | 21 | Sea Glass Necklace |
| Mobility | "Supple joints, steady practice." | 5 | 5 | 3 | 3 | 16 | Lotus Ring |
| Cycling | "Two wheels, open road." | 4 | 5 | 4 | 4 | 17 | None |
| Prayer | "Sit still a while." | 5 | 4 | 4 | 3 | 16 | None |

Lamps: Easy gives a Lesser lamp, Medium a Standard, Hard a Greater, Elite a Radiant.

Crests use four shapes: barbell (Barbell, Dumbbell), boot (Road), mountain (Hills, Water), and shield for the rest.

Real Barbell tasks: "Log a working set of the barbell bench press."; "Squat your body weight for five reps in one set."; "Move 1,000,000 kg on the bar in all."; "Squat, bench press and deadlift a combined 6.5 × your body weight."

Average task: 34 to 44 characters. Longest, 88: "Hold 0.35 × your body weight in each hand for eight reps of a single-leg squat or lunge."

---

## 17. Launch arguments

Environment values need the `SIMCTL_CHILD_` prefix when launching with `simctl`.

| Screen | Arguments | Environment |
|---|---|---|
| List, in the shell | `--ironroad-ui-smoke --ironroad-diaries-review-shell --ironroad-diaries-review-achievements` | |
| Diary page, in the shell | Same | `IRONROAD_DIARY_REVIEW_PUSH_ID=barbell`; optional `IRONROAD_DIARY_REVIEW_SCROLL_ID=reward-easy` or a task id |
| List or page, no shell | `--ironroad-diaries-review` | `IRONROAD_DIARY_REVIEW_MODE=list` or `page`; `IRONROAD_DIARY_REVIEW_FOCUS=claimed`, `struck` or `claimable` |
| Task sheet | Diary page, then tap an open task | |
| Visitors, in the shell | `--ironroad-ui-smoke --ironroad-visitor-qualification`, then tap Visitors | `IRONROAD_VISITOR_QUALIFICATION=` a value from section 7 |
| Encounter | `--ironroad-roadwarden-proof --roadwarden-beat=arrival --roadwarden-grade=greater` | |
| Reward chest | `--ironroad-ui-smoke --ironroad-diary-celebration-review` | See section 9 |
| Clue scroll | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-review-art-slots --ironroad-demo-inventory`, then tap the scroll | |
| Not connected | `--ironroad-ui-smoke`, then tap Challenges | |

Notes:

- Nothing in the app reads `--ironroad-diaries-review-achievements`; the tests pass it, so it is kept here.
- `arrival` and `departure` open the full-screen cover by themselves.
- A struck task to look at: `barbell.medium.deadlift-125pc-x5`.
- The review book is sample data, so its counts may not match section 16.
