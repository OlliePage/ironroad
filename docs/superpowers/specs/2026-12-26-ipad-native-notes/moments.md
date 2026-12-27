# Moments that take over the screen, and fights

Read from the code at commit `cb8044f44` (26 December 2026). Nothing was built, run or changed: sizes marked "today" come from the source, and every iPad size is a recommendation nobody has yet seen on a device. File paths are inside `/Users/olliepage/Developer/ironroad/Apps/iOS/` unless a longer path is given.

## 1. Read this first

### What a player can reach

| Screen | In the released app? |
|---|---|
| Kinetic Forge, workout result, stats update, fading warning, "not connected" and "unavailable" results | Yes |
| Loot box and clue casket, everyday items list | Yes |
| Diary celebrations and the diary reward chest | Yes |
| Banners, small toasts, waiting banner, bell panel | Yes |
| New bests | Yes |
| Fight, encounter card, endings, food and potions panel | **No** |

Fights and the map are closed. `previewsWorld` (`PhoneRootScreen.swift:62-69`) is always false in a release build. In a DEBUG build it is true only with `--ironroad-demo-world` or `--ironroad-demo-fight`. A player sees the closed gate picture instead (`PhoneClosedWorldView`), and the Map tab is greyed out.

### Does the frame hold

Mostly. Three things to add.

1. **The moments are not pages.** The result, forge and diary celebration are full-screen covers over the whole shell. They should keep the whole window on iPad, rail and top strip included. Design them at window size (1376x1032, 1210x834, 1032x1376, 834x1210, 744x1133), not page size.
2. **A fight changes the shell.** On iPhone the top rail disappears and the bottom rail becomes Inventory, Home, Log, Settings (`ShellDestination.bottomRow(inFight:)`), and the four resources are hidden (`ShellChrome.swift`, `inFight ? .hidden`). On iPad the left rail should swap to those same four tabs, and the top strip should go so the fight has its height.
3. **Swapping shells must not rebuild the covers.** The covers, banners and tasks all hang on `shellPresentation` (`PhoneRootScreen.swift:298-600`). If the 700 pt switch replaces that whole view, an open result or celebration is dismissed when the window is resized. Put the iPhone-or-iPad choice inside the `ZStack`, and leave the covers and banners attached outside it.

Two basics the build needs before any of this shows natively:

- The app target is iPhone only: `project.yml:102` (`TARGETED_DEVICE_FAMILY: 1`) and portrait only (`:101`). It needs `"1,2"` and an iPad orientation list. The two notification extensions are also iPhone only (`project.yml:183`, `:221`), and they draw the parchment level-up notice.
- iPads have no vibration motor. The diary bursts, chest opening, forge strikes and level-up banners all carry a tap in the hand. The screens still work, but on iPad the picture (and the sound, if the player has turned it on) carries the moment alone. Do not add anything for this.

### Rules that hold for every screen here

- Text keeps its present point sizes. Extra room becomes columns, open sections and bigger pictures, never bigger text.
- Pixel art grows in whole steps. Useful sizes on an iPad (2 device pixels to a point):

| Art | Source | Good sizes |
|---|---|---|
| Diary crest | 36 cells | scale 4 = 144 pt, 5 = 180, 6 = 216, 7 = 252, 8 = 288 |
| Forge scene | 1024x1536 px | **512x768 pt is exactly one to one** |
| Loot casket | 1254 px closed, 1024 px open and lit | anything to about 500 pt stays sharp |
| Traveller in a fight | 67x156 px | 156, 234, 312, 390, 468 pt tall |

- Buttons are capped at about 360 pt. Reading text is capped at about 520 pt.
- Keyboard, where a screen has the action: Return or Space = the main button, Escape = Close or the cross. No other shortcuts are needed.
- No accessibility work is proposed. Keep every `accessibilityIdentifier` named below.

---

## 2. Workout result

**Player's name for it:** the workout result ("Close" in the bar, no title).
**View:** `PhoneWorkoutOutcomeScreen` (`PhoneWorkoutOutcomeScreen.swift:15`), shown as a cover at `PhoneRootScreen.swift:531`.
**Reached from:** a result banner; a row in the bell panel; "Oldest" on the waiting banner; launching with exactly one unseen result; a tapped notification.

### What it shows

The flow has up to three steps: the forge (section 3), the result, then the drop on its own page (section 4).

Result with raised levels, top to bottom:

1. Bar: **Close** (left).
2. **SKILLS GROWN** (23 pt), then cards in two columns. Each card: icon 38 pt, skill name 19 pt, `12 → 13` at 34 pt, `+1 LEVEL` or `+2 LEVELS` 16 pt. A green edge marks a muscle memory boost.
3. Fold **WORKOUT XP BY SKILL** (older results: **SKILL XP**), closed when levels rose. Rows: icon, skill, `+412 XP`.
4. Bonus weekend line, when there was one.
5. Fold **WORKOUT DETAILS**, closed. Inside: **RECORDED SKILL CHANGES**, rows such as `Chest`, `Level 12 → 13`, `Total XP a → b (+n)`; or `Current Stats did not change.`; then the Kinetics pouch.
6. Workout name 13 pt, date 12 pt.
7. Buttons: **Continue** while a drop is waiting, otherwise the stored action (for example "View levels"). **Next** as well if another result is unseen.

Result with no raised level: a header card comes first (icon 64 pt in a circle, title 28 pt, one line 15 pt), the XP list starts open, and the parts appear in three steps 650 ms apart. **Skip** in the bar ends that wait.

Other states:

| State | Shows |
|---|---|
| Stats update (`:317`) | Header card, **RECORDED SKILL CHANGES**, `Stats as of …`, buttons |
| Fading warning (`:340`) | Header card, the assumption line (for example "Unless you practise, by Saturday:"), forecast rows, `Recorded …`, `Forecast for …`, buttons |
| Not connected (`:262`) | The notification's own title and line, "Connect to view the full result", "Connect to your Ironroad server to see the full workout.", **Open Adventure Log** |
| Unavailable (`:268`) | "Outcome unavailable", "Ironroad couldn't find this outcome on the connected server.", **Open Adventure Log** |

There is no loading state: the result is already on the phone when this opens.

Settled by Ollie, and kept here:

- 10 October 2026: nothing above the level-up cards, no combined headline, and the XP list folded when levels rose.
- 4 October 2026: the drop sits on its own page, because a tester could not find the loot box at the foot of a long result.

### What makes it iPhone-shaped

- One column, `maxWidth: 620` (`:237`, `:309`, `:332`, `:359`); 560 for the fallback (`:653`).
- Two cards across, fixed (`:517`).
- Two folds that exist only to save height (`:464`, `:550`).
- The drop pushed as a second page (`:120`, `:211`).
- The chest celebrates only if that page is showing: `rewardScreenEventID == outcome.id` (`:392`).

### iPad layout

Full window. Content up to 1180 pt wide, centred, 24 pt margins, 20 pt between columns. Two columns when the content is about 780 pt or wider, which covers everything except the mini in portrait and narrower windows.

**Landscape** (13": 700 + 440; 11": 700 + 440)

| Left, about 60% | Right, about 40% |
|---|---|
| Header card (only without a raised level) | The drop: the chest at 260 to 300 pt, sealed, tappable at once |
| SKILLS GROWN, 3 cards across (4 above 760 pt) | WORKOUT DETAILS, open |
| XP BY SKILL, open, in two columns of rows | Workout name, date |
| Bonus weekend line | The action button and Next, pinned at the foot |

- Each column scrolls on its own only if it is too tall. A usual result (3 to 6 raised skills) should fit with no scrolling.
- With no drop, the right column starts with WORKOUT DETAILS.
- With a drop, "Continue" is not needed: the chest is on show, and TAKE ALL closes the screen as it does today. Close still leaves the drop sealed for later.
- Tapping a card does nothing, as today.

**Portrait** (13": 600 + 364; 11": 440 + 326): the same two columns, 2 cards across, XP rows in one column, chest 220 to 260 pt.

**Mini portrait and anything narrower than about 820 pt:** today's single 620 pt column, with the drop as the next page.

**Stats update and fading warning:** header card left, changes right, in the same two columns. **Not connected and unavailable:** one centred card, 560 pt at most, in the middle of the window.

### Code changes: L

- Split `canonical` into a left and a right column view, with the present parts reused as they are: `levelRewards`, `skillAwards`, `progressionFacts`, `outcomeActions`.
- Give `levelRewards` a column count from its width.
- In two columns, draw the section contents without `PhoneFoldSection`; do not change what the folds remember.
- Change the "is the chest on screen" test (`:392`) to "the result is showing two columns, or the drop page is open".
- Keep one `PhoneSealedRewardView` for the drop as the width changes. See the replay problem in section 4.
- `sealedReward`, `rewardScreenEventID`, `revealPhase` and the two fold flags are `@State` here and survive a resize while the view stays the same view.
- If the player is on the drop page when the window widens, clear `rewardScreenEventID` and show the chest in the right column.

### Showing it

- Everyday result with a drop, no raised levels: `--ironroad-ui-smoke --ironroad-common-drop-proof --common-drop-mode mixed`, then tap "Show workout". Other modes: `common`, `clue`, `unknown`, `duplicate`, `fail-retry`, `background`, `account`. The test panel along the foot is not part of the app.
- Raised level (Chest 1 to 4), no drop: `--ironroad-ui-smoke --ironroad-demo-bundled-worlds=dev --ironroad-demo-connection-backlog`, then Settings, Connection, connect, tap the bell on the waiting banner, tap a row.
- Small result: `--ironroad-demo-workout-xp`, wait 3 seconds, tap the toast. Set `IRONROAD_XP_TOAST_REVIEW_SECONDS=60` to have time.
- Stats update, fading warning, not connected, unavailable: none.
- No launch shows several raised levels together with a drop, which is the case this layout is for. A builder should add one.

---

## 3. The Kinetic Forge

**Player's name:** The Kinetic Forge (bar title).
**View:** `PhoneKineticsForgeView` (`PhoneKineticsForgeView.swift:6`), the first step of a result that earned Kinetics and has not been seen. **Skip** in the bar leaves it.

### What it shows

1. Headline 31 pt: "Your effort, ready to forge", then "Effort, made metal", then "Made to carry you" (or "Every spark counts" when no whole Kinetic was made).
2. "Workout complete", later "At the forge".
3. XP counted up at 44 pt, "workout XP earned".
4. Skills in three columns: name and `+N`.
5. The forge scene: XP pours in, the hammer strikes three times, coins appear.
6. `+N` at 58 pt, "Kinetics forged" (or "Effort carried forward", "Nothing lost. Your next Kinetic is closer.").
7. "Your pouch", `a → b`, a bar, `x / 4,000 XP towards the next Kinetic`.
8. Button: **Forge your effort**, then **Forging…**, then **View rewards**.

### What makes it iPhone-shaped

- Width capped at 480 and height at least 700 (`:30-31`), all drawn as one tall stack.
- Scale is width / 402 (`:94`), so sizes land between whole pixels.
- The scene fades out only at top and bottom (`:104-106`). On a wide window it has hard left and right edges against the background.
- The pour uses fixed distances: lanes 42 and 105 pt apart, starting 240 pt down (`:113`, `:383-384`). They do not grow with the scene.

### iPad layout

**Landscape:** scene on the left, 512x768 pt (one image pixel to one device pixel), faded on all four sides. On the right a 420 pt column, vertically centred: headline, XP, skills grid, then the pouch and the button. The `+N` and its line replace the skills grid when the coins land. On an 11" screen the window is 834 pt tall, so the faded top and bottom of the scene run under the bar.

**Portrait:** the same 512x768 scene on top, the words below in a 480 pt column. Its top and bottom fade to nothing, so about 550 pt of it shows and the words can start over the faded part. On the mini, use today's stack.

Nothing scrolls. A tap anywhere does nothing; only the button and Skip act, as today.

### Code changes: M

- Split `composition` into the scene and the words. The timings (`ForgeMotion`, `PhoneForgeStage`) stay as they are.
- Pass the pour a scale. Add a left and right fade to the mask.
- The clock is `@State` in the view: keep the view the same across widths or the forge starts again.

### Showing it

`--ironroad-ui-smoke --ironroad-demo-forge`. Add `--ironroad-forge-time <seconds>` for a still, `--ironroad-forge-carry-proof` for the "carried forward" ending, or `--ironroad-forge-motion-proof` to play it through.

---

## 4. Loot box and clue casket

**Player's names:** Loot box, Clue casket. **View:** `PhoneSealedRewardView` (`PhoneSealedRewardView.swift:47`), in three places:

| Place | Where in code | Today |
|---|---|---|
| After a workout result | `PhoneWorkoutOutcomeScreen.swift:211` | Its own pushed page |
| Inventory, tapping a clue casket | `PhoneInventoryScreen.swift:235`, id `phone.inventory.casket` | Replaces the page, with Back |
| Log, tapping a workout's drop strip | `PhoneAdventureLogScreen.swift:144`, id `phone.adventure-log.drop` | Replaces the page, with Back |

### What it shows

1. Heading **LOOT BOX** or **CLUE CASKET** (22 pt).
2. The chest. Tapping it is the same as tapping OPEN.
3. Status 19 pt: "Sealed. Tap to open.", "Sealed. Open it from the Adventure Log.", "Opening…", "Opened" or "Still sealed".
4. **OPEN**.
5. If it fails, 13 pt: "Couldn't show what was inside. Check your inventory." or the Log's failure line, and the chest shakes.
6. Opening: the lid lifts, gold light, and each item rises to rest in a row above: picture up to 70 pt, NAME, `× 2`, and a **NEW** pill on a first find.
7. "Added to your inventory." (or "Already opened. These items are in your inventory.", "Nothing inside."), plus boost lines.
8. **TAKE ALL**. Without a connection the result page shows **Done** instead.

A drop with only everyday items shows no chest. It becomes a list (`PhoneCommonDropReceipt`, `:445`): **ITEMS FOUND**, one row per item, the result line, **TAKE ALL**, and a two-second toast at the top.

`RewardLightView.swift` draws the light inside the open chest. Every size in it is a fraction of its own frame, so it can be reused at any size.

### What makes it iPhone-shaped

- Chest at most 260 pt, or 68% of the width (`Apps/Shared/Orchestration/RewardCasketLayout.swift`, `min(width * 0.68, 260)`).
- Items at most 104 pt wide; up to 3 across, or 4 for seven or more.
- Page capped at 620 (`PhoneSealedRewardPanel.swift`, `.frame(maxWidth: 620)`; `PhoneWorkoutOutcomeScreen.swift:237`).
- Space left at the foot for the floating resource bar (`PhoneSealedRewardPanel.swift:142`), which the iPad does not have.
- **It can replay.** When the opening started, whether it finished and which drop it celebrated are `@State` inside the view (`:67-75`). If a resize builds a new view, `admitFreshOpen` (`:188`) treats the same drop as new and plays the opening and toast again.

### iPad layout

- **After a result:** in the result's right column (section 2), chest 260 to 300 pt. Below about 820 pt, today's page with the chest up to 360 pt.
- **Inventory and Log:** in that screen's detail pane, beside the grid or the list, not over it. The list stays visible and the tapped slot or row stays marked. Chest up to 360 pt; items up to 4 across. Back is not needed while the pane sits beside the list.
- **Everyday items:** in the same place, rows up to 520 pt wide. The toast stays inside that pane.
- TAKE ALL keeps its present size and sits centred under the chest. In a side pane it returns the pane to what it showed before.
- With seven or more items the item rows take the height first and the chest shrinks, as today.

### Code changes: M

- Give `RewardCasketLayout` a maximum chest size as a parameter: 260 stays the default, so iPhone and Watch do not change.
- Move the "already celebrated" marker from the view into `SealedRewardOpening`, which already outlives the view. This fixes the replay for every caller.
- Make the foot padding depend on the shell.
- `sealedRewardDetail` uses `inFrameDetail` (`WorldMap/PhoneShellNavigationDepth.swift`), which hides the page underneath. On iPad draw `PhoneSealedRewardPage` in the detail pane instead. Keep its queue of chests opened while another was on show.
- The Inventory and Log families own those panes. Agree one way to put a chest in them.

### Showing it

- Opened, still: `--ironroad-ui-smoke --ironroad-sealed-reward-review`
- Sealed, open, and the lid at any angle: `--ironroad-ui-smoke --ironroad-loot-casket-review` (optional `--loot-casket-progress=0.5`; `--loot-casket-animate` plays the visitor's version)
- In Inventory, and it opens: `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-review-art-slots --ironroad-review-casket-opens --ironroad-demo-inventory`, then tap the casket
- In the Log, and it opens: `--ironroad-ui-smoke --ironroad-demo-drop-log`, then tap the strip on "Leg day" (optional `--ironroad-demo-drop-delay=5`)
- Everyday items: `--ironroad-ui-smoke --ironroad-common-drop-proof --common-drop-mode common`; `log-common` and `log-mixed` for the Log version

---

## 5. Diary celebrations

**View:** `PhoneDiaryCelebrationView` (`PhoneDiaryCelebrationView.swift:22`), a cover at `PhoneRootScreen.swift:577`.
**Reached:** on its own, at the next quiet moment: after a result closes, when the app comes forward, or from a tapped diary notification. It never interrupts a fight, result, banner, bell panel, keyboard, visitor or system sheet.

Shared parts: a near-black dim over the whole window; a 44 pt stone cross at the top right that closes everything; the house bitmap font; a 390x844 stage in the original drawings. A tap jumps the page to its finished state.

### 5a. Task card (`:227`)

**Shows:** `THIS VISIT · LOWER BODY A`, with pips and `1 of 3` for several tasks; diary crest 72 pt; `ROAD DIARY · EASY`; a four-part bar with Easy, Medium, Hard, Elite; a checklist (small crest, task text struck through when done, `Barbell · Medium`, a 24 pt tick box, `4 of 6 medium · 2 more for the Standard Lamp` or `Medium tier complete`); a parchment box that types out "Well done! You have completed a medium task in the Barbell Diary."; `3 tasks ticked this visit`; **Skip all** and **Next**, or **Continue**; `TAP ANYWHERE TO CONTINUE` for a single task.

One to three tasks get a page each. More than three share one ticked card with "You have completed 5 diary tasks."

**iPhone-shaped:** the card is the window's width less 24 pt with no limit (`:310-311`), so 1352 pt wide on a 13" iPad. It hangs from `max(148, safeTop + 86)` (`:235`).

**iPad, both orientations:** a 560 pt card in the centre of the window. All rows show without scrolling, except when more than about ten are collapsed into one card. Buttons side by side, 260 pt each. The burst comes from the ticked box, as today. The dim hides the page behind, as today.

**Effort: S.** A width limit, a centred position, and the spark offsets already read the live positions of the box and crest.

### 5b. Tier, Elite and whole-diary celebration (`:557`)

**Shows, one after another over about 5 to 7 seconds:** `BARBELL DIARY` 17 pt; the crest dropping in at 144 pt (108 pt for a whole diary) with a glow and turning rays; the four-part bar, 300 pt wide, its part turning green as the first burst opens; more bursts; `MEDIUM COMPLETE` 45 pt gold, or `DIARY COMPLETE` 48 pt; a typed parchment box "Congratulations! You have completed all of the medium tasks in the Barbell Diary." (plus "You have now completed the Hills Diary in full."); `Last task: …`; `REWARD CHEST` over a shut chest 132 pt; **Continue** (54 pt, gold pulse); **See diary**.

"See diary" only moves on to the next page (`:953`). It does not open the diary. That is so on iPhone today and is not an iPad change.

**iPhone-shaped:**

- Chat box and buttons fill the window less 44 pt (`:602-606`), and a spacer pushes the buttons to the foot (`:599`). On a 13" portrait screen that leaves a gap of several hundred points above them.
- Bursts sit 45 to 115 pt from the crest (`DiaryFireworksPlan.swift`), so the show covers a small patch in the middle of a big window. The gold rain is one spark every 6 ms over the full width, about three and a half times thinner at 1376 pt.
- The show is built once per page (`:620`). Turn the iPad or resize mid-show and the sparks still come from the crest's old position.

**iPad landscape:** two halves.

- Left: kicker, crest at 252 pt (216 on 11"), bar 360 pt, headline. The fireworks centre on this crest and may cross the whole window.
- Right, a 480 pt column, vertically centred: parchment box, last task, REWARD CHEST with the chest at 200 pt, then the two buttons at 360 pt.
- Everything keeps its present order and timing.

**iPad portrait:** one centred column, 520 pt, vertically centred, crest 216 pt (180 on 11" and mini), chest 180 pt, buttons under the chest rather than at the window's foot.

**Effort: M to L.**

- Reuse `heroKicker`, `crest`, `heroBar`, `heroHeadline`, `heroChat`, `rewardChest` and `heroActions` in two stacks. Crest, wrap and chest sizes become inputs, and the crest's halo and rays (`+92`, `+220` pt) scale with the crest.
- Fireworks: multiply burst offsets, spark speeds and gravity by one factor, about `min(1.9, min(width / 390, height / 700))`. Leave spark size (4 to 6 pt), count and life alone. Shorten the rain's 6 ms gap by the same width factor, down to a floor of 2 ms.
- Key the saved show on page and window size (`:620`). Turning the iPad then moves the crest and the sparks together.
- Check the frame rate on the oldest supported iPad. The canvas is over four times the phone's area at 13".

### 5c. Reward chest (`PhoneDiaryRewardChestScreen.swift:20`)

Replaces the celebration when the player presses Continue. Ollie, 28 September 2026: "chest only. click continue. chest opens with items out of chest". Keep that step.

**Shows:** `IRONROAD` top left; `Barbell Diary · Medium`; **Barbell Diary rewards**; the chest 280 pt in a stage 402 pt high; "Your reward awaits."; **Open chest**, then **Opening…**; the lamp (and the Elite cosmetic) rises out; item names; "Added to your inventory."; **Continue**. If it fails: a shake, "Couldn't reach the server. Your reward waits in the diary.", **Continue**.

**iPhone-shaped:** the layout never grows past its phone size (`scale` is `min(1, …)`, `:272`); the button fills the window (`EventAction`, `PhoneRandomEventViews.swift:492`); and whether the chest has been opened is `@State` (`:33`), so a rebuilt view forgets it.

**iPad:** the whole window, centred, at 1.5 times: chest 420 pt, stage 603 pt, rewards 210 pt wide. On 11" landscape 1.2 times, which is what the height allows. Button 360 pt, directly under the text. `IRONROAD` moves in line with the cross, clear of the window buttons that iPadOS 26 puts at the top left of a resizable window.

**Effort: S to M.** Make the 1.0 limit an input, cap the action's width, and keep the view the same across widths. `hoodPixel` already rounds to whole pixels.

### 5d. Several diaries at once (`:966`)

**Shows:** `SEVERAL DIARIES ADVANCED` 38 pt; a stone row per diary, `Barbell · Easy`, with `Claimed` when done; "Added to your inventory." or the offline line; **Claim all**; **Continue**; one gold burst.

**iPhone-shaped:** rows and buttons fill the window; the buttons are pinned to its foot.

**iPad:** a centred 720 pt block, rows in two columns, buttons 360 pt below them. Portrait 11" and mini: one 520 pt column. **Effort: S.**

### Parts used by all four

- `DiaryCelebrationPixelArt.swift`: every sprite takes a whole-number `scale`, so all of it can be reused. `CelebrationButtonStyle` (`:393`) fills whatever width it is given.
- `DiaryFireworksView.swift`: draws in window points and buckets the sparks by colour. Reusable as is.
- `PhoneDiaryCelebrationQueue.swift`: holds the pages, so the player's place survives a resize. `showingChest` and `began` are `@State` in the view and survive while the view does.
- When the app stops being active the page jumps to its finished state (`:87-91`). On iPad that includes opening the app switcher or Control Centre mid-show. This matches the phone's rule.

### Showing it

Arguments: `--ironroad-ui-smoke --ironroad-diary-celebration-review`, with these environment values:

| Value | Choices |
|---|---|
| `IRONROAD_DIARY_CELEBRATION_REVIEW_KIND` | `task`, `session`, `collapsed`, `tier`, `elite`, `diary`, `catchUp` |
| `IRONROAD_DIARY_CELEBRATION_REVIEW_MS` | a number for a still (6000 = finished), or `live` |
| `IRONROAD_DIARY_CELEBRATION_REVIEW_TIER` | `easy`, `medium`, `hard`, `elite` |
| `IRONROAD_DIARY_CELEBRATION_REVIEW_CHEST` | `closed` starts on the chest |
| `IRONROAD_DIARY_CELEBRATION_REVIEW_OPENED_MS` | a number: opened this long ago |
| `IRONROAD_DIARY_CELEBRATION_REVIEW_CLAIM` | `succeed`, `fail` |

On a simulator from the command line, environment values need the `SIMCTL_CHILD_` prefix.

---

## 6. Banners, toasts and the bell panel

`PhoneOutcomeInbox.swift` has no screens. It decides which of these shows. On launch: no unseen results, nothing; one, the result opens; two or three, the waiting banner; four or more, the bell panel opens. Results that arrive by connecting later always wait in the banner.

`PhoneLevelUpSequence.swift` has no screen either. Since 14 September raised levels appear only as banners and rows. `Apps/Shared/LevelUpParchment.swift` is the paper behind them.

| Item | View | Shows today |
|---|---|---|
| Result banner | `PhoneOutcomeBanner.swift:19` | Icon 48 pt in a circle, title 21 pt, up to two lines, action in capitals, chevron, a 30 pt cross |
| Level-up banner | same file, on `Apps/NotificationSupport/LevelUpNotice.swift:7` | Parchment, skill icon 44 pt, "Congratulations!" 21 pt in blue, "Your Chest level is now 13." 18 pt; one per skill, then Power level; the cross steps to the next |
| Small XP toast | `PhoneSmallCelebrationToast.swift:124` | A pill with an icon and one line, two seconds, tap opens the result |
| Item toast | `PhoneSmallCelebrationToast.swift:41` | The same pill after wearing or mixing something |
| Waiting banner | `PhoneRootScreen.swift:1760` | "2 WORKOUT UPDATES", "Your workout results are ready.", **Oldest**, a bell |
| Bell panel | `PhoneNotificationOverlay.swift:4` | **NOTIFICATIONS**, "Up to date" or "3 unread", **Mark all as read**, **Clear all**, rows, "All clear", "Notifications cleared" with **Undo**, or an error line |

### What makes them iPhone-shaped

- Every banner fills the window less 30 pt (`PhoneRootScreen.swift:473-491`). On a 13" iPad that is about 1346 pt of parchment for two short lines. The level-up rays spread with the width while the ring stays at the left (`PhoneOutcomeBanner.swift:219` on).
- The small toast is a full-width pill (`PhoneSmallCelebrationToast.swift:24`), set below the phone's 79 pt top rail (`:154`). The iPad has no such rail.
- The parchment draws one grain mark for every 45 square points on each redraw (`LevelUpParchment.swift`), so a wide one costs much more.
- The bell shows only on Home and the Log (`PhoneRootScreen.swift:448`). The iPad strip always has it.

### iPad layout

- **Banners:** 440 pt wide, under the top strip at the right, below the bell they belong to. They cover part of the page, never the rail. The same place in both orientations.
- **Toasts:** as wide as their text, 440 pt at most, centred at the top of the page area.
- **Waiting banner:** same place and width as the banners.
- **Bell panel:** 400 pt wide, hung from the strip's bell, as tall as its rows need. Tapping outside closes it; tapping a row opens the result. Level tiles stay in two columns. Lighter dim than the phone, so the page stays readable beside it.
- The bell works on every tab.

### Code changes: S for banners and toasts, M for the bell

- Put a width limit and a trailing alignment on the overlay at `PhoneRootScreen.swift:472`. Replace the `topRailHeight` offset with the strip's height.
- `PhoneNotificationOverlay` already takes `topInset` and `availableHeight`, and its panel is already capped at 390. Split the bell button from the panel so the strip can own the bell.
- **Keep the bell panel an overlay, not a system popover.** `eventHasSystemPresentation` (`PhoneRandomEventViews.swift:502`) counts any presented sheet or popover as busy, and holds back diary celebrations and visitors while one is open. The same goes for any popover another iPad screen adds.
- Changing tab closes the bell panel (`PhoneRootScreen.swift:519`). Keep that.

### Showing it

- Small XP toast: `--ironroad-demo-workout-xp` with `IRONROAD_XP_TOAST_REVIEW_SECONDS=60`
- Waiting banner and bell panel with 20 raised-level rows: `--ironroad-ui-smoke --ironroad-demo-bundled-worlds=dev --ironroad-demo-connection-backlog`, then Settings, Connection, connect
- Empty bell panel: `--ironroad-ui-smoke --ironroad-home-first`, then tap the bell
- Result banner, level-up banner, item toast: none

---

## 7. New bests

**View:** `PhoneWorkoutNewBests` (`PhoneNewBestRosette.swift:59`), a section near the top of a workout's page in the Log (`PhoneAdventureLogScreen.swift:666`). It is not a screen that takes over. The Log's own notes own the page.

**Shows:** a heading, then a card per lift: rosette 32 pt, lift name 19 pt, `+6.7 kg`, the set, and the estimate before and after. With more than three, each card is one line with a 24 pt rosette, "so the XP stays within reach". A tap opens the exercise. One band of light crosses the page once per workout (`PhonePersonalBestSheen`, `:162`).

**iPhone-shaped:** one card per row, and the one-line form past three (`:69`), which exists only to save height.

**iPad:** full cards always, two across when the pane is 640 pt or wider. The light band already scales with its width. **Effort: S.**

**Showing it:** `--ironroad-ui-smoke --ironroad-demo-activity-receipts --ironroad-new-best-review`, then Log, then "Full body".

---

## 8. Fight

**Not reachable by players.** Design it now for completeness; build it when fights open.

**View:** `FightScreen` (`Fight/FightScreen.swift:5`), in the map's place at `PhoneRootScreen.swift:316`. Its state lives in `PhoneFightCoordinator`, held by the root, so a fight survives any resize.

### What it shows

1. Enemy plate: **MOOR BANDIT** 20 pt, `TIER 1`, health bar `98 / 120`, `HITS HARD • WEAK: ? • RESISTS: ?`, and a condition such as `STAGGERED`.
2. The stage, with a `TURN 3` chip; the opponent; the traveller; hit marks such as `12 CRIT`, `MISS`, `BLOCKED 9`. Over the lower corners: "You" with health, stamina, Chi and `BLOCK n` (left), and **INTENT** (right).
3. The tell line on parchment, one line.
4. The hand: cards 88x146 pt in a sideways scroller. Two attacks, Block, Catch Breath, and up to six Chi cards: ten at most.
5. **END TURN** and `FLEE 42%` with its stamina cost, or a lock and the level it needs.
6. `EQUIPPED` with the weapon or "Bare hands", `ARMOUR n`; `CHI` with a row of round seals.

The Inventory tab in a fight opens a panel with "Food and potions. A play takes one and ends nothing.", or "Nothing to eat or drink." (`FightBagScreen.swift:6`). Playing one closes it.

### Rules it must keep

From `docs/art/visual-standard.md`, `design/style/fight.png` and `docs/product/2026-09-08-intent-only-combat.md`:

- Traveller bottom-left, seen from behind; opponent further away, upper-right; a clear diagonal between them.
- Whole bodies, feet on the ground, nothing covering either figure.
- The intent shows an icon and, once learned, the move's name. **Never a predicted damage number before the strike.** Real damage shows only after it lands.
- More cards must be reachable without covering the figures.

Measured from the approved picture, as shares of the stage (1.24 wide to 1 high):

| | Centre, across | Top of head | Feet | Height |
|---|---|---|---|---|
| Traveller | 22% | 33% | 95 to 98% | 66% of the stage |
| Opponent | 66% | 16% | 86% | 70% |

In that picture the intent chip is top right, the tell is a small plaque low on the right, and health, stamina and Chi sit in a band **below** the stage. The current code still puts the player's plate over the traveller's legs.

### What makes it iPhone-shaped

- Figures are placed by shares of the stage's width and height separately (`FightStageView.swift:14-46`). On a wide stage they drift apart and shrink against the scene.
- `FightYourPlate` covers the traveller's feet (`:37-45`). That breaks the approved staging on every screen, and shows more on a large one.
- Fixed widths: intent 118 (`FightIntentPanel.swift:45`), flee 92 (`FightActionRow.swift:45`), equipped 104 (`FightLoadoutStrip.swift:25`), bars 92 (`FightYourPlate.swift:14`, `:29`), cards 88x146 (`FightCardView.swift:48`), hand 150 high (`FightHandView.swift:19`).
- Card text is 9 to 10 pt.
- Food and potions hide behind a tab for lack of room.
- The backdrop is a plain gradient, so extra width shows nothing. The demo's opponent has no picture and appears as a pixel silhouette.

### iPad layout

Left rail: the fight's four tabs. No top strip. The sizes below are for the area right of the rail.

**Landscape** (13": about 1270x1000; 11": about 1100x800)

| Main column (about 960 / 800) | Right column (290) |
|---|---|
| Enemy plate, full width, TURN at its right end | EQUIPPED: weapon and armour |
| Stage, about 660 / 460 high | CHI: the seals, with cost or level |
| HP, STAMINA, CHI band, 48 high | The food and potion cards, always open, two across |
| The hand, one row, about 190 high | END TURN (56 high), then FLEE, at the foot |

- **Size the stage by its height.** Place the figures in a centred box between 1.24 and 1.6 times as wide as it is high, using the shares above. Width beyond that box shows more scenery, not more distance.
- Traveller 390 pt tall on 13" landscape, 312 on 11" (whole pixel steps).
- Intent chip at the stage's top right, inside the figure box's right edge. Tell plaque low right. `BLOCK n` beside the health bar in the band.
- Cards widen from 88 to 132 pt to fill the row, 190 high, text 12 to 13 pt. All ten fit at 88 pt on 13". When they do not fit, the row scrolls with the next card showing, as in the approved picture.
- With the food always open, the Inventory tab has nothing left to open. It should mark that area as selected rather than open a panel, or stay hidden above 700 pt.

**Portrait** (13": about 930x1340; 11": about 730x1170): the approved picture's own order. Enemy plate; stage about 55% of the height; the band; the hand in one row; END TURN and FLEE; then three boxes side by side: EQUIPPED, food and potions, CHI. Traveller 468 pt on 13", 390 on 11".

**Pointer and keyboard:** a card lifts slightly under the pointer; 1 to 9 play a card; Return ends the turn. Worth having once fights are played on an iPad with a keyboard, not before.

### Code changes: L

- New stage layout with one set of figure positions, used on iPhone too, so the staging is right in both.
- Take `FightYourPlate` out of the stage and draw it as the band.
- Card, action, loadout and intent views take their size from outside.
- Reuse `FightBagScreen`'s cards inline. A play from them must not close anything.
- Scene pictures at a wide shape and the missing creature art are art jobs. The visual standard owns them.

### Showing it

`--ironroad-ui-smoke --ironroad-demo-fight`: a local fight with a Moor Bandit, bare hands, level 40, Chi cards, three stews and one Strength Draught. Nothing is recorded. Add `--ironroad-ui-smoke` always: without it the app also starts its normal connection.

---

## 9. Encounter card and endings

**Not reachable by players.** Both sit over a dimmed map (`PhoneRootScreen.swift:1342` on).

### Encounter card (`Fight/FightEncounterCard.swift:8`)

**Shows:** name 22 pt; `BANDIT • TIER 1`; the creature 72x108; the trait line; HIT POINTS, STAMINA, CHI, MAX HIT, ACCURACY, DEFENCE; a line on whether your weapon hits its weakness; "Flee is open." or "Flee is locked. It needs escape 5."; for an unfinished fight "This fight is still open. Nothing else can start until it ends."; **WALK ON** and **FIGHT**, or **LATER** and **RESUME**.

**iPhone-shaped:** `maxWidth: 320` (`:85`).

**iPad:** a 600 pt card in the middle of the map. The creature on the left at 144x216 (twice the size); name, traits and numbers on the right; the two buttons along the foot. The map stays visible around it. The same in portrait. **Effort: S.**

**Showing it:** none. It needs a server and a tap on a den. The SwiftUI preview in the same file draws it.

### Endings (`Fight/FightEndingView.swift:7`)

**Shows:** **SPOILS**, **YOU WERE KNOCKED OUT** or **YOU GET AWAY**; "Recording the fight." with a spinner; or a failure line and **TRY AGAIN**; then item rows, "Nothing fell.", or **KEPT** and **LEFT WHERE YOU FELL** with "You wake at the last campfire.", or "Moor Bandit is where it was."; "Demo. Nothing was recorded."; **CONTINUE**.

**iPhone-shaped:** `maxWidth: 320` (`:71`).

**iPad:** 420 pt, centred over the finished stage, which stays visible. For a knock-out, 600 pt with KEPT and LEFT WHERE YOU FELL side by side. **Effort: S.**

**Showing it:** play the demo fight to its end with `--ironroad-ui-smoke --ironroad-demo-fight`. Fleeing, losing and winning each give their ending.

### Small states

Opening is a spinner over a dimmed map. A failure to open is a small box with **Dismiss** (`:1362`). Both work at any size; cap the box at 420 pt. **Effort: none.**

---

## 10. Build order

1. Width limits on banners, toasts, the task card, the several-diaries page and the chest button. Small, and they fix the worst stretching.
2. The replay fix in `SealedRewardOpening`, before any screen can change width.
3. Diary celebration in two halves, with the fireworks scaled.
4. The result in two columns with the chest beside it.
5. The forge.
6. The fight, when fights open.

## 11. Things noticed that are not iPad work

- `FightBagScreen.swift:14` says "BAG". Ollie's rule since 28 September 2026 is "inventory". No player can see it.
- "See diary" on a celebration moves on instead of opening the diary (`PhoneDiaryCelebrationView.swift:953`).
- `rewardSprite` (`PhoneDiaryCelebrationView.swift:898`) and the reward positions in `CelebrationAnchors` are no longer used.

## 12. Decisions for Ollie

1. On iPad, may the drop sit beside the result from the start? On 4 October 2026 it was given its own page because a tester missed it at the foot of a long result. Beside the result it is always in view, so the reason no longer applies. **Recommended: yes.** If no, the result keeps two columns and Continue still leads to the drop.
2. Build the iPad fight now, or only design it? Players cannot reach fights, and the art is unfinished. **Recommended: design now, build when fights open.**
