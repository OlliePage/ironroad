# Content pipeline and live diaries — design

**Status:** design approved section by section in conversation with Ollie on 23 September 2026; this
written spec awaits his review before planning.
**Supersedes, in part:** `docs/superpowers/specs/2026-09-22-diaries-design.md` (the catalogue typed into Swift,
permanent completions and their storage) and the permanence rule in `docs/product/2026-09-22-diaries.md`.
Everything else in those two documents stands: the seven diaries, the 125 tasks, the 22 kinds of check, the
judging rules and every fix the reviews made.
**Roadmap:** continues `it-diaries`; adds a new node `pl-content-pipeline` (the shared pipeline), on which
`it-self-serve-catalogue` will then depend.

## Why

Ollie, 23 September 2026, after the server side of the diaries was finished: ticks should not be
permanent and should be removable, for example by sliding a task; and the diaries should not be
hard-coded — a developer-friendly backend should let diaries and tasks be added and pulled through to the
phone dynamically, so that maintaining the lists stays cheap as they grow.

This follows the pattern Ollie set for items on 22 September (`it-self-serve-catalogue`): "every item …
becomes a row in a repository SQLite file he edits in DataGrip; … a validator refuses bad [rows]; one
publish command sends the list … to the server and the phone downloads [it], so no app rebuild. New
effect kinds still need code once. Not the live database edited by hand: a tracked file keeps history and
review." The same aim — adding content without spending tokens on code — applies to the diaries.

## Decisions

| Question | Ollie's answer |
|---|---|
| How the lists are edited | A SQLite file in the repository, edited in DataGrip |
| Scope | One shared content pipeline, diaries first; the item catalogue reuses it |
| How a tick goes away | Ticks follow the history, and a swipe strikes one out |
| How edits reach the live server | A publish command |
| The file, the tool, tick behaviour, the phone, the changes to built work | Sections 1–5 below, each approved |

Success: Ollie adds a task or a whole diary by editing rows, runs one check that explains any problem in
plain words, publishes, and sees it on the phone the same day without touching Swift; a wrong tick goes
with a swipe; fixing a workout in Hevy removes whatever the mistake earned.

## 1. The content file

`content/ironroad-content.sqlite`, tracked in git, opened in DataGrip. The file's schema version is its
`PRAGMA user_version` (1 for this design); the tool creates the file and upgrades its schema. Item tables
join the same file later (`it-self-serve-catalogue`). Lists inside one cell are separated by `|`, with
surrounding spaces ignored.

```sql
CREATE TABLE diary (
    id       TEXT PRIMARY KEY,         -- lowercase letters, digits and hyphens: "road"
    position INTEGER NOT NULL,         -- order on the phone
    name     TEXT NOT NULL,            -- "Road" (the phone shows "Road Diary")
    motto    TEXT NOT NULL,            -- "distance and pace on foot"
    icon     TEXT NOT NULL             -- a name from the app's icon set, see section 4
);
CREATE TABLE movement (
    id                       TEXT PRIMARY KEY,  -- "dumbbell-row"
    note                     TEXT,              -- for the author; never shown
    types                    TEXT NOT NULL,     -- Hevy exercise types: "weight_reps|reps_only"
    any_of                   TEXT,              -- the title contains at least one
    all_of                   TEXT,              -- the title contains every one
    none_of                  TEXT,              -- the title contains none
    exact_titles             TEXT,              -- titles accepted exactly, whatever the words
    primary_muscles          TEXT,              -- Hevy primary muscle groups accepted
    excluded_primary_muscles TEXT,              -- Hevy primary muscle groups refused
    any_title                INTEGER NOT NULL DEFAULT 0  -- 1: every title of the types counts
);
CREATE TABLE diary_task (
    id               TEXT PRIMARY KEY,  -- "<diary>.<tier>.<slug>": "road.easy.run-5km"
    diary_id         TEXT NOT NULL REFERENCES diary(id),
    tier             TEXT NOT NULL CHECK (tier IN ('easy', 'medium', 'hard', 'elite')),
    position         INTEGER NOT NULL,  -- order within the tier
    text             TEXT NOT NULL,     -- "Run 5 km in one outing."
    detail           TEXT,              -- optional second line
    check_kind       TEXT NOT NULL,     -- one of the 22 below
    movement         TEXT REFERENCES movement(id),
    movements        TEXT,              -- movement ids, for estimated_total only
    activities       TEXT,              -- activity kinds: "running|walking|hiking"
    count            INTEGER,
    repetitions      INTEGER,
    body_mass_ratio  REAL,
    kilograms        REAL,
    metres           REAL,
    seconds          REAL,              -- holds
    minutes          REAL,              -- activity durations, pace targets, weekly minimum
    window_hours     REAL,
    weeks            INTEGER
);
CREATE TABLE diary_reward (
    diary_id TEXT NOT NULL REFERENCES diary(id),
    tier     TEXT NOT NULL CHECK (tier IN ('easy', 'medium', 'hard', 'elite')),
    item_id  TEXT NOT NULL,             -- an id in the item catalogue: "lamp_lesser"
    quantity INTEGER NOT NULL DEFAULT 1 CHECK (quantity > 0),
    PRIMARY KEY (diary_id, tier, item_id)
);
```

### The 22 kinds of check

Each kind maps one to one onto a case of today's `DiaryRequirement`; the judge's behaviour is unchanged.
A row fills exactly the columns its kind names and leaves every other number column empty.

| `check_kind` | Ticks when | Columns |
|---|---|---|
| `log_lift` | a working set of the movement is logged | movement |
| `distinct_lifts` | `count` different titles of the movement are logged | movement, count |
| `reps_in_one_set` | one set reaches `repetitions` | movement, repetitions |
| `load_for_reps` | one set lifts `body_mass_ratio` × body mass for `repetitions` | movement, body_mass_ratio, repetitions |
| `added_load_for_reps` | one set adds `body_mass_ratio` × body mass for `repetitions` | movement, body_mass_ratio, repetitions |
| `estimated_max` | an estimated one-rep max reaches `body_mass_ratio` × body mass | movement, body_mass_ratio |
| `estimated_total` | the best estimated maxima of the `movements` add up to `body_mass_ratio` × body mass | movements (2 or more), body_mass_ratio |
| `hold` | one hold lasts `seconds` | movement, seconds |
| `volume_in_one_sitting` | one workout moves `kilograms` | movement, kilograms |
| `total_volume` | all workouts move `kilograms` | movement, kilograms |
| `total_reps` | all workouts reach `repetitions` | movement, repetitions |
| `log_activity` | any one of the `activities` is logged | activities |
| `log_each_activity` | one of each of the `activities` is logged | activities (2 or more) |
| `activity_distance` | one activity covers `metres` | activities, metres |
| `activity_pace` | one activity covers `metres` in `minutes` or faster (pro rata over a longer one) | activities, metres, minutes |
| `activity_duration` | one activity lasts `minutes` | activities, minutes |
| `activity_climb` | one activity climbs `metres` | activities, metres |
| `total_distance` | activities cover `metres` in all | activities, metres |
| `total_duration` | activities last `minutes` in all | activities, minutes |
| `total_climb` | activities climb `metres` in all | activities, metres |
| `climb_within` | activities climb `metres` inside `window_hours` | activities, metres, window_hours |
| `weeks_in_a_row` | `weeks` Monday-to-Sunday weeks in a row each reach `minutes` | activities, weeks, minutes |

Activity kinds are the judge's: `running`, `walking`, `hiking`, `swimming`, `rowing`, `paddling`, `yoga`,
`pilates`, `stretching`, `mindAndBody`. A brand-new kind of check, or a new activity kind, is the one change
that needs code.

### What the check refuses (the checker)

One checker in Swift, shared by the tool, the server and the tests, returns every problem at once, each
naming the table, the row and the column, in plain words, for example
`diary_task road.easy.run-5km: activity_distance needs metres` or
`movement dumbbell-row matches no Hevy exercise`. It refuses:
- an empty or badly shaped id, a duplicate id, a task id whose diary or tier part disagrees with its row;
- a task, reward or movement reference that does not exist; a diary with no tasks at all; a reward on a
  tier that has no tasks (a tier with no tasks is hidden on the phone and cannot be claimed, so a diary
  can be built up one tier at a time);
- an unknown `check_kind`, activity kind or Hevy exercise type; an icon name that is not lowercase letters,
  digits and hyphens;
- a missing column the kind needs, or a filled number column it does not use;
- a number that is not finite or not positive, a `count` below 2 for `distinct_lifts`, fewer than 2
  entries where the table says 2 or more;
- task text or detail that breaks the record-tier wording rules (`DisplayCopyPolicy`, context `diaries`),
  or a diary name or motto that breaks the instruction-tier rules (context `diaryNotices`);
- a reward item id missing from the item catalogue;
- (local check only) a movement that matches no built-in exercise in the captured Hevy library
  (`qa/fixtures/exercise-templates.json`); `check --movements` lists what each movement matches.

It also prints a warning that does not block: an icon name outside the app's icon set (the phone will show
a book). (A proposed second warning, for wording that no longer mentions the check's number, was dropped
on 23 September while planning: it would fire on "three quarters of your body mass" and teach the reader to
ignore warnings.)

## 2. The readable copy, the tool and publishing

**Readable copy.** The check writes `Sources/IronroadCore/Content/BuiltInContent.swift`: generated Swift
holding the tables as pretty-printed JSON rows with sorted keys, so a pull request shows exactly which rows
changed. It is committed with the SQLite file, and it is the list built into the server and the app. It is
compiled Swift rather than a SwiftPM resource because the server image ships only the `ironroad-server`
binary, and a missing resource bundle would crash `Bundle.module` at runtime (amended 23 September while
planning). A test reads the SQLite file and fails if the compiled copy is out of date, so a forgotten check
cannot ship.

**The tool Ollie runs.** `python3 tools/content/content.py` (standard library only, inside the repository):
- `check` builds and runs the Swift `ironroad-content` executable, which reads the SQLite file, runs the
  checker, writes the JSON copy and prints either the problems or a summary ("7 diaries, 127 tasks, 26
  movements; since the last commit: 2 tasks added, 1 reworded"). It prints the build and scratch paths it
  uses; on the SSD machine the scratch path is on the SSD, overridable with `IRONROAD_CONTENT_SCRATCH`.
- `publish` runs `check`, then asks which server (test or live) and confirms the address, reads the
  publishing key from `CONTENT_PUBLISH_API_KEY` or asks for it without echo, asks for an explicit
  confirmation before the live server, uploads the JSON, and prints the server's answer (the new version
  number and what changed, or the server's list of problems).
- Rolling back means checking out an older copy of the file from git and publishing it.

**The server.** `POST /content` accepts the whole content document (JSON, up to 1 MiB) with the new
`contentPublish` credential (`CONTENT_PUBLISH_API_KEY`). It runs the same checker (without the Hevy-library
check), answers 400 `content_invalid` with the list of problems, or stores the document as the next
numbered version in `content_version` and switches every later request to it at once, answering 200
`{"version": n, "diaries": 7, "tasks": 127, "added": [ids], "changed": [ids], "removed": [ids]}`, where the
task lists compare with the previous version. Publishing an identical document answers 200 with the
existing version number and empty lists, storing nothing. Without a configured key the route answers 503
`content_publishing_unavailable`. At boot the server uses the latest published version, or the built-in
copy when nothing has been published. After the first publish, the live list changes only by publishing;
deploying a build does not replace a published list (the tool says so when it publishes).

**The key.** `CONTENT_PUBLISH_API_KEY` is a new optional secret, at least 32 random characters, distinct from
the other keys, checked in constant time like them. Ollie creates it on the live server when he wants to
publish there; until then live publishing is off. The QA server's `reset` generates one for a fresh
`qa.env`, and adds one to an existing `qa.env` that lacks it (filling an absence, never rotating an existing
key).

## 3. How ticks behave

**Live judging.** Every `GET /diaries` judges the current list against the current history: the stored
Hevy workouts (deleted ones excluded, edits applied as re-ingested), the uploaded Health activities, the
body-mass readings and the decay pauses. Nothing is locked in. A tick shows the date and the evidence of
the first thing that earned it, exactly as the judge dates it today; a weekly streak is dated to the session
that brought its final week up to the weekly minimum (amended 23 September while building: dating it to the
week's latest session let every later session that week move the tick and repeat the congratulation).

**Strikes.** `POST /diaries/tasks/:taskID/strike` records a strike against the task and the evidence
currently ticking it: the workout for a lift kind; the activity for a single-activity kind; the group that
crossed the line for a total, a window or a streak. The judge then ignores that evidence for that task
only. An activity recorded more than once (a run logged in Hevy and recorded on the Watch, or saved by two
Health apps) is one piece of evidence, so the strike sets every copy aside, including a copy that arrives
later. The task stays unticked until other evidence earns it, and then ticks dated to that evidence. A
person's own strike or restore never raises a "Well done!" for that task.
`POST /diaries/tasks/:taskID/restore` removes the task's most recent strike. Striking a task that is not
ticked answers 409 `diary_task_not_done`; restoring one with no strike answers 409 `diary_task_not_struck`.
Both need the app-write key and a body that is empty or `{}`, and answer with the updated book.

**Notices.** The server remembers, per task, the activity it last announced, with every recording of it it
has seen, so a second copy arriving announces nothing, and neither does deleting a copy once a read has seen
the two side by side. (A copy that arrives and replaces a deleted one between two reads is announced again,
as is an earlier session that syncs late and earned the tick first: both count as new evidence.) A notice ("Well done! …") is
pending when a ticked task's evidence differs from the announced evidence and has not been seen; an
unticked task keeps its announced evidence, so the same workout re-syncing announces nothing, while a new
piece of evidence earning it again announces again. `POST /diaries/seen` marks notices seen as today. The
tier message still rides on the notice of the tier's last task.

**Rewards.** A tier can be claimed while all its tasks are ticked. Each reward line pays its quantity, and
the book and the claim receipt show that quantity. A claim is kept forever: the reward stays
in the bag and the tier stays marked claimed even if a task later unticks, and it cannot be claimed again.

**List changes** apply to everyone at once: a new task shows as not done, or ticks at once with a notice if
the history already earns it; a raised target can untick; a deleted task disappears with its notices and
strikes ignored; claims are unaffected.

## 4. The phone

- The phone draws the diaries, tiers and tasks the server sends, in the server's order, with their names,
  mottoes and wording. New diaries and tasks appear on the next refresh with no app update. Tier names
  (Easy, Medium, Hard, Elite) stay in the app.
- Each diary's `icon` names one of the app's built-in icons: the seven designed ones (`barbell`,
  `dumbbell`, `rings`, `road`, `hills`, `water`, `lotus`) and four spares (`star`, `flame`, `shield`,
  `compass`); an unknown name shows a plain book (`book`).
  A new picture needs an app update until the item pipeline's downloadable art exists.
- Swipe left on a ticked task: a red "Untick" button, then "This won't count for this task. Swipe back to
  restore." A struck task shows as not done with a small "struck out" note naming the ignored evidence;
  swipe right: "Restore". A swipe needs a connection; if the server cannot be reached the row springs back
  with a short message.
- The phone keeps the last book it received, so the Achievements tab opens at once and reads offline.
  Everything else follows the design canvas (the Achievements tab under Quests, a journal page per diary).

## 5. Changes to the work already built

**Stays:** the judge and its 22 kinds of check; every review fix (outing grouping, time order,
plausibility, estimates from 2–12 repetitions, sound sets, copy rules); Health-activity storage; reward
claims; the existing four routes; `DIARIES_ENABLED`; the QA acceptance procedure.

**Moves into the file:** the 7 diaries, 125 tasks, their movement groups and rewards, by a one-off converter
that writes today's Swift catalogue into the SQLite file, so the published list starts identical to today's.
`docs/product/2026-09-22-diaries.md` keeps its reasoning and stops listing every task; it points to the file.

**Code:** `DiaryID` becomes a string; the catalogue, movements and rewards are loaded from the content
document instead of Swift statics; `DiaryCopy` keeps the tier names, notices and chrome and takes diary
names from the list; `DiarySamples` builds the review book from the built-in copy; the word-for-word test
against the product record is replaced by the checker's own tests and the JSON-in-sync test.

**Server storage:** permanent completions go. The diaries' migration (`v43-diaries`) has never run on any
deployed database — the diaries are off on the live server and the branch is unmerged — so it is rewritten
in place rather than followed by another migration: `diary_outing` and `diary_reward_claim` stay;
`diary_task_completion` is replaced by `diary_strike (user_id, task_id, evidence_ref, evidence_summary,
struck_at)` (the summary lets a struck task say what it ignores; one row per recording of the struck
activity) and `diary_notice (user_id, task_id, evidence_ref, linked_refs, noticed_at, seen_at)` (`linked_refs`
holds every recording of the announced activity); `content_version (version, published_at,
sha256, body_json)` is new. A QA database created from this branch before the change must be reset.

**Phone:** not built yet; built against this shape from the start.

**Roadmap:** `pl-content-pipeline` is added (platform area) and claimed on this branch with `it-diaries`;
`it-self-serve-catalogue` then depends on it.

## Testing

- Checker: one test per refusal above, asserting the exact message; the built-in copy passes.
- Converter: the SQLite file it writes, read back through the checker, gives the same 125 tasks and
  requirements as today's Swift catalogue (a one-off parity test, kept until the Swift catalogue is deleted
  in the same change).
- Judge: strikes per requirement family (a lift, a single activity, a total, a streak); a strike on one task
  leaves the same evidence counting for another; notices re-announce only for new evidence.
- Store and routes: strike and restore (including the 409s and auth), notices after edits, content
  publishing (401, 400 with problems, 503 without a key, version numbering, the switch-over), and live
  unticking when a workout is soft-deleted.
- Tool: `check` on a deliberately broken file prints the expected messages; the JSON-in-sync test.
- QA acceptance repeated: publish an edited list (a new task appears), strike and restore a tick, and
  delete a workout to watch its tick go.

## Out of scope

Item tables and item publishing (`it-self-serve-catalogue`); downloadable icons or art; judge thresholds as
content (plausibility bounds, estimate range); a web admin page; per-user catalogues.

## Risks and assumptions

- The SQLite file is binary in git; reviews read the JSON copy, and the sync test keeps the two together.
- A published mistake is live at once: the checker runs locally and on the server, and rollback is one
  publish of the previous file.
- Live judging runs the whole history on every read, as the permanent version already did.
- [ASSUMPTION] GRDB (already a dependency) opens the content file read-only for the `ironroad-content`
  executable without extra packages.
