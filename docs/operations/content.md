# Editing the diary content file

The achievement diaries — what tasks they hold, what ticks each one, what a tier pays out — no
longer live in the app's Swift code. They live in one file in the repository,
`content/ironroad-content.sqlite`, that you edit directly in DataGrip. Adding a task, retiming a hold,
adding a whole new diary: all of it is editing rows in that file, then running one check and one publish
command. No app rebuild, and no pull request just to reword a task.

## Opening the file

Open `content/ironroad-content.sqlite` in DataGrip as you would any other SQLite file. It holds four
tables (below). Edit cells directly — DataGrip writes each edit to the file as you move off a row, so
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

- **`diary`** — one row per diary (eight today: Barbell, Dumbbell, Calisthenics, Core, Road, Hills,
  Water, Mobility). `id` is the short lowercase name used everywhere else (`barbell`, `road`, …); `position` sets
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
  which diary and tier it belongs to, its position within the tier, which of the 22 kinds of check ticks
  it, and that kind's own columns filled in (every other number column stays empty — see below).
- **`diary_reward`** — one row per item a tier pays out once every task in it is ticked and the tier is
  claimed. Usually one lamp per tier, plus a cosmetic on an Elite tier, e.g. `barbell` / `easy` /
  `lamp_lesser` / quantity `1`.

## The 22 kinds of check

Every `diary_task` row picks one `check_kind`. That choice decides which of the row's other columns must
be filled in — every column its kind doesn't use stays empty — and what "done" means. Below is one real
row for every kind, exactly as it sits in the file today.

| `check_kind` | Worked example | Ticks when |
|---|---|---|
| `log_lift` | `barbell.easy.bench-press`: "Log a working set of the barbell bench press." (`movement=bench`) | a working set of the movement is logged |
| `distinct_lifts` | `barbell.easy.five-lifts`: "Log five different barbell lifts." (`movement=barbell-any`, `count=5`) | `count` different titles of the movement are logged |
| `reps_in_one_set` | `calisthenics.easy.push-ups-10`: "Do ten push-ups in one set." (`movement=push-up`, `repetitions=10`) | one set reaches `repetitions` |
| `load_for_reps` | `barbell.medium.bench-75pc-x5`: "Bench press three quarters of your body mass for five repetitions in one set." (`movement=bench`, `repetitions=5`, `body_mass_ratio=0.75`) | one set lifts `body_mass_ratio` × body mass for `repetitions` |
| `added_load_for_reps` | `calisthenics.hard.weighted-pull-25pc-x5`: "Do five pull-ups or chin-ups with a quarter of your body mass added." (`movement=weighted-pull-or-chin-up`, `repetitions=5`, `body_mass_ratio=0.25`) | one set adds `body_mass_ratio` × body mass for `repetitions` |
| `estimated_max` | `barbell.hard.bench-125pc`: "Reach an estimated one-rep max of 1.25 × body mass on the bench press." (`movement=bench`, `body_mass_ratio=1.25`) | an estimated one-rep max reaches `body_mass_ratio` × body mass |
| `estimated_max_with_rep_limit` | `barbell.medium.standard-bench-100pc`: `movement=standard-bench-press`, `body_mass_ratio=1`, `repetitions=10` | estimated one-rep max from working sets of 2 through `repetitions` reps; `repetitions` is the upper limit, within the diary judge's existing 12-rep ceiling |
| `estimated_total` | `barbell.hard.total-500pc`: "Reach a barbell total of 5 × body mass: your best estimated squat, bench press and deadlift added together." (`movements=squat\|bench\|deadlift`, `body_mass_ratio=5.0`) | the best estimated maxima of `movements` add up to `body_mass_ratio` × body mass |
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
`Sources/IronroadCore/Content/BuiltInContent.swift` — the compiled copy of the same list the app and
server ship with before anything is published. `check` does the rewriting; you only need to commit the
result together with your edit to the SQLite file, in the same commit.

Add `--movements` to also print, for every movement row, exactly which Hevy exercise titles it currently
matches — useful when adding a movement or narrowing/widening one's rules, to see the effect before you
commit it. This is also the one check that runs only locally, against a captured Hevy exercise library, not
your live Hevy account — it does not happen again when you publish, so it is worth running whenever a
change touches a movement.

## Build storage

The default scratch directory is `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/content-tool`. Before starting Swift, the helper requires the mounted volume UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, write access and at least 5 GiB free. A missing or different drive stops the command; it never automatically builds inside the repository. A scratch, package-cache, module-cache or temporary-directory symlink that escapes the verified destination also stops it.

`IRONROAD_CONTENT_SCRATCH` remains an explicit absolute-path override for a dedicated build directory authorised on that machine, including the documented laptop exception. An override naming the approved SSD still verifies its mount and UUID. Empty or relative overrides are refused. Swift package/module caches and per-process temporary files stay under the chosen scratch directory. Existing small SwiftPM configuration and trust files retain their normal locations.

## Checking and committing

Once `check` is clean, commit both files it touched:

```
git add content/ironroad-content.sqlite Sources/IronroadCore/Content/BuiltInContent.swift
git commit -m "Content: <what changed>"
```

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
below); a file over 1 MiB (every diary, task and movement together — a long way off today's totals) is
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
undo it by publishing an older, known-good copy of the file, rather than trying to edit your way back to
it by hand:

```
git log -- content/ironroad-content.sqlite
git show <old-commit>:content/ironroad-content.sqlite > content/ironroad-content.sqlite
```

Then run `check` and `publish` exactly as normal — publishing an older copy is just another publish, and
the server always serves whichever version was published most recently, whatever its content.

## What still needs code

Three things can't be done from the file alone, and need a small change to the Swift checker plus a
normal pull request:

- **A new kind of check.** The 22 in the table above are everything the judge currently understands; a
  task needing a twenty-third kind of rule needs that rule built into the judge first.
- **A new activity kind.** Today's set is running, walking, hiking, swimming, rowing, paddling, yoga,
  pilates, stretching and mindAndBody; a genuinely new one needs the same kind of work.
- **A new icon picture.** A diary's `icon` can only name a picture the app already carries (the diaries' own
  icons, plus four spares: star, flame, shield, compass). Typing a name the app doesn't have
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
