# Adventure Log family: iPad study notes

Read at repo HEAD cb8044f44 (master), 26 Dec 2026. Read-only: no build, test or simulator run was made.
Layout widths below are arithmetic. Launch arguments are read from the code and the UI tests, not run.
All Swift paths are under `/Users/olliepage/Developer/ironroad/Apps/iOS/` unless a longer path is given.

Contents
- 0 Shared facts (frame, grid, rules a builder must keep, navigation state)
- A Adventure Log page and its three tabs
- B Workouts list
- C Workout page
- D Skill sources ("XP SOURCES")
- E Exercise page
- F Set page
- G Activity receipt (embedded, not a page)
- H Lifts tab
- I Lift record
- J Collections tab
- K Found item
- L Found pet
- M Loot box (sealed chest, and common loot without a chest)
- N Loading, not connected, error, empty and stale states
- 15 Pointer, keyboard and touch
- 16 Build order and effort
- 17 Demo launch arguments
- 18 Problems
- 19 Question for the owner

---

## 0. Shared facts

### 0.1 The frame works for this family

Three-column, two-column and portrait forms all fit. Nothing here needs the frame changed.
Inner width = page width minus 24 (12 pt either side, today's `PhoneShellOverlayLayout.contentPadding`).

| Page | Page width | Inner | Panes (gap) |
|---|---|---|---|
| 13" landscape | ~1270 | 1246 | list 372 + detail 425 + inspector 425 (12) |
| 11" landscape | ~1100 | 1076 | list 330 + detail 361 + inspector 361 (12) |
| 13" portrait | ~930 | 906 | list 340 + detail 554 (12) |
| 11" portrait | ~730 | 706 | list 335 + detail 359 (12) |
| mini portrait | ~640 | 616 | list 304 + detail 304 (8) |

Rule: three panes when inner >= about 1000; two panes from 616 up; below the 700 pt window, today's iPhone shell.
Proof that these widths are safe: the iPhone's own inner page is 321 pt on a 375 phone and 339 on a 393 phone,
so every card in this family is already drawn at that width.
Tightest case: the skill tile grid is adaptive, minimum 135, spacing 6 (Sources/IronroadCore/TextFitLayout.swift,
`TileLabelMetrics`), so two tiles need 276 pt. In a 304 pt pane with a panel padding of 9 each side there are 286 pt:
two tiles fit, but only if the pane does not also add the page's own 12 pt side padding.

Each pane has its own scroll view and keeps its own scroll position.

### 0.2 The page's fixed parts

- The iPad strip already shows the page title "Adventure Log", resources and bell. Do not repeat a title inside the page.
- The three-way switch (WORKOUTS / LIFTS / COLLECTIONS) stays pinned at the top left of the page, about 420 pt wide
  (three buttons near 136 pt each), not stretched. In the mini and 11" portrait it may take the list pane's width or the
  same 420 pt; keep 420.
- Everything beneath the switch is panes.

### 0.3 Decisions already made that the iPad must keep

1. XP adjustment lines sit two folds deep, both CLOSED, "never seen without asking for them"
   (PhoneAdventureLogScreen.swift:504-506, 2373-2375; docs/superpowers/plans/2026-10-10-tf-progression-adjustments.md:46-54).
   These folds are a decision, not a lack of room. Keep them closed on iPad.
2. A Hevy activity's receipt sits directly under the exercise it came from (owner decision 6). Do not move it to
   another column.
3. Items and pets open "inside the panel", never as a system sheet or cover
   (docs/superpowers/specs/2026-10-05-sh-detail-screens.md; Tests/IronroadCoreTests/PresentationScanTests.swift with
   presentation-allowlist.txt: "The list may only shrink... A new entry needs the owner's decision"). The scan
   matches `.sheet(` and `.fullScreenCover(` only, so a system `.popover(` would pass it, but would break its purpose
   (stock grey chrome). There is no `.popover(` anywhere in the app today. On iPad use a stone card drawn by the game
   inside the page.
4. Pets and item records belong to the Log, not the Inventory (30 Sep 2026,
   docs/operations/2026-09-30-inventory-log-placement.md). No tabs in the inventory.
5. No milestone celebration for sets. Session milestones: 100, 500, then every 1,000. Rep milestones: 1,000 and
   every 10,000 (docs/product/2026-09-22-collections-achievements-and-quests.md).
6. No accessibility work. Keep every `.accessibilityIdentifier`.

### 0.4 Tests and scans a builder will meet

- ListLinkIndicatorScanTests: every `NavigationLink` in Apps/iOS needs `.phoneLinkIndicatorHidden()`.
- PresentationScanTests: no new `.sheet(` / `.fullScreenCover(`.
- PlayerTypographyScanTests + Tests/IronroadCoreTests/typography-allowlist.txt: no new system-font text.
- SkillNameFitTests / TileLabelMetrics: tile min 135, spacing 6, icon 34, panel padding 9, screen content padding 12.
- DisplayCopyRegistry: any new string must be registered. The recommendations below need no new strings.
- AuditRepairScanTests: `PhoneItemLogArt` must use `ItemArtwork(itemID:)`; the `content(displayed)` mask expression in
  WorldMap/PhoneShellOverlay.swift must stay.
- Tests/iOSUITests: IronroadUISmokeTests (~168-174) asserts Pets sit below items; IronroadWorkoutDropTests asserts the
  list under an open chest takes no touches; IronroadNativeReviewTests drives workout, sources, exercise and set pages by
  `phone.panel.back`. All are iPhone truths. iPad needs its own versions; do not weaken these.

### 0.5 Reusable pixel sizes

iPads are @2x. Whole-number sizes:
- `PixelIcon` 16x16 art: 32, 40, 48, 64 pt. (42, 46, 54 and 29 are used today and are not whole multiples.)
- Exercise pictures (64 px or 256 px files): 32 or 64 pt.
- Item art (256 / 512 / 768 px at 1x/2x/3x, i.e. a 256 pt image): 64 or 128 pt.
Recommended swaps on iPad only: 42 -> 40 or 48, 46 -> 48, 54 -> 64, 29 -> 32, item card art 52 -> 64, detail art 110 -> 128.

### 0.6 Navigation state to lift out (one small object, used by both shells)

Everything below lives today as `@State` or `@StateObject` inside the views, so swapping shells at 700 pt loses it.

| State | Today |
|---|---|
| Selected tab | `logTab` PhoneAdventureLogScreen.swift:39 |
| Open workout | implicit in the NavigationStack push (:311-326) |
| Open exercise / skill / set | implicit in nested pushes |
| Open lift | `selectedLift` :40 (holds the payload, should hold the key) |
| Lift search text | `query` PhoneLogLiftsSection.swift:165 |
| Lifts data | `logLiftsViewModel` `@StateObject` :98 |
| Open item or pet | `collectionDetail` :42 |
| Chest being opened | `drop` :41 |
| Chests opened while away | `unseen` in the panel modifier, PhoneSealedRewardPanel.swift:65 |

Make one observable `LogNavigation` (name is the builder's), owned by PhoneRootScreen beside `workoutHistory`:
`tab`, `workoutID`, `inspected` (exercise index or skill or none), `openSetIndex`, `liftKey`, `liftQuery`,
`collectionDetail`, `chest`, `unseenChests`. The iPhone shell reads it to build its stack (workoutID -> push 1,
inspected -> push 2, and so on); the iPad reads it to fill panes. Same values, two drawings, so a resize across 700 pt keeps
the player's place. Reset all of it when `settings.configurationVersion` changes (as :162 and :189-198 do now).

Selection rules on iPad:
- On first open of Workouts: newest workout selected; its first exercise in the inspector.
- A new workout arriving in a background refresh does not move the selection.
- Selected workout deleted: select the one below it, else the one above, else the empty state.
- Changing tabs and coming back keeps each tab's selection.
- Leaving the Log for another rail tab: today this closes an open item/pet and an unopened chest (:173-177). Keep that.
  Keep the workout and lift selections.

---

## A. Adventure Log page and its three tabs

1. **Name and route.** "Adventure Log". `PhoneAdventureLogScreen`, PhoneAdventureLogScreen.swift:10, body :101-218.
   Mounted at PhoneRootScreen.swift:1224-1248. Reached from the LOG tab (icon NavLog, id `phone.navigation.adventure-log`),
   from "View the log" actions and from a notification's stored action `.viewWorkout`. Tapping LOG while it is open closes
   the page (ShellOverlayPresentation.select).
2. **Shows.** The switch "WORKOUTS" | "LIFTS" | "COLLECTIONS" (:223-245; 14 pt, min height 32, spacing 6, selected =
   `phoneSelectedTile` fill with a full bronze border). COLLECTIONS appears only if an item or pet store exists.
   Ids `phone.adventure-log.tab.workouts|lifts|collections`; screen id `phone.adventure-log.screen`. Beneath it a `List`
   (Workouts, Lifts; pull to refresh; :116-139) or a ScrollView (Collections; :249-259).
3. **iPhone-shaped.** One `NavigationStack` for all three tabs (:102); equal-width switch across the page (:111, :223);
   list rows with 2 pt side insets (:121, :127); chest and collection details cover the whole page, switch included
   (:143-145).
4. **iPad.** Switch at top left, about 420 pt, always visible. Under it the active tab's panes (B, H, J). No whole-page
   navigation stack. Landscape and portrait differ only in pane count.
5. **Code.** L (this is the family's structural piece). Split the body: keep the lifecycle code (refresh, scene phase,
   configuration change, removal alert) in one container; choose phone stack or iPad panes inside it from the window
   width; drive both from `LogNavigation`. Dead code seen on the way: `PhoneAdventureLogHero` (:403-446) is never used and
   `unseenOutcomeCount` / `openOutcomeInbox` are not read by the body.
6. **Demo.** `--ironroad-ui-smoke --ironroad-demo-activity-receipts --ironroad-demo-log` (opens straight on the Log).

---

## B. Workouts list

1. **Name and route.** "Workouts", the Log's first tab. `content` PhoneAdventureLogScreen.swift:267-361; row
   `PhoneWorkoutRow` :448-537; loot strip `PhoneWorkoutDropButton` :2152-2203.
2. **Shows**, one stone card per workout, newest first:
   - Journal icon 42; title 20 pt yellow, up to 2 lines; date in capitals, "SAT, 19 SEP 2026 AT 01:00".
   - "5 exercises  ·  1 hr 0 min"; for a Health workout "Recorded in Apple Health" then "33 min" on the next line.
   - Top right: new-best rosette 24 if one was set; XP badge "+1,036" over "XP" (or "NO XP" / "AWARDED"); chevron.
   - Orange flag "SUMMARY ONLY" for records older than detailed history.
   - Bonus lines (name in capitals and its figure, e.g. BONUS WEEKEND, a comeback); drink lines.
   - Energy slab: boot icon 29, "ENERGY COST", "-106 Energy"; right side "WORKOUT XP", "×1.00". Notes include
     "Energy timed out. Full XP." and "ENERGY UNAVAILABLE · BASE XP" with its sentence.
   - Energy checks: "Energy check · ... · +113 XP · level kept", date, "Includes related activity and later progression
     changes."
   - Skill tiles, two across: icon 34, NAME, +XP; green edge for muscle memory. Instead of tiles, one of "The saved award
     has no per-skill split." / "No skill XP was awarded." / "Your workout is being processed." / "Base XP is recorded while
     Energy is checked."
   - Loot strip, only while a drop waits: "LOOT BOX", "Unopened", button "OPEN" (spinner while opening).
   - Swipe left: red "Delete" with a bin icon. It deletes at once, with no confirmation. Failure alert "Workout not
     removed" / "OK" with "Connect in Settings before removing a workout." or "Couldn't remove this workout. Please try again."
   - A gleam (`PhonePersonalBestSheen`) crosses a new-best card once.
   - Ids `phone.workout.row.<id>`, `phone.workout.drop.<id>`, `phone.workout.delete.<id>`.
   - States: see N.
3. **iPhone-shaped.** The card is one full-width column (:328-346), so at 1246 pt it would be a very wide strip with
   nine tiles in a line. Tapping pushes a page over the list (:311-333).
4. **iPad.**
   - List pane 372 pt (13" landscape), 330 (11" landscape), 340 / 335 / 304 in portrait. Same card, same contents, two
     tiles across. The chevron can stay (it means "opens to the right").
   - The list is always visible while Workouts is open, and scrolls on its own. Pull to refresh stays.
   - Selected card: the house's selected fill (`phoneSelectedTile`) with a full bronze border.
   - Tap a card: fills the detail pane. Tap OPEN: selects that workout and shows the chest in the detail area (M).
   - Default: newest workout selected.
   - A gym card with ten skills is about 430 pt tall, so a 13" landscape list shows about two at once. That is the current
     card and is kept, because the tiles are what the row says. Do not thin the card.
5. **Code.** The row becomes a selectable button on iPad and stays a `NavigationLink` on iPhone. Part of A's L.
   Reusable as they are: `PhoneWorkoutRow`, `PhoneWorkoutDropButton`, the swipe action. Keep the row's button and the loot
   button as siblings: the code says a button nested in a link does not reliably get its own taps (:305-309).
6. **Demo.** As A. Add `--ironroad-new-best-review` (Deadlift new best and rosette) and `--ironroad-energy-debt-review`
   ("-106 Energy"). Loot strips: `--ironroad-ui-smoke --ironroad-demo-drop-log`, which is a standalone page outside the shell.

---

## C. Workout page

1. **Name and route.** The workout's own title. `PhoneWorkoutDetailScreen` PhoneAdventureLogScreen.swift:539-826. Opened
   from a Log row (:312), from Home's latest workout (PhoneHomeScreen.swift:306) and from a skill's XP history
   (PhoneSkillDetailScreen.swift:673).
2. **Shows**, in order:
   - "Back" row (the shell's, id `phone.panel.back`).
   - Hero: icon 54, "WORKOUT", TITLE at 22 pt, "date  ·  1 HR 0 MIN", large XP badge.
   - "View result" (:830-860), only while the workout's result is held in the inbox. Opens the full-screen result cover,
     `PhoneWorkoutOutcomeScreen` (another family).
   - Orange banner "SHOWING LAST LOADED DETAIL" when stale.
   - New bests (PhoneNewBestRosette.swift:59-140): "NEW BEST" or "3 NEW BESTS", "TAP A LIFT". Card: rosette 32, lift name,
     "+6.7 kg", chevron, "100 kg  ×  5", "Estimated one-rep max 110 kg → 116.7 kg". Past three, compact one-line cards under
     "ESTIMATED ONE-REP MAX".
   - Bonus, drink and Energy lines as on the row. If removed: "This entry was removed. Its original result is preserved
     here." Energy checks.
   - "XP GAINED" / "TAP A SKILL" and the skill tiles; a tile opens D. Empty: "This saved award does not include a per-skill
     split." / "No skill XP was awarded for this workout."
   - Then one of:
     - "ACTIVITY" / "MEASURED" and the activity receipt with its working open (G);
     - "RECORDED IN APPLE HEALTH";
     - "SUMMARY-ONLY RECORD": "This XP award predates detailed workout history. The XP is real, but exercise and set rows
       will not be invented.";
     - "NO EXERCISE DETAIL" or "NO XP AWARDED": "No exercise or set rows were stored for this workout.";
     - "EXERCISES" / "5 RECORDED" and a row per exercise (:1141-1199): picture 42, TITLE 19 pt, "3 sets  ·  3 scored", XP
       badge (may read "XP" / "PENDING"), chevron, "New best · 110 → 116.7 kg estimated 1RM", and directly beneath it any
       receipt that came from it.
   - Last, a closed fold "WORKOUT DETAILS" holding a closed fold "XP ADJUSTMENTS": "Progression adjustment · −10 XP" and date.
   - States: "OPENING WORKOUT...", "OPENING SAVED SUMMARY...", "DETAIL CHECK FAILED", "WORKOUT UNAVAILABLE" with "TRY AGAIN".
     After an account change: "WORKOUT UNAVAILABLE", "Open this workout again from your current Log."
3. **iPhone-shaped.** maxWidth 700 at :613 and 12 pt side padding at :614; one long column; exercises, skills and sets are
   three more pushes; shell Back row; 28 pt bottom padding (:616) plus the shell's margin for the floating resource bar
   (WorldMap/PhoneShellOverlay.swift:217).
4. **iPad.**
   - Landscape: middle pane, 425 / 361 pt. Hero, View result, new bests, lines, skill tiles, exercise rows, folds. Beside it
     the inspector pane shows the chosen exercise (E) or skill (D). Newest workout's first exercise is chosen on open, so the
     third pane is never blank.
   - A tile or an exercise row fills the inspector and takes the selected border. "TAP A SKILL" and "TAP A LIFT" stay true.
     A new-best card selects its exercise, with the best set opened.
   - Health workout: middle pane = hero, lines, tiles. Inspector = "ACTIVITY" receipt with its working open, instead of
     below the tiles. A skill tile replaces it; the receipt returns when the tile is tapped again or Back is tapped.
   - Nothing to inspect (summary-only, no exercise detail, error): the workout takes both columns, one column of text capped
     at about 700.
   - Portrait: one detail pane beside the list (554 / 359 / 304). D and E slide in within that pane, with Back in the pane's
     own top row. The list stays.
   - 13" portrait at 554: tiles go three across by themselves (554 - 18 >= 3 x 135 + 12).
   - No Back row on this pane: the list is still there.
5. **Code.** M. Give the pane `.id(workout.id)`: the view keeps the workout it was opened for (`openedSummary` :544,
   `originScope` :557, `viewModel` :558), so a new selection would otherwise keep showing the old one. Replace the
   nested `NavigationLink`s by an "inspect" action passed in; the iPhone supplies a push, the iPad a selection. Side padding
   and maxWidth become parameters. Hero, tiles, rows and badges are `private` in this file, so the pane view goes in the same
   file or those lose `private`. Home and the skill page keep opening it as today.
6. **Demo.** As A, then tap "Full body" (five exercises, one with a receipt), "Leg day" (Assault Bike with "Same
   activity?") or "Walking" (Health only, 33 min). Summary-only and error states: none.

---

## D. Skill sources ("XP SOURCES")

1. **Name and route.** The skill's name, e.g. "BACK". `PhoneWorkoutSkillSourcesScreen` PhoneAdventureLogScreen.swift:1299-1365,
   card :1370-1442. Reached by a skill tile on the workout page.
2. **Shows.** Back; hero "SKILL", skill name, "FROM 2 OF 5 EXERCISES" or "FROM THIS ACTIVITY", XP badge "+156"; "XP
   SOURCES" / "LARGEST FIRST"; a card per source: picture 42, title, "1 SET, 72% OF BACK" / "ACTIVITY, 6% OF BACK" / "BONUS,
   11% OF BACK", badge. Chevron only on exercises, which open E. Green edge on muscle memory; bonus and unowned activity
   cards open nothing. Ids `phone.workout.skill-sources`, `phone.workout.skill-source.exercise-<n>` etc.
3. **iPhone-shaped.** maxWidth 700 (:1352), padding 12 (:1353), its own push (depth 2).
4. **iPad.** Fills the inspector pane in landscape, with the tapped tile highlighted in the middle pane. Tapping an exercise
   source swaps the inspector to that exercise and highlights its row; the inspector then shows Back to the sources. In
   portrait it slides in inside the detail pane. No empty state is needed: a tile exists only where there is XP.
5. **Code.** S. The card and hero are reusable; the exercise link becomes the same "inspect" action as C.
6. **Demo.** As A, tap "Full body", tap the Back tile (156). Add `--ironroad-skill-sources-review` for bonus and unowned
   activity cards (186).

---

## E. Exercise page

1. **Name and route.** The exercise, e.g. "DEADLIFT". `PhoneExerciseDetailScreen` PhoneAdventureLogScreen.swift:1201-1295; set
   row :1444-1501. Reached from an exercise row, a source card or a new-best card.
2. **Shows.** Back; hero "EXERCISE 3", title, "1 SET" / "3 SETS", badge; "NEW BEST" card if it set one; "XP GAINED" / "SKILL
   SPLIT" tiles, not tappable (empty: "This exercise has no saved per-skill split." / "No skill XP was awarded for this
   exercise."); "SETS" / "TAP FOR XP SOURCE"; set rows: number in a 40 pt box, "100 kg  ×  5", "NORMAL" (set type), "NEW BEST",
   badge "+112 XP" / "NO XP AWARDED" / "NOT SCORED", chevron. Empty: "NO SET DETAIL", "No sets were stored for this exercise."
3. **iPhone-shaped.** maxWidth 700 (:1283), padding 12 (:1284), a push; each set is another push.
4. **iPad.** The inspector's normal content, landscape 425 / 361. All sets are listed. Tapping a set opens it in place under
   its own row (F); tapping again closes it; one open at a time. In portrait it slides into the detail pane with the pane's
   Back. Default on open: the workout's first exercise, no set open; from a new-best card, that set open.
5. **Code.** M: set rows change from links to expanding rows on iPad; `openSetIndex` goes in `LogNavigation`.
6. **Demo.** As A, "Full body", then any exercise. New best: add `--ironroad-new-best-review`, open Deadlift.

---

## F. Set page

1. **Name and route.** "Set 1". `PhoneSetDetailScreen` PhoneAdventureLogScreen.swift:1503-1561; metrics `PhoneSetMetricPanel`
   :1563-1624. Reached from a set row; the fourth or fifth page deep today.
2. **Shows.** Back; hero "SET 1", exercise title, "100 kg  ×  5"; new-best card; "SET METRICS" / "AS RECORDED" tiles: SET TYPE,
   WEIGHT, REPETITIONS, DISTANCE, DURATION, RPE (only those recorded); "XP GAINED" / "EXACT SPLIT" tiles. Or "The set was
   scored, but no skill XP was awarded." or "SET NOT SCORED": "This set did not meet the scoring rules, so it awarded no XP."
3. **iPhone-shaped.** maxWidth 700 (:1549); a whole page for two or three facts already on the row above.
4. **iPad.** No page. The row opens downwards in the inspector and shows the same metrics panel and exact split, without the
   hero (its title, exercise and weight are on the row and in the hero above). Same words, same panels.
5. **Code.** S. Reuse `PhoneSetMetricPanel` and `PhoneAttributionPanel`. The iPhone page stays. On crossing below 700 pt with a
   set open, push it so the player's place holds.
6. **Demo.** As E, then tap a set.

---

## G. Activity receipt (embedded)

1. **Name and route.** `PhoneActivityReceiptView` PhoneActivityReceiptView.swift:11-273. Not a page: drawn under an exercise
   row, or as a Health workout's body.
2. **Shows.** TITLE 17 pt; fact rows (Time, Total time, Distance, Average speed, Average pace, Average power); an explanation
   such as "Scored from distance and time against this activity's reference pace."; "MEASURED" / "ESTIMATED FROM DURATION";
   bonus lines; per skill: icon 24, name, "Includes 40 muscle memory", "+N XP"; the fold "HOW THIS XP WAS WORKED OUT" (step
   lines, "Total", rounding notes); "Recorded in Hevy" / "Recorded in Apple Health" / "Recorded in Hevy and Apple Health, and
   counted once"; revisions "reason — 19 Sep 2026"; finds "Iron Frame Fragment × 1" / "Finds for this activity are still being
   decided." / "A loot box is waiting to be opened." / "No finds this time."; and the question card "Same activity?" "Hevy and
   Apple Health both recorded something like this. It counts once until you choose." with "Same" and "Separate".
3. **iPhone-shaped.** The working is folded under a Hevy exercise and open on an activity's own page. Text at 9-12 pt in the
   system font (:41-173, :190, :211): small on a phone, too small at iPad viewing distance.
4. **iPad.**
   - Under a Hevy exercise: stays directly under its row (decision 6). The working fold is closed there for lack of room
     and may be open on iPad when its pane is 420 or wider; in 361 or narrower leave it closed.
   - Health workout: in the inspector, working open.
   - Where its own pane is 540 or wider (13" portrait, or the two-column form): facts and credits left, working right.
   - Reading sizes: nothing under 13 pt.
   - The question card stays inside the receipt.
5. **Code.** S. One width test for the two-column form; font sizes. Font changes must respect the typography allowlist.
6. **Demo.** As A: "Full body" (Rowing receipt under its exercise), "Walking" (own page), "Leg day" (question card).

---

## H. Lifts tab

1. **Name and route.** "Lifts". `PhoneLogLiftsSection` PhoneLogLiftsSection.swift:158-325; row `PhoneLiftRowContent`
   PhoneSkillLiftsSection.swift:158-231; data `PhoneLogLiftsViewModel` :20-130 (one request per lifting skill).
2. **Shows.** One stone card: optional "Still counting your older Hevy history." / "Older Hevy history couldn't be read yet;
   counts may be low."; "12 LIFTS DONE"; search field "Search lifts" with magnifier and clear button; "Some lifts couldn't be
   loaded." in orange; rows, most-done first: picture 46 (dashed box if none), name, small scroll if it advances an open
   diary task, skill, "best 112.5 kg" / "Best: bodyweight", count over "TIMES".
   States: "Reading your lifts…"; "LIFTS UNAVAILABLE" / "Your lifts couldn't be loaded. Try again shortly." / "TRY AGAIN" (also
   shown when not connected); "You haven't logged a lift yet."; "No lifts match “bench”."
   Ids `phone.log.lifts`, `phone.log.lifts.lift.<key>`, `phone.log.lifts.search`, `.search.field`, `.search.clear`,
   `phone.log.lifts.no-match`.
3. **iPhone-shaped.** All rows are one `List` cell (PhoneAdventureLogScreen.swift:123), opened by a Button and `selectedLift`
   because several links in one cell fire together (PhoneLogLiftsSection.swift:283-294). The count and search scroll away.
4. **iPad.**
   - Landscape: list 372 / 330 | record cards 425 / 361 | HISTORY 425 / 361 as its own full-height column.
   - Portrait: list | record, with HISTORY beneath the cards.
   - The count, any status line and the search field stay pinned at the top of the list; only rows scroll.
   - Tap a lift: record and history change; the row takes the selected border. Most-done lift selected on open.
   - Typing in search filters the list only; the record on show stays, even if its row is filtered out.
   - With no match, the list shows its line and the record stays.
5. **Code.** M. Split rows out so each is its own row (needed for selection, hover and arrow keys). Move `query` and the view
   model to the shared state. Reuse `PhoneLiftRowContent`. Not-connected should use `PhoneConnectPrompt`, as Workouts does.
6. **Demo.** `--ironroad-ui-smoke --ironroad-diaries-review-lifts` (standalone, outside the shell). Inside the shell with
   sample lifts: none (the receipts demo has no lift data, so its Lifts tab shows a failure).

---

## I. Lift record

1. **Name and route.** The lift, e.g. "BENCH PRESS". `PhoneLiftRecordScreen` PhoneLiftRecordScreen.swift:11-379. From the Lifts
   tab, and from Skills > a skill > its lifts.
2. **Shows.** Back; hero: picture about 56, NAME, "CHEST · SINCE 14 JAN 2021"; "LIFETIME COUNT": TIMES, SETS, REPS; "Next: your
   500th Bench Press", "488 to go", bar; two tiles "BEST E1RM" ("Estimated from working sets", or "Best: bodyweight") and
   "LIFETIME VOLUME" ("12.5 t", "Weight × reps, every working set"); a "counts towards" card (scroll icon, "Barbell · Hard" and
   the task's text) only when it advances an open task; "MILESTONES" ("100th Bench Press" and date); "HISTORY": date, "15 kg ×
   20  ·  15 kg × 18", "New best · 110 → 116.7 kg estimated 1RM". History states "Reading your history…", "Your history couldn't
   be loaded. Try again shortly." with "TRY AGAIN".
3. **iPhone-shaped.** maxWidth 560 (:52); padding 14/12; text at 9-13 pt; HISTORY below everything, so it is several screens down.
4. **iPad.** Landscape: cards in the middle pane, HISTORY in the third, both visible at once. Portrait: one column, HISTORY last.
   Picture at 64. Nothing in it is tappable today except TRY AGAIN; keep it so.
5. **Code.** S-M. Split the body into "cards" and "history" views; the iPhone page stacks them. Give the pane `.id(record.key)`:
   history reloads only on a connection change (:20-21, :67), so another lift's history would otherwise stay under the new
   name. The same split serves the Skills family, which should reuse it.
6. **Demo.** `--ironroad-ui-smoke --ironroad-lift-history-review` (Drag Curl, two workouts of history). With the lifts demo, the
   environment variable `IRONROAD_LIFTS_REVIEW_PUSH_KEY=bench press` opens a record (its history fails: no server).

---

## J. Collections tab

1. **Name and route.** "Collections". `PhoneLogCollections` PhoneLogCollections.swift:8-51; items `PhoneItemLogSection`
   PhoneItemLogScreen.swift:10-62; pets `PhonePetsSection` PhonePetsScreen.swift:6-44.
2. **Shows.**
   - "ITEM COLLECTION" with icon 30; "5 / 85 COLLECTED" and a bar. Groups in order, each with "2/14"-style counts: WORKOUTS,
     MONSTERS, CLUES, VISITORS, PETS. From the content file: 33 workout, 28 monster, 3 clue, 6 visitor and 15 pet places = 85;
     seven more workout places appear only once found, so up to 92.
   - Item card: art 52 high in an inset, name or "??", pill "×4", gold outline when found. Unfound: dark silhouette, disabled.
   - "PETS": "3 / 15 COLLECTED" and a bar; "Showing Chest pet on the Skills screen" or "Tap a pet you have found to show it on the
     Skills screen."; 15 cards: art 52, "Chest pet" or "??", skill, pill "ACTIVE" / "FOUND" / "12% by now" / "Under 1% by now".
   - Notes per section, each with a spinner or "Try again":
     - "Connect to your server to see your item log." / "...to see your pets."
     - "Your item log isn't available yet." / "Your pets can't be shown here yet."
     - "Reading your item log…" / "Reading your pets…"
     - "Your item log couldn't be loaded. Check the connection and try again." / "Your pets couldn't be loaded. ..."
     - stale: "Your item log couldn't refresh. Showing the last one read." / "Your pets couldn't refresh. Showing the last ones read."
   - Ids `phone.item-log.screen`, `phone.item-log.<id>`, `phone.pets.screen`, `phone.pets.<skill>`.
3. **iPhone-shaped.** Always three columns (PhoneItemLogScreen.swift:51, PhonePetsScreen.swift:14): at 1246 pt each card would be about
   400 pt wide around 52 pt of art. Pets sit below about 30 rows of items. A tap replaces the whole Log page.
4. **iPad.** Cards adaptive, about 96-120 pt wide, art 64.
   - Landscape: ITEM COLLECTION left, about 60% (13": 742, six to seven across; 11": 640, five to six). PETS right, about 40% (13": 492, four
     across, so all fifteen show without scrolling; 11": 424, four). Each scrolls on its own; each heading, count and bar stays
     pinned.
   - 13" portrait: items above pets, seven to eight across. 11" and mini portrait: the same, five to six across.
   - Keep the item groups and their order; keep the PETS group in the item collection (see the question in 19).
   - Tap a found card: K or L. Unfound cards do nothing, as now.
   - Never one empty side: if one store is missing, the other takes the page (LogCollections rule: "never empty when a store is
     missing").
5. **Code.** M. Column count from width; two scroll views in landscape; pinned headers; refresh still refreshes both stores.
   Reuse `PhoneItemLogCard`, `PhonePetCard`, `PhoneCollectionSection`, `PhoneCollectionNote` as they are.
6. **Demo.** Items: `--ironroad-ui-smoke --ironroad-demo-item-log` (five found; standalone; its pets part reads "Your pets can't be shown
   here yet."). Pets filled in: none.

---

## K. Found item

1. **Name and route.** The item's name. `PhoneItemLogDetail` PhoneItemLogScreen.swift:126-137, shown by `collectionDetail`
   PhoneLogCollections.swift:93-106 (id `phone.adventure-log.collection.detail`).
2. **Shows.** Back, item name 20 pt, art 110, "Found 4 times" / "Found 1 time". Nothing else.
3. **iPhone-shaped.** A whole page for one picture and one line; art 110.
4. **iPad.** A small stone card drawn inside the page beside the tapped card (about 260 pt wide, art 128, name, "Found 4 times"),
   bronze outline, the tapped card highlighted. The grid stays visible and usable; tapping another card moves it; a tap elsewhere,
   its close mark or Esc closes it. Not a system popover or sheet (0.3 item 3). Near an edge it opens to the other side.
   Simpler fallback: today's `inFrameDetail` limited to the items pane.
5. **Code.** S. Place it with an anchor preference in the collections pane. `PhoneItemLogDetail` is reusable with the art size passed in.
6. **Demo.** As J (items), then tap a found card.

---

## L. Found pet

1. **Name and route.** "Chest pet". `PhonePetDetail` PhonePetsScreen.swift:104-131; same presenter as K.
2. **Shows.** Back, name, art 110 with the paw mark, "Found 12 September 2026", gold button "Show on the Skills screen" or "Stop showing on
   the Skills screen". The button acts and closes.
3. **iPhone-shaped.** Whole page for one button.
4. **iPad.** The same stone card as K, beside the pet, with the button in it. The "Showing Chest pet on the Skills screen" line and the ACTIVE
   pill change in view behind it. A long press or right click on a found pet offers the same action in a context menu.
5. **Code.** S. Reusable as it is.
6. **Demo.** None: no launch argument seeds pets.

---

## M. Loot box

1. **Name and route.** "LOOT BOX". Modifier `sealedRewardDetail` on the Log page (PhoneAdventureLogScreen.swift:144, id
   `phone.adventure-log.drop`); `PhoneSealedRewardPanel` and `PhoneSealedRewardPage` PhoneSealedRewardPanel.swift:42-145; the chest
   `PhoneSealedRewardView` PhoneSealedRewardView.swift:47-412. Reached by OPEN on a workout's loot strip. The bag's clue casket
   ("CLUE CASKET") uses the same page from Inventory.
2. **Shows.** Back and the workout's name; framed heading; the shut chest; "Sealed. Tap to open." and "OPEN"; "Opening…"; the lid lifts and
   items rise with "NEW" pills, names and "× 2"; "Opened"; "Added to your inventory." with any boost lines, or "Already opened. These
   items are in your inventory." or "Nothing inside."; "TAKE ALL".
   - Failures ("Still sealed"): "To open drops, reconnect with a full setup code in Settings → Connection."; "This workout's Energy
     result isn't final yet. Try again in a moment."; "This workout is no longer on the server, so its drop can't be opened.";
     "Couldn't open this drop. Please try again."
   - Common loot (`PhoneCommonDropReceipt`, PhoneSealedRewardView.swift:445-490): no chest; "ITEMS FOUND", rows with icon 42, NAME, "× 1",
     "TAKE ALL", and a two-second notice at the top.
   - Back while it is opening leaves at once; the opened chest returns by itself when the answer arrives, and several can queue.
     This is the only screen that shows what came out.
3. **iPhone-shaped.** maxWidth 620 (PhoneSealedRewardPanel.swift:131); height from GeometryReader (:123); 32 pt bottom padding for the
   floating resource bar (:142); chest 96-260 pt, items 104 wide in rows 128 high (RewardCasketLayout.swift:15-30). It covers the whole
   Log, and the list beneath takes no touches.
4. **iPad.**
   - OPEN selects that workout and shows the chest over the detail and inspector columns, centred, at most 620 wide; over the
     detail pane in portrait. The list stays visible and live.
   - Choosing another workout while the chest is shut or open counts as Back. While it is opening, the answer still brings the
     chest back, as today.
   - TAKE ALL returns to that workout's detail; the loot strip has gone from its row.
   - The opening animation itself does not change.
   - Keep chest art at whole multiples; do not enlarge beyond the current 260 maximum.
5. **Code.** M. Move `drop` and `unseen` out of the views (0.6). Attach the modifier to the detail area, not the page, and make its
   "covers everything" behaviour an option. Drop the 32 pt bottom padding in the iPad shell. The view and its opening logic
   (`SealedRewardOpening`) are unchanged.
6. **Demo.** `--ironroad-ui-smoke --ironroad-demo-drop-log` (optional `--ironroad-demo-drop-delay=5` to hold "Opening…"). Common and mixed
   loot: `--ironroad-ui-smoke --ironroad-common-drop-proof --common-drop-mode log-common` (or `log-mixed`), then "Show workout". Opened chest,
   still: `--ironroad-ui-smoke --ironroad-sealed-reward-review`. All outside the shell.

---

## N. Loading, not connected, error, empty and stale

| State | Words today | View |
|---|---|---|
| Loading | spinner, "READING THE LOG..." | `PhoneLogLoadingPanel` PhoneAdventureLogScreen.swift:1915 |
| Not connected | padlock 64, "NOT CONNECTED", "CONNECT" (goes to Settings > Connection) | `PhoneConnectPrompt` |
| Error | "LOG UNAVAILABLE", the reason, "TRY AGAIN" | `PhoneLogMessagePanel` :1963 |
| Empty | "NO WORKOUTS YET", "Complete a workout and it will appear here." | same |
| Stale | orange "SHOWING LAST LOADED RESULTS" and the reason | `PhoneLogStatusBanner` :1937 |

iPad: when there is no list, show no empty panes. One stone panel, at most about 480 pt wide, centred in the page beneath the switch. Stale: the
banner sits at the top of the list pane, not across the page. An error for a single workout shows in the detail pane; the list stays.
Code: S. Demo: loading, `--ironroad-ui-smoke --ironroad-demo-log` (inferred from the code: no refresh runs, so it stays on "READING THE LOG...";
its Collections tab shows the not-connected notes). Error and empty: none.

---

## 15. Pointer, keyboard and touch

- Hover: a light stone highlight on list rows, tiles, exercise and set rows, found cards.
- Up / Down: move the selection in the list on show. Left / Right not needed.
- Cmd-F: search field on Lifts. Cmd-R: refresh. Esc: close the item/pet card, or leave a shut or open chest.
- Right click or long press on a workout: "Delete", the same action as the swipe. It has no confirmation today, so keep it away
  from the first position under the pointer. Adding a confirmation would be a new behaviour; not proposed here.
- Right click on a found pet: "Show on the Skills screen" / "Stop showing on the Skills screen".
- Drag and drop: nothing useful in this family.

## 16. Build order and effort

1. `LogNavigation` lifted out, iPhone unchanged on it (M). Everything else depends on it.
2. iPad container: switch, panes, selection, states (L).
3. Workout pane and inspector: C (M), D (S), E (M), F inline (S), G sizes and two columns (S).
4. Lifts: H (M), I split (S-M).
5. Collections: J (M), K and L (S).
6. Chest: M (M).
7. iPad UI tests for each.

Reusable as they are: `PhoneWorkoutRow`, `PhoneWorkoutDropButton`, the hero, tile, badge and section parts (private to the file),
`PhoneNewBestCard`, `PhoneActivityReceiptView`, `PhoneLiftRowContent`, `PhoneItemLogCard`, `PhonePetCard`, `PhoneItemLogDetail`,
`PhonePetDetail`, `PhoneSealedRewardView`, and every view model and store.

## 17. Demo launch arguments

DEBUG simulator builds only. The app target is iPhone-only today (18.12), so an iPad run full size needs that setting changed first.

| To see | Arguments |
|---|---|
| Log list, workout, skill, exercise, set, receipt, in the real shell | `--ironroad-ui-smoke --ironroad-demo-activity-receipts --ironroad-demo-log` |
| Same, as the UI tests do it | `--ironroad-ui-smoke --ironroad-demo-activity-receipts`, then tap LOG |
| plus a Deadlift new best | add `--ironroad-new-best-review` |
| plus every kind of XP source on Back | add `--ironroad-skill-sources-review` |
| plus a -106 Energy cost | add `--ironroad-energy-debt-review` |
| Loot strips and opening | `--ironroad-ui-smoke --ironroad-demo-drop-log` [`--ironroad-demo-drop-delay=5`] |
| Common / mixed loot | `--ironroad-ui-smoke --ironroad-common-drop-proof --common-drop-mode log-common` (or `log-mixed`) |
| Opened chest | `--ironroad-ui-smoke --ironroad-sealed-reward-review` |
| Lifts list | `--ironroad-ui-smoke --ironroad-diaries-review-lifts` |
| Lift record with history | `--ironroad-ui-smoke --ironroad-lift-history-review` |
| Item collection and a found item | `--ironroad-ui-smoke --ironroad-demo-item-log` |
| Loading | `--ironroad-ui-smoke --ironroad-demo-log` |
| Pets filled, found pet, error, empty, lifts inside the shell | none |

Do not tap LOG after using `--ironroad-demo-log`: a second tap on an open tab closes it (Apps/Shared/Orchestration/ShellOverlayPresentation.swift).
Only the first row group runs inside the shell. To photograph an iPad Log with lifts, loot, items and pets together, a builder should extend the
receipts fixture to seed all of them.

## 18. Problems

1. State lost at 700 pt: PhoneAdventureLogScreen.swift:39-42 and :98; PhoneLogLiftsSection.swift:165; PhoneSealedRewardPanel.swift:65. The worst case is a chest
   mid-opening, whose contents are shown only once.
2. Stale workout in a pane: PhoneAdventureLogScreen.swift:539-586 keeps the workout it was opened for. Needs `.id(workout.id)`.
3. Stale lift history in a pane: PhoneLiftRecordScreen.swift:20-21, 67. Needs `.id(record.key)`.
4. A Back row that goes nowhere: `phoneShellNavigationDepth` (WorldMap/PhoneShellNavigationDepth.swift:48-81) adds one to any page it wraps. Do not use it on a
   permanent pane.
5. Whole-page takeovers: PhoneAdventureLogScreen.swift:143-145 covers the switch and list.
6. Space left for the floating resource bar: WorldMap/PhoneShellOverlay.swift:217 and PhoneSealedRewardPanel.swift:142. A gap once resources move to the top strip.
7. Three fixed columns: PhoneItemLogScreen.swift:51, PhonePetsScreen.swift:14. Capped columns: PhoneAdventureLogScreen.swift:613, 1283, 1352, 1549 (700), PhoneLiftRecordScreen.swift:52
   (560), PhoneSealedRewardPanel.swift:131 (620). Up to half the page would be blank.
8. Text at 8-13 pt in the system font: PhoneActivityReceiptView.swift:41-173, PhoneLiftRecordScreen.swift, PhoneSkillLiftsSection.swift:175-207.
9. Icon sizes that blur at @2x: 42, 46, 54, 29 (0.5).
10. All lifts are one list cell: PhoneAdventureLogScreen.swift:123, PhoneLogLiftsSection.swift:283-294. No per-row selection until split.
11. A system popover for items or pets would pass the scan but break the owner's in-panel rule (0.3 item 3).
12. The app target is iPhone-only and portrait-only: Ironroad.xcodeproj/project.pbxproj:3844, 3911 (`TARGETED_DEVICE_FAMILY = 1`), 3836, 3903 (orientations). Generated from
    project.yml:101-102, so change it there.
13. iPhone truths in UI tests (0.4): pets below items; list under a chest takes no touches.
14. Delete has no confirmation (PhoneAdventureLogScreen.swift:348-358); in panes the deleted workout may be the one on show.
15. Lifts when not connected reads "LIFTS UNAVAILABLE" and offers TRY AGAIN, not the connect prompt (PhoneLogLiftsSection.swift:75-79, 180). True on iPhone today too.

## 19. Question for the owner

The item collection already has a PETS group (PhoneItemLogScreen.swift:40, Sources/IronroadCore/ItemLog.swift `petSlots`) with the same fifteen pets as the Pets
section. On iPhone they are far apart; side by side on iPad both are in view. Keep both? These notes assume yes, since removing one changes what the screen says.
