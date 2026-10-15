# Live proof captures, 14 October 2026

Simulator captures that show shipped iPhone behaviour working, so roadmap items whose only proof was automated tests can be marked live.

## How they were taken

- **Code:** a Debug build of this branch's base on master. The app and server source (`Apps/`, `Sources/`, `Package.swift`, `project.yml`) is identical to TestFlight build 3598 (`560d34c6`, uploaded 14 Oct 2026), so these screens are the shipped code.
- **Device:** a dedicated iPhone 17 Pro simulator on iOS 26.5 ("Ironroad QA live proof").
- **Server:** the local QA server from the 3 October audit runbook (`design/reviews/2026-10-03-app-audit/capture-runbook.md`). It ran with production's feature switches from `fly.toml` (Energy evidence finalisation, Energy rules v2, Roadwarden, diaries, activity scoring, XP forecast), with pushes off. The app was connected by pasting a setup code built from the rig's own test keys. No credential appears in any capture.
- **History:** `ironroad-qa send full-body-a --repeat 60 --every 2d` (total level 704), one 80 kg weigh-in, and one uncommitted sample workout (kept outside the repository, in the run's scratch folder). That workout logged one set of each of the 198 approved lift-art exercises, so Log > Lifts lists them.
- **Review modes:** where the rig cannot stage a state, the app's own Debug review launch arguments were used: `--ironroad-inventory-review --ironroad-review-art-slots`, `--ironroad-lamp-ritual-review`, `--ironroad-sealed-reward-review`, `--ironroad-xp-forecast-demo=mid` and `--ironroad-visitor-qualification`. These stage the data, while the screens are the shipped ones.

Each capture was checked by eye against the roadmap item's own description before the item was promoted. `lift-art/` pages were also read by text recognition, to confirm that every approved lift name appears with no gaps between pages.

## Items proven here

| Item | Captures | What the capture shows |
|---|---|---|
| Flexibility skill icon redrawn (`ch-flexibility-icon`) | `skills/skills-grid.jpg` | Flexibility tile shows two hands in front of two feet with red calves and forearms. |
| Skill icons at equal drawn area (`ch-icon-equal-area`) | `skills/skills-grid.jpg` | All 15 skill icons carry similar visual weight; none dominates. |
| Lift art batch 12 (`ch-lift-art-batch-12`) | `lift-art/p02.jpg`, `lift-art/p19.jpg`, `lift-art/p20.jpg`, `lift-art/p22.jpg` … | All 8 batch-12 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift artwork batch 13: quad candidates (`ch-lift-art-batch-13`) | `lift-art/p02.jpg`, `lift-art/p27.jpg`, `lift-art/p32.jpg`, `lift-art/p33.jpg` … | All 8 batch-13 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift art batch 16 (`ch-lift-art-batch-16`) | `lift-art/p18.jpg`, `lift-art/p22.jpg`, `lift-art/p24.jpg`, `lift-art/p25.jpg` … | All 8 batch-16 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift art batch 17 (`ch-lift-art-batch-17`) | `lift-art/p04.jpg`, `lift-art/p05.jpg`, `lift-art/p06.jpg`, `lift-art/p10.jpg` … | All 8 batch-17 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift artwork batch 18: glute candidates (`ch-lift-art-batch-18`) | `lift-art/p12.jpg`, `lift-art/p14.jpg`, `lift-art/p19.jpg`, `lift-art/p23.jpg` … | All 8 batch-18 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift art batch 20 (`ch-lift-art-batch-20`) | `lift-art/p22.jpg`, `lift-art/p24.jpg`, `lift-art/p26.jpg`, `lift-art/p28.jpg` … | All 8 batch-20 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift art batch 21 (`ch-lift-art-batch-21`) | `lift-art/p07.jpg`, `lift-art/p09.jpg`, `lift-art/p11.jpg`, `lift-art/p16.jpg` … | All 8 batch-21 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift art batch 24 (`ch-lift-art-batch-24`) | `lift-art/p25.jpg`, `lift-art/p26.jpg`, `lift-art/p30.jpg`, `lift-art/p31.jpg` … | All 8 batch-24 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift artwork batch 25 (`ch-lift-art-batch-25`) | `lift-art/p03.jpg`, `lift-art/p12.jpg`, `lift-art/p13.jpg`, `lift-art/p21.jpg` … | All 8 batch-25 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift artwork batch 3: core candidates (`ch-lift-art-batch-3`) | `lift-art/p14.jpg`, `lift-art/p16.jpg`, `lift-art/p18.jpg`, `lift-art/p38.jpg` | All 8 batch-3 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift art batch 4 (`ch-lift-art-batch-4`) | `lift-art/p20.jpg`, `lift-art/p21.jpg`, `lift-art/p26.jpg`, `lift-art/p30.jpg` … | All 8 batch-4 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift artwork batch 5: core and back candidates (`ch-lift-art-batch-5`) | `lift-art/p02.jpg`, `lift-art/p33.jpg`, `lift-art/p35.jpg`, `lift-art/p36.jpg` … | All 7 batch-5 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift art batch 6 (`ch-lift-art-batch-6`) | `lift-art/p02.jpg`, `lift-art/p06.jpg`, `lift-art/p10.jpg`, `lift-art/p13.jpg` … | All 8 batch-6 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift artwork batch 7: back candidates (`ch-lift-art-batch-7`) | `lift-art/p07.jpg`, `lift-art/p15.jpg`, `lift-art/p16.jpg`, `lift-art/p17.jpg` … | All 8 batch-7 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Lift art batch 9 (`ch-lift-art-batch-9`) | `lift-art/p02.jpg`, `lift-art/p28.jpg`, `lift-art/p29.jpg`, `lift-art/p31.jpg` … | All 8 batch-9 lifts, logged in a real workout scored by the QA server, appear in Log > Lifts each with its own drawn picture (no fallback icon). |
| Coins removed; Kinetics is the one currency (`it-coins-removed`) | `inventory-rig/bag.jpg` | The bag holds a Kinetics pouch (2,383, matching the resource bar) and no coin stack; Kinetics is the only currency shown. |
| Collection log of items (`it-collection-log`) | `collection-log/item-collection.jpg` | Item collection from the real server: 3/69 collected overall, grouped by source (Workouts 2/17), find counts (Ironbound Barbell x11, Wayfarer's Boots x1), missing items as dark silhouettes. |
| Collection log on the server (`it-collection-log-server`) | `log-lifts/plank-record.jpg` | Plank lift record: 60 times, 180 sets, best (bodyweight), lifetime volume, since 14 Oct 2026, next milestone 100th Plank, dated history. |
| Everyday item Examine writing pilot (`it-examine-hospitality`) | `inventory-art-slots/examine-lesser-lamp.jpg`, `inventory-art-slots/examine-roadwarden-boots.jpg` | Examine shows the specified hospitality lines: Lesser Lamp "On the underside, a maker's mark: Tested in draughts." and Roadwarden's Boots "A spare lace is tucked inside. Someone thought ahead." |
| Fragments get real artwork, not a cardboard box (`it-fragment-art`) | `reward-box/loot-box-opened.jpg` | The Iron Frame Fragment shows its real picture (an iron corner bracket) in the loot box reveal, not the cardboard-box fallback. |
| Lamps and lamp grades (`it-lamps`) | `lamp-ritual/lamp-stacks.jpg`, `lamp-ritual/lamp-chooser.jpg`, `inventory-art-slots/bag-art-slots.jpg` | Lamp grades are separate bag items (four grades in the art-slots bag; stacks of 3 and 5 in the ritual bag); Rub opens the ritual with x1 / x2 / x3 batch spend and a skill chooser. |
| Quests and clue scrolls (`it-quests`) | `inventory-rig/clue-scroll.jpg` | A clue scroll issued by the real scorer sits in the bag: Move 2350 kg for Quads in one sitting, 2,136 of 2,350, judged on the next qualifying session. |
| The clue scroll in the bag (`it-quests-ui`) | `inventory-rig/clue-scroll.jpg` | The clue scroll occupies one bag slot; tapping it shows its task and a progress bar. |
| Random events (`it-random-events`) | `challenges/roadwarden-visit.jpg` | A visitor (The Roadwarden) themed on one skill (Endurance) sets a challenge (Cover 5 km in one outing) with a Lesser lamp reward, a possible Roadwarden's Boots drop and a deadline (1 day remaining). |
| Items fill their inventory slots evenly (`it-slot-art-proportions`) | `inventory-art-slots/bag-art-slots.jpg` | In the bag review build, the four lamps, axe, hood, cuirass, shield and boots each fill their slot by a similar amount; nothing floats tiny in an empty slot. |
| The loot box is its own screen at the end of a workout result (`nt-reward-own-screen`) | `reward-box/loot-box-opened.jpg` | The sealed reward opens on its own full-screen LOOT BOX page (chest, contents, Opened / Added to your inventory), not a row under the skill list. |
| Decay pause (`pr-pause`) | `settings-pause/pause-on.jpg` | Pause decay on: Paused since 10 February 2027, skill decay paused until 10 March, 28 days left this year. |
| Timed holds score as bodyweight work (`pr-timed-holds`) | `skill-detail/core-plank.jpg` | Core reaches level 72 with Plank (a timed hold) as its only lift, 60 sessions: holds score as Core XP. |
| Weigh-ins (`pr-weigh-ins`) | `body-mass/weigh-in-recorded.jpg` | After a weigh-in of 80 kg, Body weight shows the latest measurement with its date and the 7-day average used for XP moves from the 82 kg default to 80 kg. |
| Show visitors only during an encounter (`sh-ephemeral-visitors`) | `challenges/no-visit.jpg`, `challenges/visitor-tab-present.jpg` | Connected to the QA server with no live visit, Challenges shows the diaries and no Visitor tab; with a visitor present an Achievements / Visitor tab pair appears. |
| Inventory and collection log placement (`sh-inventory-log-placement`) | `inventory-rig/bag.jpg`, `collection-log/collections-menu.jpg` | Inventory opens straight onto its 28-slot grid with no discoveries section; Log > Collections holds Item collection and Pets (the pet shown on Skills). |
| No equipment badges on lifts (`sh-lift-badges-removed`) | `log-lifts/chest-lifts-no-badge.jpg`, `log-lifts/log-lifts-no-badge.jpg`, `log-lifts/bench-record-no-badge.jpg` | Bench Press (barbell) and other lifts show no two-letter equipment badge in the Skills lift list, the Log lift list or the lift record. |
| Power level suggestions ranked by least training (`sh-power-routes-by-xp`) | `home/home-routes.jpg` | Next level 51 routes listed lowest XP first, each with its XP need: Endurance 969 XP, Conditioning 969 XP, Calves 5,624 XP. |
| What's new: an in-app release log (`sh-release-log`) | `settings-misc/whats-new.jpg` | Settings > What's new lists dated player-visible changes newest first (14 Oct, 12 Oct Server v34, 11 Oct Server v33). |
| Pick a world, not an address (`sh-server-worlds`) | `settings-connection/before-connect-prod-world.jpg` | Connection offers servers by name in a Prod / Dev picker; with Prod picked the address field holds https://ironroad.fly.dev. |
| One code, not four keys (`sh-setup-code`) | `settings-connection/before-connect-prod-world.jpg`, `settings-connection/connected-page.jpg`, `settings-connection/connected-after-setup-code.jpg` | One paste of an IRONROAD1 setup code into the single setup-code field filled the address (https://localhost:8443) and keys and the app connected (Settings shows Connected). |
| Skill training history keeps refreshing (`sh-skill-history-refresh`) | `skill-detail/biceps-xp-history.jpg` | Biceps training history loads its rows (Lat Pulldown, Seated Cable Row) with no "couldn't be updated" error. |
| The skills panel reads like OSRS (`sh-skill-panel`) | `skills/skills-grid.jpg` | Top rail Skills icon is a bar chart; tiles read level over base (69/69) with no /99. |
| Workout log screen (`sh-workout-log`) | `log-workouts/workouts-list.jpg` | Adventure Log lists the newest session first with total XP, per-skill breakdown and the XP multiplier. |
| Workout Energy shows only its XP multiplier (`tf-energy-receipt-multiplier`) | `log-workouts/workouts-list.jpg` | Workout row shows ENERGY COST -23 Energy and XP x1.00, with no 'Original Energy estimate' line. |
| Lamp result keeps the lamp; skill card beside the XP (`tf-lamp-ritual-pacing`) | `lamp-ritual/lamp-result.jpg` | After hold-to-rub the result keeps the lamp drawn, with a small Quads skill card to the left of +22 XP (no full-screen skill icon); one lamp spent, 2 left. |
| Item collection shows the pictures it already has (`tf-log-item-images`) | `collection-log/item-collection.jpg` | Found items show their artwork (barbell, boots); unfound items show silhouettes; no blank tiles. |
| Fold routine folders in the planner (`tf-planner-folders`) | `forecast/add-to-day-folded.jpg`, `forecast/add-to-day-folder-open.jpg`, `forecast/add-to-day-search-opens.jpg` | Add-to-day sheet: routine folders start folded with routine/session counts; tapping one unfolds it; searching 'Push' opens the folders holding matches. |

## Looked at and still held

- `tf-planner-repeat`: past Hevy sessions are listed, but no Apple Health activity was shown in the list.
- `pr-pause-repeat-fix`: turning the pause off did not take effect on the rig, so a second pause could not be staged.
- `tf-skill-icon-size`: needs a before-and-after comparison, which a single capture cannot give.
- `tf-planned-workout-page`: the planned page shows a "not estimated" notice for an unknown exercise, not the "unweighted exercise" notice the item describes.
- `en-debits`, `en-ledger`: the rig replays workouts faster than real time, so Energy reads 0 and every entry shows +0. The spending history cannot be shown honestly here.
- `it-repeat-drops`: kit in the review bag opens its details directly, with no Drop action to show.
- `nt-reward-opening-animation`: the review mode opens the chest already open, so the opening motion was not captured.
- Fight items (`fi-screens`, `fi-telegraph`, `fi-session-model`, `it-bag-ui`): the practice fight works in the Debug demo, but fights are closed in the shipped app, so players cannot reach them yet.
- Lift-art batches 8, 10, 11, 14, 15, 19, 22 and 23: one or more of their lifts are named differently in Hevy (for example Butterfly (Pec Deck), Kettlebell Goblet Squat, Triceps Rope Pushdown) or merge into another lift's row, so this sample does not show their own picture.

