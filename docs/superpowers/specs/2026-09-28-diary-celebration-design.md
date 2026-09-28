# Diary celebration

Design for the moment an achievement diary task or tier completes in Ironroad. Revised 28 September 2026 after Ollie's feedback on the first prototype, and again after his notes on the three-task session. It goes with `prototype.html` in this folder, which plays every variant below. The diary progress and workouts in the prototype are sample data; the task and notice wording comes from the live catalogue and `Sources/IronroadCore/Diaries/DiaryCopy.swift`.

## The decision in brief

Finishing a diary tier becomes a full-screen celebration in the Spending Stone mould. The screen goes dark, the diary's emblem (the coin) drops in, and the tier's bar segment fills and turns green. That green moment sets off a run of bright pixel fireworks in the space around and just above the coin. An OSRS-style chat box types "Congratulations! You have completed all of the medium tasks in the Barbell Diary." A reward chest then rises in above a glowing **Open chest** button; opening it claims the tier, and the rewards come out of the chest into the Inventory (revised 28 September; the prototype showed a Claim now slot).

The tier version takes about 2.9 seconds to reach its buttons and can be skipped or closed at any instant. Task ticks get a smaller card over the app. The card holds a checklist of every task the workout ticked. Each row fills its box with a green pixel tick, its task is struck through, sparks and confetti pop out of the box, and a line under the row says how close the next lamp is. Completing a whole diary gets the most extreme version, which only happens eight times in a career. Haptics carry the feeling as much as the picture does, and scale with it. Sound is off unless the player turns it on, and it is firework sound, never a melody.

**Changes in this revision (Ollie, 28 September):**
- Every task page now celebrates visibly around the coin.
- The tier and diary fireworks are much bigger, brighter and more numerous, and they are centred on the coin.
- Escalation from a task to a whole diary is obvious.
- Sound is firework-like and off by default.
- Haptic rhythms are timed to the bursts.
- The reward goes to the Inventory, never the "bag".
- Claim now is the primary action, and Continue appears only after a claim or a failed claim.

**Second round (Ollie, 28 September, on the three-task session):**
- The task card is now a checklist of this workout's ticks. The rows are crossed off one at a time, and each tick's pop fires from that row's box.
- The card is fully opaque, and the dim behind task cards rises to 88%, so the Achievements list no longer ghosts through.
- The "1 of 3" pager sits inside the card's header, top right, clear of the tabs behind.

## 1. Intensity by event

The catalogue holds 162 tasks, 32 tiers and 8 diaries. Over a career that means roughly 160 task moments, 32 tier moments and 8 diary moments, so each moment is sized to how rare it is. Every step up is bigger in size, count, brightness and duration.

| Event | Pop or fireworks | Particle size | Sparks | Firework time | Time to buttons |
|---|---|---|---|---|---|
| One task | One checklist row ticks; a pop from its box (a tight ring of 16 sparks and 12 confetti squares that pop out and flutter down) and a small ring at the coin | 4–5 px | about 40 | about 550 ms | about 1.3 s |
| Three tasks from one workout | One row ticks per page, each pop a notch bigger (rings of 24, 30 and 36; confetti 20, 26 and 32). The last page adds a second ring from the box and a crackle burst above the card | 4–6 px | about 70 → 170 | 600–900 ms per page | 1.3 s, then 0.9 s a page |
| A tier completes | Six rocket bursts around and just above the coin: a 140-spark gold ring centred on the coin, then peonies, rings and a crackle | 5 px with a white core frame and longer trails | about 800 | about 2.6 s | about 2.9 s |
| Elite or whole diary | Nine bursts at 6 px: double rings and a willow, then a finale of 2.2 s of gold rain, a 210-spark double ring on the coin and three crackles | 6 px | about 2,000 | about 3.8 s | about 3.5 s |

Screen and card behaviour for each event:

- **Task card (single or session).** A fully opaque card over an 88% dim. From the top:
  1. **Header:** "THIS WORKOUT · LOWER BODY A" on the left; in a session, the pips and "2 of 3" on the right.
  2. **Current diary:** the coin, with the current row's diary and tier ("BARBELL DIARY · MEDIUM") and that diary's four-segment bar beside it.
  3. **Checklist:** every task this workout ticked, all visible from the start. Each row shows a small diary emblem, the task text, a "Barbell · Medium" label and a checkbox:
     - the current row is outlined in gold;
     - rows already done stay ticked, struck through in the diary style, with their progress line;
     - rows still to come are dimmed and unticked.
  4. **Chat line:** "Well done! You have completed a medium task in the Barbell Diary."
  5. **Actions** at the bottom.
- **When a row ticks:** its box fills with a green pixel tick, the task text is struck through, and the pop fires from the box. A line appears under the row: "4 of 6 medium · 2 more for the Standard Lamp", or "Easy tier complete" when it was the last task before a tier hero.
- **Single task:** the same card with one row. Continue, or tap anywhere.
- **Session:** **Next** and **Skip all**. On each Next the card stays, the highlight moves down one row, the coin, kicker and bar switch to that row's diary, and the new row ticks. On the last page all rows are ticked, a summary reads "3 tasks ticked this workout", and the only button is Continue. More than three tasks collapse into one card, matching `DiaryCopy.noticeLines`; a long list scrolls inside the card.
- **Tier:** full screen at 93% dim, with a bronze coin, gold rays turning slowly behind it, the headline "MEDIUM COMPLETE", the chat banner, the last task named, and the lamp in a reward slot.
- **Elite:** as the tier, with a gold coin rim, a gold-edged reward slot and both rewards (the Radiant Lamp and the diary's cosmetic).
- **Whole diary** (all four tiers; usually Elite is last): 95% dim. All four segments flash in turn and the bar's rim turns gold. The headline reads "DIARY COMPLETE", a second chat line says "You have now completed the Hills Diary in full.", and the finale follows.

A task that finishes a tier never gets its own card. The tier hero names it ("Last task: …").

**Layering, so nothing washes the fireworks out.** From back to front the layers are:
1. The app.
2. The dim.
3. The coin's glow and rays.
4. The fireworks.
5. The celebration's coin, text and buttons.
6. A front layer used only for the task-card pops.

The fireworks are drawn above the dim and pass behind the coin and text only where they overlap. The celebration body has no background in tier mode, and the bursts are aimed at the empty space between the kicker ("BARBELL DIARY") and the tier bar. On a task page the card is fully opaque, so its pops (from the row's box and the coin) are drawn on the front layer to stay visible.

## 2. Where and when it plays

**Primary moment: as the workout result closes.** After the Kinetic forge, the result reveal and the sealed casket, the player taps Close. The diary celebration then takes the screen, and when it ends they are back where they were. This never covers the casket's Open button or a receipt the player is still reading.

**Otherwise: the next safe foreground moment.** Health outings can tick a diary without the player opening a result. The celebration then plays when the app is active on a main tab with nothing in progress: no sheet, forge, fight, lamp-spend sheet, onboarding, text entry or settings edit. Opening Challenges › Achievements with unseen notices counts as a safe moment.

**Queuing rules**

1. One thing holds the screen at a time. The forge and result come first, then the diary celebration, then level-up banners. Level-ups stay as banners, per Ollie's 14 September decision against a paged level-up dialog, and a banner waits until the celebration closes.
2. There is one session per batch of notices. Task pages come first, then tier heroes, and a diary completion comes last, so the biggest moment ends the session.
3. Notices arriving mid-session join its end if their page has not been reached. Otherwise they wait for the next safe moment.
4. More than three tiers at once (a first sync, or a long spell offline) produce one catch-up page: a small bar per diary, **Claim all** and a single burst. No fireworks marathon.
5. A page is acknowledged when the player advances past it or closes the session, not when it appears. Acknowledgement posts the task ids to the existing seen route (`PhoneDiaryStore.markNoticesSeen`), which replaces today's "a few seconds after Achievements opens". Anything not acknowledged is offered again at the next safe moment.
6. Backgrounding stops the particles at once. On return the page shows settled, and the fireworks do not replay.
7. A notice whose task has since unticked drops silently from the queue.
8. **Replay** on a completed tier in the diary page plays the hero without acknowledging or paying anything. Open chest appears only if the tier is still unclaimed.
9. In-app celebrations ignore quiet hours, matching the 25 September rule that quiet hours hold only pop-up notifications.

**The Watch** gets haptics only, carried by the tier notification it already mirrors. A tier gets a success tap; a whole diary gets a short Core Haptics run (see §4). There are no fireworks on the wrist in the first version, and single tasks produce nothing there.

## 3. Beat sheets

Times are milliseconds from the start of the celebration. When it follows the result screen there is a lead-in: at −560 ms Close shows pressed, and at −420 ms the result sheet slides away (300 ms). A tap anywhere during the animation jumps to the settled state. The cross closes at any instant from 0 ms, and in a session it closes every remaining page. Every beat below appears live in the page's beat sheet.

**Pacing (revised 28 September after Ollie tried it live: "It's very fast. Everything happens all at once… slowed down a tad so the human can process it").** The tier and diary heroes now run about 1.6 times the prototype's pace, and their blocks no longer overlap: each lands after the one before has settled. Task cards, small moments, run about 1.3 times slower. Typing is 13 ms a letter. The beats live in one table, `DiaryCelebrationHeroTimeline` / `DiaryCelebrationTaskTimeline`, which the view, the fireworks and the haptics all read. A tap anywhere still jumps straight to the settled state, and Reduce Motion fades in the same order.

**Task card, first page** (a session's later pages run each beat 195 ms earlier. The card and checklist stay on screen, and at 0 ms the highlight moves to the next row while the coin, kicker and bar switch to its diary)

| ms | Beat |
|---|---|
| 0 | Screen dims to 88% |
| 130 | Opaque card rises 18 px into place |
| 180 | Header and checklist appear: every task from this workout, row 1 outlined in gold, the rest dimmed |
| 260 | Coin pops (scale 0.4 → 1.12 → 1); kicker and bar show row 1's diary and its before-state |
| 490 | The segment's orange fill grows by one task (490 ms), with a bright edge running along it |
| 550 | Chat line types, 13 ms a letter |
| 910 | **Row ticks**: the box fills green with a pixel tick and pops (scale 0.6 → 1.3 → 1); the task text is struck through; a green ring flashes round the row |
| 960 | **Pop from the row's box**: a flash, a ring of sparks and confetti, with a small ring at the coin. Each session page is bigger; on the last page a second ring leaves the box at +150 ms and a crackle bursts above the card at +220 ms |
| 960 | Haptic flutter for this row (see §4) |
| 1170 | Progress line under the row: "4 of 6 medium · 2 more for the Standard Lamp" (the count as of this row's tick) |
| 1400 | Last page only: "3 tasks ticked this visit" |
| 1625 | Next and Skip all, or Continue (on a single task, tap anywhere too) |

**Tier complete.** Rockets rise from below the screen; each burst time is when it opens. The times after the chat depend on its length; these are for the Barbell medium sentence.

| ms | Beat |
|---|---|
| 0 | Screen dims to 93% |
| 190 | Kicker "BARBELL DIARY" |
| 290 | Coin drops in from above with a slight overshoot (540 ms) |
| 670 | Tier bar appears at 5 of 6, Medium in orange |
| 830 | Haptic thud as the coin lands |
| 900 | Rocket 1 launches at the coin |
| 1000 | Medium segment fills to 100% (600 ms) |
| 1600 | Segment turns green, flashes white and rings gold. **Burst 1**: gold ring, 140 sparks, centred on the coin. Strong success haptic |
| 1620 | Glow and slowly turning gold rays behind the coin |
| 1800 | **Burst 2**: orange peony, upper left of the coin, with a haptic tap |
| 1950 | **Burst 3**: green ring, upper right, with a haptic tap |
| 2100 | **Burst 4**: crackle just above the coin, with a haptic tap and a crackle ripple |
| 2250 | **Burst 5**: gold peony, lower left, with a haptic tap |
| 2400 | **Burst 6**: cream ring, lower right, with a haptic tap |
| 2600 | Headline "MEDIUM COMPLETE" pops, on its own |
| 3000 | Chat banner in; it types from 3100 until about 4200 |
| ≈4350 | "Last task: Bench press three quarters of your body mass…", once the chat has finished |
| ≈4700 | The reward chest rises in, shut, with a gentle bob and a glint; a light haptic |
| ≈5150 | **Open chest** appears; **See diary** below it, quieter |
| ≈5400 | Settled. Open chest gets a gold edge and pulses once; embers drift up from the coin for 6 s, then everything stops |

**Elite and diary complete.** The finale plays before any text appears.

| ms | Beat |
|---|---|
| 0–830 | Screen dims to 95%; kicker; gold coin drops; bar appears with three green and Elite at 3 of 4; haptic thud |
| 900 | Rocket 1 launches at the coin |
| 1000–1600 | Elite segment fills, under a build-up of five rising haptic taps |
| 1600 | Segment turns green. **Burst 1**: double gold ring, 180 sparks, centred on the coin. Heavy hit and strong success haptic |
| 1700 | Glow and rays |
| 1800 | All four segments flash in turn, 150 ms apart |
| 1850 | **Burst 2**: orange peony, upper left |
| 2000 | **Burst 3**: double green ring, upper right |
| 2150 | **Burst 4**: gold willow above the coin, with a soft haptic swell |
| 2300, 2450 | **Bursts 5 and 6**: crackles lower left and lower right, each with a crackle-ripple haptic |
| 2400 | Bar rim turns gold |
| 2600, 2750 | **Bursts 7 and 8**: cream ring high left, orange ring high right |
| 3000 | **Finale**: 2.2 s of gold rain, a 210-spark double gold ring on the coin, and three crackles. Heavy hit, then a rolling crackle of haptic taps over a fading 1.4 s rumble |
| 3200 | Headline "DIARY COMPLETE" |
| 3450 | Chat banner in; line 1 types from 3550 |
| ≈4800 | Line 2 types: "You have now completed the Hills Diary in full." |
| ≈5550 | Last task named |
| ≈5900 | The reward chest rises in |
| ≈6350 | Open chest ready |
| ≈6600 | Settled; Open chest pulses once; embers for 6 s |

**The reward chest (revised 28 September; Ollie: "chest only. click continue. chest opens with items out of chest", reusing the random events' chest).** On the celebration page the reward area shows only a small closed casket with a gentle glint, under "REWARD CHEST". The primary button is **Continue**, with See diary quiet below it; nothing opens on this page. Continue leads to the **chest screen**, full screen, which is the Roadwarden casket reveal's layout, casket and lid animation, headed "Hills Diary rewards". **Open chest** there claims through the diary's existing idempotent claim. On success the lid opens (the approved lit casket art), gold light floods out, and the rewards rise out of the chest one at a time, the lamp first and then the Elite cosmetic, each with a light haptic. Their names and "Added to your inventory." follow, and Continue closes back to wherever the player was. Reduce Motion opens the lid without the swing and shows the rewards without the rise. Leaving the celebration with the cross or See diary leaves the chest unopened, and the reward waits in the diary.

If the server cannot be reached, the chest on the chest screen stays shut with a small shake and nothing comes out, the line reads "Couldn't reach the server. Your reward waits in the diary.", and the primary button becomes Continue; the diary keeps its Claim button. Claiming uses the diary's existing idempotent claim, so a double tap pays once. Continue never appears before the player has claimed or the claim has failed. The player can still leave with the cross, and the reward then waits in the diary.

## 4. Haptics and sound

Haptics are the main live feedback, and they scale with the fireworks. On iPhone each pattern is one `CHHapticPattern` played by a `CHHapticEngine`, with its events timed to the same clock as the bursts. Values below are intensity / sharpness, 0 to 1.

| Event | Pattern |
|---|---|
| Single task | Flutter on the row's tick: three transients 60 ms apart at 0.4 / 0.7, as the confetti pops |
| Session page 1, 2, 3 | A flutter on each row's tick: three, four and five transients 55 ms apart, rising from 0.35 to about 0.85. The last page adds a 0.7 / 0.5 transient on its second ring |
| Tier | Coin lands: 0.8 / 0.2 transient (a thud). Segment goes green: 1.0 / 0.5, then 0.7 / 0.9 at +90 ms (a strong success). Then one 0.5 / 0.6 transient on each burst at 1250, 1450, 1850 and 2050; the crackle at 1650 gets a 0.6 tap plus three 0.3 / 1.0 ticks 50 ms apart. The lamp lands at 0.4 / 0.4 |
| Elite or diary | Thud at 440. Build-up while the segment fills: five transients rising 0.3 → 0.8. At 1000 a heavy hit (1.0 / 0.2) with a success at +90 ms. A 0.6 / 0.6 tap on each burst; the willow at 1450 gets a continuous 0.4 swell for 400 ms; the crackles at 1600 and 1750 get four 0.3 / 1.0 ripples each. The finale at 2300 is a 1.0 / 0.3 hit, then a continuous rumble fading from 0.6 to 0 over 900 ms, with thirteen 0.3–0.5 / 1.0 transients scattered across it. Rewards land at 0.4 / 0.4 |
| Claim | One 0.7 / 0.5 transient as the reward drops into the Inventory |
| Reduce Motion | One success tap on appearance, nothing else |

**Native implementation**
- Build each pattern once from a small table (time, type, intensity, sharpness, duration) that lives beside the beat sheet, so a burst and its tap share one timestamp.
- Start the engine when the celebration appears, and stop it on dismissal, backgrounding or skip. Skipping cancels the rest of the pattern.
- Check `CHHapticEngine.capabilitiesForHardware().supportsHaptics`. Where it is false, or the engine fails to start, fall back to `UIImpactFeedbackGenerator` (light, medium, heavy, soft, rigid) and `UINotificationFeedbackGenerator.success`, fired from the same beats, as the forge already does for its hammer strikes.
- Both routes respect the system's System Haptics switch, so Ironroad needs no switch of its own.
- On the Watch, `WKInterfaceDevice.play(.success)` for a tier, and `.notification` then `.click` for a diary.

**Sound: silent by default, firework sound when switched on.** Ironroad plays no sounds today. The celebration adds a Settings switch, "Celebration sounds", off by default. When it is on, the sounds are fireworks, not a tune:
- a rising whistle and airy whoosh for each rocket;
- a low boom with a short crack for each burst, louder for bigger bursts;
- a scatter of filtered crackles for crackling bursts;
- soft pops and a few quiet sparkle pings for the task pops;
- a hushed sizzle under the gold rain;
- a soft thunk and sparkle on Claim.

Everything scales with the display: a task makes a pop, a diary makes a volley. Natively these can be short recorded or synthesised samples played through `AVAudioEngine`. They should use an ambient audio session so they mix with the player's music, never pause it, and obey the silent switch. The prototype's Sound option synthesises them with Web Audio and is off by default.

## 5. Reduce Motion and accessibility

**Reduce Motion**
- Opacity fades only, in three steps inside 320 ms.
- The bar appears already at its new state, and the chat text appears whole.
- Six static gold pixel stars around the coin (on task cards too) and a still glow replace the fireworks, pops and confetti.
- On task cards, the checklist fades in with the current row already ticked and struck through, and its progress line showing. Each Next fades to the next row, already ticked.
- No turning rays, typing, coin drop, bobbing, lamp hop, Claim pulse or embers.
- Haptics are reduced to one success tap.
- The same static version is used at accessibility text sizes, as the forge does (`reduceMotion || dynamicType.isAccessibilitySize`).

**VoiceOver.** The celebration is a modal: focus lands on its title and one announcement is made. The fireworks and typing are hidden from VoiceOver, and the chat box's label is always the full sentence. Examples:
- "Congratulations! You have completed all of the medium tasks in the Barbell Diary. Reward: Standard Lamp. Open chest, button."
- After claiming: "Claimed. Standard Lamp added to your inventory. Continue, button."
- "Well done! You have completed an easy task in the Road Diary. Run 5 km in one outing. 3 of 4 easy tasks. 1 more for the Lesser Lamp. Continue, button."
- The bar reads "Barbell Diary progress: Easy 6 of 6, Medium 6 of 6, Hard 1 of 7, Elite 0 of 6", so its state never depends on colour alone.

**Dismissal.** A 44 × 44 pt cross is available from the first frame, labelled "Close celebration" or, in a session, "Close all celebrations". The VoiceOver escape gesture also works. On a tier, a stray tap cannot throw away the Claim; on a task card, a tap anywhere continues.

**Dynamic Type.** Text uses `IronroadStyle.gameFont(size:)`, which scales relative to body text. The layout sits in a scroll view, and every button is at least 44 pt tall.

## 6. Afterwards: the list and the lock screen

- **Glow on the list.** Each segment that changed pulses three times the next time Achievements is seen: gold if it turned green, orange if it only grew. Arriving through **See diary** also outlines that row. A complete but unclaimed tier shows a gold **CLAIM** tag on its row.
- **The notices strip** becomes a quiet "Recent" history of the last three lines.
- **Lock-screen notification: tiers and whole diaries only.** Single tasks never notify. The notification uses the tier sentence, obeys quiet hours (10pm to 6am), and tapping it opens that tier's celebration. It fits the planned `nt-diary-notices` work.

## Copy

New or changed strings, registered at the instruction tier in `DiaryCopy.noticeStrings()`. The word is always "inventory", never "bag".

| Where | Text |
|---|---|
| Primary action before claiming | Open chest (was Claim now) |
| While opening | Opening… |
| While claiming | Claiming… |
| After a claim | Added to your inventory. |
| Reward slot sub-label after a claim | In your inventory |
| Label on the satchel in the slot | INVENTORY |
| Claim failed | Couldn't reach the server. Your reward waits in the diary. |
| Primary action after a claim or a failed claim, and on task cards | Continue |
| Secondary action on tiers | See diary |
| Session actions | Next · Skip all |
| Task card header | THIS WORKOUT · {workout name} |
| Checklist row label | {Diary} · {Tier} |
| Row progress line | {n} of {total} {tier} · {left} more for the {lamp} · or {Tier} tier complete |
| Session summary | {n} tasks ticked this workout |
| Row, for VoiceOver | {task} {Diary} Diary, {Tier}. Ticked just now. · Ticked. · Next. |
| Task card hint | Tap anywhere to continue |
| Chase line | {n} more for the {lamp} |
| Tier and diary detail | Last task: {task} |
| Headlines | {TIER} COMPLETE · DIARY COMPLETE |
| Second chat line on a whole diary | You have now completed the {name} Diary in full. |
| VoiceOver after a claim | Claimed. {rewards} added to your inventory. |
| Close control | Close celebration · Close all celebrations |
| Settings switch | Celebration sounds |

## What a native SwiftUI build needs

- **A pure plan in IronroadCore.** `DiaryCelebrationPlan` turns unseen `DiaryNoticePayload`s and the book into ordered pages. It collapses more than three tasks, folds a tier's finishing task into the tier's hero, orders tiers after tasks with the diary last, and builds the catch-up page. Each page carries its intensity level, which the particles, haptics and sound all read. It is unit-tested with fixed dates.
- **A queue and coordinator.** `PhoneDiaryCelebrationQueue`, modelled on `PhoneLevelUpSequence` (`/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/Claude/ironroad/epic-yonath-b2d19c/Apps/iOS/PhoneLevelUpSequence.swift`), acknowledges pages on advance. A single presentation coordinator in `PhoneRootScreen` decides who holds the screen.
- **The view.** `PhoneDiaryCelebrationView` is a full-screen cover. It reuses `IronroadStyle`, `gameFont`, `stoneSurface` and the casket slot language of `PhoneSealedRewardView`. The Inventory satchel is the INVENTORY nav tile's icon, and Claim calls the existing diary claim in `PhoneDiaryStore`.
- **Particles.** Follow the forge (`PhoneKineticsForgeView.swift`) and Spending Stone's `BadgeFireworks`: one `TimelineView(.animation)` driving `Canvas` layers. Every particle's position is a function of elapsed time and a fixed seed, so pausing is free and previews can be rendered at any instant with `previewTime`.
  - Draw square particles of 4–6 pt on a 2 pt grid, each starting as a white core frame, with trails of three to eight earlier positions and `.plusLighter` blending.
  - Use no per-particle blur.
  - Keep two canvases: one between the dim and the text, and one in front for task-card pops.
- **Budget and older phones.** Peaks are about 170 particles for a session's last page, 800 for a tier and 2,000 for a diary finale, each drawn with its trail. In Low Power Mode, or at serious thermal state, halve the particle counts, shorten trails to three positions and run at `minimumInterval: 1/30`. Pause the timeline once settled, on backgrounding and on disappearance. [ASSUMPTION] the diary finale at full count holds 60 fps on current phones but may not on the oldest supported one; measure on that phone before shipping, because the browser prototype proves nothing about frame rate.
- **The checklist.** The task card is a plain `VStack` of rows (not a `List`) built from the session's pages. Each row's state (upcoming, current or ticked) comes from the page index, and its count after the tick comes from the plan, so it never re-reads the book mid-session. The strike is drawn with `strikethrough(_:color:)`, and the tick box is a small pixel asset. The pop origin is the box's frame, read with a `GeometryReader` anchor preference.
- **Typing.** Lay out the full sentence from the start and reveal characters by colour, so the chat box never grows line by line.
- **Emblems.** A pre-rendered pixel coin per diary (owed by the art pipeline), or the prototype's 36 × 36 drawing with `.interpolation(.none)`. The Core diary has no Elite cosmetic yet, so its Elite hero shows the lamp alone.
- **Checks.** Plan tests; previews at fixed times for each beat; a UI test that the cross dismisses at 0 ms and that acknowledgement posts each task id once; tests that the haptic pattern cancels on skip and that Reduce Motion plays one tap; and an interrupted session re-offered after relaunch.
- **Process.** It needs its own roadmap node, and a line in `Apps/Shared/releases.json` when it ships, for example "Finishing a diary tier now sets off fireworks, and you can claim the reward there and then."

## Open questions for Ollie

1. **Elite cosmetic:** should the celebration also offer "Wear it now" after claiming, or only put the cosmetic into the Inventory like the lamp? Still undecided.
2. **Diary finale strength:** at about 2,000 sparks and a 3.8 s show it is deliberately extreme. Keep it, or trim it once seen on a real phone?

## How the prototype was checked

It was played in the desktop app's browser pane at 420 × 900 and at a 375 × 812 phone size, with the clock frozen to capture stills of the bursts. Every variant runs, including the three-task checklist: rows tick in turn, done rows stay struck through, rows to come stay dimmed, and the summary appears on the last page. The card is opaque, the pager sits inside the card header, and Reduce Motion shows each row already ticked. Skip and close work at any point, and claim and the offline claim both behave. The Inventory satchel and its wording appear, Claim now pulses once, and the list glow plays. There is no horizontal scroll at 375 px, the page raised no console errors, and the only external request is Google Fonts. The sounds were not listened to and the timings were not measured on a real phone.
