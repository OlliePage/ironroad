# Editing the diary content file

The achievement diaries — what tasks they hold, what ticks each one, what a tier pays out — no
longer live in the app's Swift code. They live in one file in the repository,
`game/content/ironroad-content.sqlite`, that you edit directly in DataGrip. Adding a task, retiming a hold,
adding a whole new diary: all of it is editing rows in that file, then running one check and one publish
command. No app rebuild, and no pull request just to reword a task.

## Opening the file

Open `game/content/ironroad-content.sqlite` in DataGrip as you would any other SQLite file. It holds the four
diary tables (below), four exercise attribution tables ("Exercise attribution tables", further down)
and five item tables ("Item tables", after those). Edit cells directly — DataGrip writes each edit to the file as you move off a row, so
there's no separate save step, but the file is only as safe as your last commit, so commit it once you're
happy with a batch of changes (see "Checking and committing").

DataGrip has a couple of habits worth knowing about before you hit them. It sometimes stores an
empty-looking cell as an empty string rather than a true blank, and it's easy to leave a stray space
around a reference such as a movement id. The check is forgiving of both — an empty-looking cell reads as
blank, stray spaces are trimmed. What it does refuse, with a plain message naming the table, the row and
the column rather than a raw SQL error, is a value of the wrong shape for its column: text in a column
that wants a number (typing `5 km` into `metres` refuses with `metres must be a number, not "5 km"`), or a
decimal in a column that wants a whole number (typing `2.5` into `weeks` refuses with `weeks must be a
whole number, not "2.5"`).

## The four tables

- **`diary`** — one row per diary (ten today: Barbell, Dumbbell, Calisthenics, Core, Road, Hills,
  Water, Mobility, Cycling, Prayer). `id` is the short lowercase name used everywhere else (`barbell`, `road`, …); `position` sets
  left-to-right order on the phone; `name` and `motto` are what Achievements shows; `icon` picks one of
  the app's built-in pictures (see "What still needs code" for an icon name the app doesn't recognise).
- **`movement`** — one row per barbell, dumbbell or bodyweight lift a diary task can recognise in a Hevy
  set, e.g. `bench`, `squat`, `pull-up-strict`. Each row is a set of matching rules against Hevy's own
  exercise titles and types. Three columns are easy to mix up, so take them slowly: `any_of` needs at
  least one of its listed words somewhere in the title, `all_of` needs every one of them, `none_of` needs
  none of them. The real `bench` row is type `weight_reps`, `all_of` `bench press|barbell` — the title
  must contain both "bench press" and "barbell" together, so "Bench Press (Barbell)" matches but "Bench
  Press (Dumbbell)" does not — and `none_of` `incline|decline|close grip`, primary muscle `chest`. You are
  never editing a Hevy title directly — you are editing the rule that decides which of Hevy's real titles
  count.
- **`diary_task`** — one row per task on a diary's Easy/Medium/Hard/Elite ladder: the text a player reads,
  which diary and tier it belongs to, its position within the tier, which of the 23 kinds of check ticks
  it, and that kind's own columns filled in (every other number column stays empty — see below).
- **`diary_reward`** — one row per item a tier pays out once every task in it is ticked and the tier is
  claimed. Usually one lamp per tier, plus a cosmetic on an Elite tier, e.g. `barbell` / `easy` /
  `lamp_lesser` / quantity `1`.

## Exercise attribution tables

Every set a player logs earns lifting XP, and these four tables decide which muscle skills receive it. Ollie
ruled on 12 October 2026 that the split is authored per exercise from cited research, kept as rows here so
anyone can inspect it, audit it and change it, instead of following Hevy's own muscle tags.

- **`exercise_attribution`** — one row per Hevy exercise (`template_id` is Hevy's id, for example `79D0BB3A` for
  Bench Press (Barbell)). It holds the exercise's `title`, a `movement_key` that groups variants of one
  movement, `basis` (`direct`: a cited study measured this exercise; `analogy`: borrowed from the closest
  measured movement; `anatomy`: reasoned from the joint actions), `confidence` (`high`, `medium`, `low`), and
  the `rationale`, `notes` and `verification` text saying why. An exercise with a row here and no rows in the
  next table scores nothing: stretches, warm-ups, yoga and neck work are set up that way on purpose.
- **`exercise_attribution_skill`** — which skills the exercise trains. One row per `template_id` and `skill`
  (one of chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves, core), with a
  `role` of `main` or `supporting`. There are only two levels, and no percentage is stored: a **main** muscle
  gets 100% of the set's XP and a **supporting** muscle 33%. So Bench Press (Barbell), with chest main and
  triceps and shoulders supporting, pays 100% to Chest and 33% each to Triceps and Shoulders. An exercise has
  at most three main muscles, and supporting muscles need at least one main.
- **`citation`** — one row per source, with a readable `id` such as `snarr-2017` (a letter is added when two
  sources share author and year), the `authors`, `year`, `title`, `source` (journal, volume, pages) and an
  `https` `url`, normally the DOI.
- **`exercise_attribution_citation`** — which sources back which exercise. An exercise whose `basis` is
  `direct` or `analogy` must list at least one.

An exercise with no row at all (a template Hevy adds later) falls back to Hevy's own muscle tags. In that
fallback each skill is counted once, at its largest share, so Hevy tagging lats, upper back and traps does
not pay Back three times.

**Custom exercises**, the ones a player makes in Hevy, earn nothing under scoring versions 1 to 7. Versions 8
and 9 score one that has a row here like any other exercise; 9 is the one new workouts take. With no row, nobody has
looked at whether it is a lift, a stretch or a home bike, so it scores only as loaded work: its Hevy type is
weight and reps or weighted bodyweight, its main muscle has a skill (cardio, full body, other, neck, abductors
and adductors have none), and only the sets with a weight above zero count. Those sets use the fallback above.
Everything else (timed, reps only, distance, assisted, or no weight typed) is skipped, and the workout's page
says that nobody has reviewed the exercise yet. To review one, add its row; as for any exercise, a row with no
skills means it scores nothing.

**Changing a split.** Open `game/content/ironroad-content.sqlite` in DataGrip and edit `exercise_attribution_skill`:
change a `role`, add a row, or delete one. Put the reason in the exercise's `rationale`, and add the source
to `citation` and `exercise_attribution_citation` if there is one. Then run
`python3 tools/content/content.py check`. It refuses an unknown skill or role, a skill listed twice, more than
three main muscles, supporting muscles with no main, a `direct` or `analogy` row with no citation, a citation
id that does not exist, a citation without a title or an `https` url, and, on the machine holding the captured
Hevy library, any lifting exercise in `tools/qa/fixtures/exercise-templates.json` that has no row. When it is clean
it rewrites `game/sources/IronroadCore/Content/BuiltInContent.swift`; commit both files together.

**How a change reaches players.** The attribution tables are read from the copy compiled into the server
binary, not from a published document. `content.py publish` deliberately leaves them out, so a live publish
does not change scoring. A change takes effect at the next server release; it then applies to workouts
logged from that point. Workouts already scored keep their old split until you run the
`ironroad-server reattribute` step in the "Reattribute lifting XP" section of
`docs/operations/production-runbook.md`. That step only divides again what was scored. A custom exercise, or
one of its sets, that was skipped for want of a row still counts for nothing until its workout is read from
Hevy again, which any edit to the workout in Hevy brings about (a note is enough).

## Item tables

Five more tables hold the item catalogue: every weapon, piece of armour, food, potion and so on, the odds
of gear and mixing ingredients dropping from a workout, and the mixing recipes. They sit in the same file and
you edit them the same way.

- **`item`** — one row per item. `id` is the lower-case snake_case name the game uses (`stack_pin_dirk`).
  `position` orders the items and the numbers step by 10, so you can slot a new item between two others by
  giving it a number in the gap. `name` is what the player sees and `kind` is weapon, armour, food, potion
  and so on. `slot` is where armour or a weapon is worn, and `requirement_skill` with `requirement_level`
  is the level needed to wear it (checked against the player's best-ever level, not today's). Lifting outfit
  pieces put `any_lifting` there: the level can be in any one lifting skill. `defence` is
  what armour blocks, `heals` is what food restores, and `potion` with `potion_percent` is what a potion
  does. `sell_price` is left over from the days of coins: it only settles which of two items of one price in
  Kinetics is worth more when a lost fight decides what stays. `two_handed` is 1
  for a weapon that fills both hands. `set_id` groups items that belong to one set.
- **`ledger_side`** — 1 marks an item that touches the player's experience ledger (lamps, fragments, the
  ledger potions, the Ironbound Barbell, and the whey, creatine and shakes used for mixing). Such an item can
  never drop as fight gear, can never be sold, and is never stocked as rotating shop gear. Leave it 0 for
  ordinary gear.
- **`sold_in_shop`** — 1 lets the shop stock the item, 0 keeps it out. A new row starts at 1. A weapon or
  piece of armour that workouts drop must have 0, because it is found and never bought. The column applies to
  weapons, armour, food and potions alike.
- **`asset_name`** — the name of the picture. The check refuses a name that is in neither
  `app/sources/Shared/SkillAssets.xcassets` nor `app/sources/iOS/RoadwardenAssets.xcassets`, unless the item's id is in
  `game/tests/Allowlists/catalogue-art-gaps.txt`, the list of items still waiting for a picture. The app draws a
  bronze box for those.
- **`damage_skills`** — the lifting skills a weapon hits with, separated by `|`, for example `back|shoulders`.
  The average of the player's levels in them decides how hard it hits. Every weapon needs at least one;
  leave it blank for everything else. A change applies to fights opened after it, never to one under way.
- **`log_group`** — where the item log shows the item: `workouts`, `monsters`, `clues` or `visitors`. An item
  with a `gear_drop` or `diary_reward` row must have one. Blank keeps it out of the log, which only suits
  something nobody can find (coins).
- **`log_when_found`** — 1 hides the item from the log until the player has found one. 0 lists it for
  everybody, as not found yet. Everything a recipe takes or makes has a 1: the server lists those for
  everybody while mixing is switched on, and hides them again if it is switched off.
- **`examine`** — what the bag says about the item when you open it. Blank reads "Stored in your inventory."
- **`rarity`** — `common`, `uncommon`, `rare`, `epic` or `legendary`. A drop holding only common items gets the
  small celebration, anything else the big one. It never sets the odds, which are in `gear_drop`. Blank means
  that nobody has decided yet, which is not the same as common.
- **`sell_thousandths`** — what the shop pays for one, in thousandths of a Kinetic: 250 is a quarter. The shop
  charges four times that. Weapons and armour are 2000, 4000 or 8000 by tier; food, draughts and cosmetics are
  250 for common, 500 for uncommon and 1000 for rare. Blank means that nobody has decided a price: the item is
  never bought, sold or stocked, and a lost fight counts it as the dearest priced item of its sort whose
  `sell_price` is no higher. Git cannot join two versions of the content file, so the prices are also kept in
  `docs/superpowers/plans/2026-12-22-next-features/prices.sql`, which puts them back and says how. The equipment
  ladder's 37 items, prices included, are put back by `tools/content/rows/equipment_ladder.py`.
- **`item_move`** — a weapon's two attacks, one row each. `item_id` names the weapon and `position` 1 is
  the cheap first attack, 2 the dear second attack. Each has a `name`, a `power` from 1 to 99, a
  `damage_type` (the same for both), a `stamina_cost` (1 for the first, 2 for the second) and a
  `stagger_percent` from 0 to 100.
- **`gear_drop`** — one row per weapon, armour piece or mixing ingredient that can drop from a workout.
  Prayer and Endurance gear has rows here too, and each piece rolls only in a session of its own kind.
  `one_in` is "1 in N per full-size workout of 1,250 base XP": 150 means a full-size workout has a 1 in 150
  chance, and smaller workouts scale the chance down in proportion. It must be at least 1. The only
  ledger-side items allowed here are mixing ingredients: a recipe must need the item, no recipe may make it,
  and no other workout roll may already pay it, or it would drop more often than its approved odds.
  Ingredients roll only while mixing is switched on (`IRONROAD_ITEM_MIXING`).
  A row for a weapon or armour piece also lets the "Next to wear" panel on the Watch skill pages name the
  item, because that panel names only gear that can drop today.
- **`item_recipe`** and **`item_recipe_input`** — what mixing makes and what it uses up. A recipe names its
  `output_id` and `output_quantity`; each input row names the recipe, one ingredient and how many it takes.

**Adding an item.** A weapon, a piece of armour or a cosmetic takes rows and a picture, and no Swift:

1. Put the picture in `app/sources/Shared/SkillAssets.xcassets/Items` as an image set, the way
   `Item_stack_pin_dirk.imageset` is. If there is none yet, add the item's id to
   `game/tests/Allowlists/catalogue-art-gaps.txt` instead. The package's tests and the iPhone's both read that
   list.
2. Add its `item` row. A weapon goes in slot `weapon` and needs a lifting skill in `requirement_skill`, a
   `requirement_level` (1 lets anybody use it), its `damage_skills` and its two `item_move` rows. Armour goes in
   any other slot, needs some `defence` (Prayer and Endurance gear may have none), and may ask for a level in `endurance`, `flexibility` or `prayer`, or
   in `any_lifting`, which means whichever lifting skill gets there first.
3. Say how a player gets one. Workouts drop weapons and armour: add a `gear_drop` row and set `sold_in_shop`
   to 0. Diaries give cosmetics, which ask for no level: add a `diary_reward` row. Set `log_group` to
   `workouts` either way.
4. Fill in `examine` and `rarity`, or leave them blank.
   What a piece of Prayer or Endurance gear adds, and a second skill it asks for, are not in the table. They are
   scoring rules, so they sit in `SkillGearRules` (`game/sources/IronroadCore/SkillGear.swift`) with a version. Never
   change a number there that has already paid somebody: add a new version.
5. Run `python3 tools/content/content.py check`, and commit the file, the compiled copy and the picture
   together. If the picture was waiting in `game/tests/Allowlists/armoury-v1-deferred.txt`, delete its line there:
   a test fails until you do.

If the new piece is among the best a level-30 character can wear, `FightPropertyTests` fails and names it.
That is on purpose, because the balance tests fight in the best gear there is: put the new name in, and look
at what else moved. Two more rules look at the whole list rather than at one row, so the tests hold them and the
check does not: no more than a quarter of all weapons may ask for the same skill, and the pieces of one armour
set must ask for at least two skills between them.

Some things still need Swift. Food, potions, lamps, fragments and new mixing recipes need a rule that gives
them out or uses them. What a creature or a gathering spot drops is in `SpeciesRegistry` and `GatherTables`,
and is a separate piece of work: the phone works out a fight's loot itself, so a new row there fails fights
on every phone that has not updated. Outfit pieces from fights are apart from that: the server rolls for them, and
`FightGearOdds` in `game/sources/IronroadCore/FightGear.swift` is the whole table.

**Changing an item.** Edit the cells in DataGrip, then run `python3 tools/content/content.py check`. To give
an item another name, change its `name` and never its `id`. The check refuses all of these, each with the
table, row and column named:

- a kind, slot, skill, damage type, log group or rarity that does not exist, a level outside 1 to 99, a negative
  number where none is allowed, and an item or attack without a name;
- a price in Kinetics that is not one of those above, that does not match the item's rarity, or that is given to
  coins or to a `ledger_side` item other than a weapon;
- a weapon outside the weapon slot, without damage skills, without a lifting skill and level to ask for, or
  without exactly two attacks of one damage type that cost 1 stamina and then 2;
- armour without a slot, or without any defence unless it is Prayer or Endurance gear, or that asks for a skill other than Endurance, Flexibility or Prayer
  (or `any_lifting`), and anything but a weapon in the weapon slot;
- a lifting outfit with a piece missing, a piece that asks for one named skill, or no piece at the level where
  workouts start finding it. Workouts find outfit pieces by a roll of their own, so these have no `gear_drop`
  row;
- a `gear_drop` row for the wrong sort of item, a weapon or piece of armour that drops and is on sale as well, a
  dropped or diary item without a log group, and an item that the log lists for everybody and that asks for a
  level, but that no workout drops;
- a missing picture, a diary reward that names an item that is not in the table, and a name, attack or
  description that breaks the app's wording rules (an attack called "Swing", say, because that is also an
  exercise);
- an item that was there at the last check and is gone, or whose `log_group` has gone blank ("Retiring an item"
  below says why, and what to do instead).

When it is clean it rewrites `game/sources/IronroadCore/Content/BuiltInContent.swift`, so commit both files
together. The summary line counts the items, moves and gear drops, and a second line lists the ids of any items
added, changed or removed since the last check.

Tests hold every item that existed on 22 December 2026 to a frozen copy in
`game/tests/IronroadContentTests/Fixtures`, so changing one of those on purpose means changing its copy too. Newer
items have no copy.

**Retiring an item.** Delete its `gear_drop` or `diary_reward` row, keep its `item` row and its `log_group`, and
set `log_when_found` to 1. Whoever has one keeps it, and its place in their log; nobody else sees it any more.
Never delete the row of an item that has shipped, change its `id` or blank its `log_group`: players' bags and
logs are stored by that id, and nobody can fight while they wear a weapon whose row is gone. The check compares
the file with the compiled copy from the last one it passed, and refuses all three.

An item that no release has ever had is different, for example one you added this morning and now want under
another id. Say so, once for each such item, and the check lets it go:

```
python3 tools/content/content.py check --never-shipped <item id>
```

**How a change reaches players.** `content.py publish` leaves the item tables out; it sends the diary
tables only. A fight is worked out on the phone and checked again by the server, so the two must hold the
same numbers, and for now that only happens when both are built from the same file. An item change
therefore needs an app release and a server deploy. Items cannot be published live yet.

## Rest facts

`rest_fact` holds the sentences the rest road shows under "Did you know?" when the player has no note of their own
for the next exercise. One row each: a lower-case `id`, a `position` (facts for one muscle are taken in this
order), a `muscle` (one of the eleven lifting skills, or blank for any exercise), the `text`, the `citation_id` of
its source in `citation`, and `evidence`: where the source says it, the figure, and the day it was read.

Open the source itself before adding a row, and have a second reader check the sentence against it. A fact says no
more than its source does and never advises. The check refuses a text over 70 characters (two lines of the strip on
an iPhone) or without a full stop, the same text twice, an empty `evidence`, an unknown muscle or citation, and
words the app's workout log rules refuse.

Facts are compiled into the app, so they reach players with the next app release; publishing does not carry them.

## The 23 kinds of check

Every `diary_task` row picks one `check_kind`. That choice decides which of the row's other columns must
be filled in — every column its kind doesn't use stays empty — and what "done" means. Below is one real
row for every kind, exactly as it sits in the file today.

| `check_kind` | Worked example | Ticks when |
|---|---|---|
| `log_lift` | `barbell.easy.bench-press`: "Log a working set of the barbell bench press." (`movement=bench`) | a working set of the movement is logged |
| `distinct_lifts` | `barbell.easy.five-lifts`: "Log five different barbell lifts." (`movement=barbell-any`, `count=5`) | `count` different titles of the movement are logged |
| `reps_in_one_set` | `calisthenics.easy.push-ups-10`: "Do ten push-ups in one set." (`movement=push-up`, `repetitions=10`) | one set reaches `repetitions` |
| `load_for_reps` | `barbell.medium.bench-75pc-x5`: "Bench press three quarters of your body weight for five reps in one set." (`movement=bench`, `repetitions=5`, `body_mass_ratio=0.75`) | one set lifts `body_mass_ratio` × body mass for `repetitions` |
| `added_load_for_reps` | `calisthenics.hard.weighted-pull-25pc-x5`: "Do five pull-ups or chin-ups with a quarter of your body weight added." (`movement=weighted-pull-or-chin-up`, `repetitions=5`, `body_mass_ratio=0.25`) | one set adds `body_mass_ratio` × body mass for `repetitions` |
| `estimated_max` | `barbell.hard.bench-125pc`: "Bench press 1.25 × your body weight for two reps." (`movement=bench`, `body_mass_ratio=1.25`) | an estimated one-rep max reaches `body_mass_ratio` × body mass |
| `estimated_max_with_rep_limit` | `barbell.medium.standard-bench-100pc`: `movement=standard-bench-press`, `body_mass_ratio=1`, `repetitions=10` | estimated one-rep max from working sets of 2 through `repetitions` reps; `repetitions` is the upper limit, within the diary judge's existing 12-rep ceiling |
| `estimated_total` | `barbell.hard.total-500pc`: "Squat, bench press and deadlift a combined 5 × your body weight." (`movements=squat\|bench\|deadlift`, `body_mass_ratio=5.0`) | the best estimated maxima of `movements` add up to `body_mass_ratio` × body mass |
| `hold` | `calisthenics.easy.hang-30s`: "Hang from a bar for 30 seconds." (`movement=hang`, `seconds=30`) | one hold lasts `seconds` |
| `volume_in_one_sitting` | `barbell.medium.sitting-5000kg`: "Move 5,000 kg on the bar in one sitting." (`movement=barbell-any`, `kilograms=5000`) | one workout moves `kilograms` |
| `total_volume` | `barbell.hard.volume-250000kg`: "Move 250,000 kg on the bar in all." (`movement=barbell-any`, `kilograms=250000`) | all workouts move `kilograms` |
| `total_reps` | `calisthenics.hard.pull-ups-1000`: "Do 1,000 pull-ups and chin-ups in all." (`movement=pull-or-chin-up`, `repetitions=1000`) | all workouts reach `repetitions` |
| `log_activity` | `hills.easy.hike`: "Go for a hike." (`activities=hiking`) | any one of `activities` is logged |
| `log_each_activity` | `water.easy.swim-row-paddle`: "Log a swim, a row and a paddle." (`activities=swimming\|rowing\|paddling`) | one of each of `activities` is logged |
| `activity_distance` | `road.easy.run-1km`: "Run 1 km in one outing." (`activities=running`, `metres=1000`) | one activity covers `metres` |
| `activity_pace` | `road.medium.5km-30min`: "Run 5 km in 30 minutes or less." (`activities=running`, `metres=5000`, `minutes=30`) | one activity covers `metres` in `minutes` or faster |
| `activity_duration` | `mobility.easy.ten-minutes`: "Do ten minutes of mobility work in one sitting." (`activities=yoga\|pilates\|stretching\|mindAndBody`, `minutes=10`) | one activity lasts `minutes` |
| `activity_climb` | `hills.easy.climb-100m`: "Climb 100 m in one outing." (`activities=running\|walking\|hiking`, `metres=100`) | one activity climbs `metres` |
| `total_distance` | `road.easy.total-25km`: "Cover 25 km on foot in all." (`activities=running\|walking\|hiking`, `metres=25000`) | activities cover `metres` in all |
| `total_duration` | `mobility.easy.two-hours`: "Do two hours of mobility work in all." (`activities=yoga\|pilates\|stretching\|mindAndBody`, `minutes=120`) | activities last `minutes` in all |
| `total_climb` | `hills.easy.total-500m`: "Climb 500 m in all." (`activities=running\|walking\|hiking`, `metres=500`) | activities climb `metres` in all |
| `climb_within` | `hills.elite.three-peaks`: "Climb 3,064 m inside 24 hours, the ascent of the National Three Peaks." (`activities=running\|walking\|hiking`, `metres=3064`, `window_hours=24`) | activities climb `metres` inside `window_hours` |
| `weeks_in_a_row` | `mobility.easy.two-weeks`: "Do mobility work in two weeks in a row." (`activities=yoga\|pilates\|stretching\|mindAndBody`, `minutes=10`, `weeks=2`) | `weeks` Monday-to-Sunday weeks in a row each reach `minutes` |

## Checking your edits

```
python3 tools/content/content.py check
```

This builds and runs a small Swift tool against the file. It either lists every problem in plain English —
naming the table, the row and the column — or prints a summary of what's there now and what changed since
the last check, for example "7 diaries, 125 tasks, 24 movements, 35 rewards; since the last commit: 2 tasks
added, 1 changed, 0 removed." It also rewrites a generated file that sits alongside the SQLite one,
`game/sources/IronroadCore/Content/BuiltInContent.swift` — the compiled copy of the same list the app and
server ship with before anything is published. `check` does the rewriting; you only need to commit the
result together with your edit to the SQLite file, in the same commit.

Add `--movements` to also print, for every movement row, exactly which Hevy exercise titles it currently
matches — useful when adding a movement or narrowing/widening one's rules, to see the effect before you
commit it. This is also the one check that runs only locally, against a captured Hevy exercise library, not
your live Hevy account — it does not happen again when you publish, so it is worth running whenever a
change touches a movement.

## What is still missing, and whose every file is

```
python3 tools/content/inventory.py
```

This compiles nothing and takes about two seconds. It goes through every item, creature, place, exercise, skill, pet,
visitor and diary, and says which have no words, numbers, way of being had, or picture, by the roadmap card that
brings it. It also goes through every picture, sound and font the apps carry and says by what right. The answer is
kept in `docs/operations/content-inventory.md`; after a change run it with `--write` and commit the table.

`--check` refuses something missing that `tools/content/inventory-gaps.json` does not list, something listed that
has since arrived, and a file that `tools/content/rights.json` does not account for. So a new picture needs an
entry there first: what it is, who made it and with what, and where that is written down.

A picture from Apple Image Playground also needs a label inside its own file that says an image model made it, and
`--check` refuses one without. Take it out of the app with Share, as a file, never by copying the window, and keep
that file as it came. `python3 tools/art/picture_label.py PICTURE.png` says what a file says of itself, `--say` writes
the label without touching a pixel, and the tools that cut and shrink a picture hand it on. List the picture under
"label" in its entry of `rights.json`.

## Build storage

The default scratch directory is `MacOffload/Development/Scratch/ironroad/content-tool` on whichever approved SSD is mounted, as for a TestFlight release: `/Volumes/2TB_SSD_Storage` on the M5 Mac mini, `/Volumes/1TB_SSD_Storage` on the other Mac. Before starting Swift, the helper requires that drive's own volume UUID (`tools/scripts/approved_ssd.py`), write access and at least 5 GiB free. A missing or different drive stops the command; it never automatically builds inside the repository. A scratch, package-cache, module-cache or temporary-directory symlink that escapes the verified destination also stops it.

`IRONROAD_CONTENT_SCRATCH` remains an explicit absolute-path override for a dedicated build directory authorised on that machine, including the documented laptop exception. An override naming the approved SSD still verifies its mount and UUID. Empty or relative overrides are refused. Swift package/module caches and per-process temporary files stay under the chosen scratch directory. Existing small SwiftPM configuration and trust files retain their normal locations.

## Checking and committing

Once `check` is clean, commit both files it touched:

```
git add game/content/ironroad-content.sqlite game/sources/IronroadCore/Content/BuiltInContent.swift
git commit -m "Content: <what changed>"
```

## Joining two branches

Git cannot merge the content file, so when two branches have both changed it, you keep one side's and put the
other side's changes back by hand:

1. Keep one side's `game/content/ironroad-content.sqlite`, and take the **other** side's
   `game/sources/IronroadCore/Content/BuiltInContent.swift`, whole. In a merge, `git checkout --ours` is the branch
   you are on and `--theirs` the one coming in; in a rebase they are the other way round.
2. Run the check. It names every item the other side has and yours does not, and refuses until each is back.
   It cannot do that for changed cells, or for diary tasks: compare those yourself, or keep each branch's change
   as SQL that can be run again.
3. Run it once more when it is clean, and commit both files.

Never take both files from the same side: the check then has nothing to compare, and says nothing changed.

## Publishing

```
python3 tools/content/content.py publish
```

This runs `check` first and stops if it finds a problem — nothing is ever published from a file that
doesn't check clean. It then asks which server: the test server on your own Mac, or the live server
everyone's phone talks to, confirming the address it plans to use (`https://localhost:8443` or
`https://ironroad.fly.dev` — press return to accept either, or type a different one, for example a QA
server on a different port). It asks for the publishing key next, reading it from `CONTENT_PUBLISH_API_KEY`
in your environment if it's set there, or asking for it with the input hidden if not. Publishing to the
live server asks you to type `PUBLISH` as a last check before anything is sent; typing anything else
cancels with nothing published.

**Publish to the test server first.** It runs on your own Mac (`docs/operations/qa-rig.md` covers starting
it) and nobody else's phone talks to it, so a mistake there costs nothing. Once the receipt looks right,
run `publish` again and choose the live server.

The tool prints the server's answer as a plain sentence either way: something like "Published version 4:
2 tasks added (road.hard.trail-half-marathon, road.hard.trail-full-marathon); 1 changed
(hills.medium.climb-1000m). Now live: 7 diaries, 127 tasks." on success, or the same kind of plain-English
problem list `check` would show if the server itself catches something. If a publish is
refused outright: a wrong or missing key means the server refused the publishing key; a mention of
`CONTENT_PUBLISH_API_KEY` not being set means publishing isn't switched on for that server yet (see
below); a file over 1 MiB (every diary, task and movement together, without the attribution and item tables, which are never published — a long way off today's totals) is
refused as too large.

Every successful publish ends with a reminder worth keeping in mind: **the list a phone receives only
changes when you publish.** Building and deploying a new version of the server does not touch it — if you
deploy a change that happens to touch diary code, the published list stays exactly as it was until you
run `publish` again.

## Creating the live publishing key

Publishing to the live server needs a secret, `CONTENT_PUBLISH_API_KEY`, that only you can set up, and
only once. Until it exists, the live option in `publish` will always be refused by the server — the
tool's own message says so plainly. This step is deliberately outside what this guide or the tool will do
for you: it never invents or prints a real key, and it never takes one as a typed command, only ever from
your own hidden input or the environment.

1. Generate a random key of at least 32 characters — your password manager's generator is the easiest way.
2. Save it there under something identifiable, e.g. "Ironroad CONTENT_PUBLISH_API_KEY".
3. From the repository, run:

   ```
   fly secrets import -a ironroad
   ```

   and paste one line:

   ```
   CONTENT_PUBLISH_API_KEY=<the key you just generated>
   ```

   then press Ctrl-D. `fly secrets import` reads what you paste rather than a command-line argument, so
   the key is never written to your shell history.

Fly redeploys the server with the new secret, and the live option in `publish` starts working the next
time you run it. This step is entirely yours to run — nothing else can switch live publishing on.

## Rollback

If a publish turns out wrong — a task that shouldn't have ticked, a typo that only shows once it's live —
undo it by publishing the diaries from an older, known-good copy of the file, rather than trying to edit your
way back to them by hand. Find that copy, then bring back its four diary tables and nothing else:

```
git log -- game/content/ironroad-content.sqlite
git show <old-commit>:game/content/ironroad-content.sqlite > /tmp/older-content.sqlite
sqlite3 -bail game/content/ironroad-content.sqlite <<'SQL'
ATTACH '/tmp/older-content.sqlite' AS older;
BEGIN;
DELETE FROM diary_reward;
DELETE FROM diary_task;
DELETE FROM movement;
DELETE FROM diary;
INSERT INTO diary SELECT * FROM older.diary;
INSERT INTO movement SELECT * FROM older.movement;
INSERT INTO diary_task SELECT * FROM older.diary_task;
INSERT INTO diary_reward SELECT * FROM older.diary_reward;
COMMIT;
SQL
```

If that prints an error, it has changed nothing. Do not copy the whole older file over this one: it lacks
whatever items and item columns were added since, and the check refuses a file that has lost any.

Then run `check` and `publish` exactly as normal — publishing an older copy is just another publish, and
the server always serves whichever version was published most recently, whatever its content.

## What still needs code

Three things can't be done from the file alone, and need a small change to the Swift checker plus a
normal pull request:

- **A new kind of check.** The 22 in the table above are everything the judge currently understands; a
  task needing a twenty-third kind of rule needs that rule built into the judge first.
- **A new activity kind.** Today's set is running, walking, hiking, swimming, rowing, paddling, yoga,
  pilates, stretching, mindAndBody, cycling, indoorCycling and mindful; a genuinely new one needs the same
  kind of work. An indoor bike's own distance and climb are never counted. Once Health marks a ride as
  indoor, every other copy of that ride, such as Hevy's, is treated the same way. So a distance, pace or
  climb task should name `cycling` alone.
- **A new icon picture.** A diary's `icon` can only name a picture the app already carries (the diaries' own
  icons, plus two spares: flame and shield). Cycling's compass and Prayer's star have no drawing of their own
  yet, so the phone shows the shield for both, as it does for Core and Mobility. Typing a name the app doesn't have
  doesn't break anything — `check` warns about it, and the phone just shows a plain book — but a real new
  picture needs an app update.

Everything else — new diaries, new tasks, retimed targets, reworded text, new movements, new rewards — is
editing rows, then `check`, commit, `publish`.


### Strength standards in diaries: rollout order

Deploy a server that understands `estimated_max_with_rep_limit` before publishing
this content. Publish and verify the five new tasks before releasing the app
that removes the standalone strength-standards panel. Old content still loads;
new content is not supported by older servers. Publishing remains an explicit
operator action, separate from checking this file.

The four new barbell tasks use a 2–10 repetition estimate window; existing
`estimated_max` tasks retain their 2–12 window. The dedicated `standard-*`
movements preserve strict strength-standard variants and captured Hevy movement
identities without changing older diary movement rows. Ten strict pull-ups
require an unweighted working set. Existing tasks, completions and tier reward
claims are retained; no old tier is paid again. An achievement shown by the old
standards screen from more than ten repetitions is not imported as completion
of a new task: the new task is evaluated from its qualifying evidence.

### The Cycling and Prayer diaries: rollout order

Players see nothing until the last step, and the order matters.

1. **Deploy the server.** An older one refuses a ride, and a phone sets aside anything the server refuses
   and never sends it again. So the server goes first, and once the new app is out it is not rolled back to
   a build from before these diaries. (Shown the new list, such a build serves the eight diaries compiled
   into it.)
2. **Release the app build** that reads rides from Apple Health, then open Achievements on the phone once.
   It sends every ride Health still holds since your first recorded workout, 50 at a time. Mindful time needs
   nothing from the phone: the server works it out from the Prayer awards it already holds.
3. **Publish** with `python3 tools/content/content.py publish`, test server first. The next workout, mindful
   sitting or look at Achievements judges your whole history against the new list. Each new diary sends one
   lock-screen notice at most, for the highest tier already finished, and every finished tier's lamp is
   there to claim.

If the list is published before the rides have arrived, each batch of 50 is judged as it lands, so a long
history can send more than one Cycling notice.

To take both diaries away again, publish the older file (see "Rollback"). Rewards already claimed stay
claimed, and publishing the newer file later never pays one twice.
