# Achievement diaries — review record

Branch `claude/tech-tree-ambitious-task-0d0f3b`, roadmap node `it-diaries`. This folder holds the evidence
that the diaries work end to end. The phone screens are not built yet (they wait for Ollie's reaction to the
design canvas); their screenshots will be added here when they are.

## Server acceptance on the local QA server (23 September 2026)

Run against commit `3e9e71f9` (rules, storage, routes and the flag), on the QA server built from this
branch, listening on `https://localhost:8543` with a fresh data directory on the external SSD and the
configured body mass of 80 kg. `DIARIES_ENABLED` was left unset, so the QA server's default (on) applied.
The QA `reset` command was deliberately not used: it clears the Energy documents of any Ironroad app in a
booted Simulator, and another session had one running. A hand-written `qa.env` with fresh throwaway keys
gave the server an empty database instead.

| Step | Request | Result |
|---|---|---|
| Empty book | `GET /diaries` (read key) | 125 tasks in seven diaries (21, 20, 22, 17, 12, 19, 14), none complete, no notices, `evidenceSince` null |
| Replay a real workout | `ironroad-qa send full-body-a` (Ollie's captured "Full Body A": goblet squat, dumbbell bench press, lat pulldown, dumbbell Romanian deadlift, seated cable row, plank) | `GET /diaries` saved as `qa-full-body-a.json` |
| What it ticked | — | exactly one task, `dumbbell.easy.bench-press`, dated to the workout's end, evidence "Bench Press (Dumbbell), 68 kg × 5"; one notice "Well done! You have completed an easy task in the Dumbbell Diary." |
| What it moved | — | "3 of 5 lifts" (goblet squat, dumbbell bench press and dumbbell Romanian deadlift count as dumbbell lifts); "4,332 of 50,000 kg" dumbbell volume (42 × 12 × 3 + 68 × 5 × 3 + 60 × 10 × 3); nothing in Barbell or Calisthenics (the plank and the cable lifts do not count) |
| A Health run | `POST /diaries/outings` (app-write key): running, 5.2 km in 25:00 | 200; `newlyCompleted` = run 1 km, run 5 km, 5 km in 30 minutes, 5 km in 25 minutes |
| The same run again | identical body | 200; `duplicates: 1`, `recorded: 0`, nothing newly completed |
| A garbled body | `{"outings": tru}` | 400 `invalid_request` |
| Claim an unfinished tier | `POST /diaries/road/easy/claim` | 409 `diary_tier_incomplete` |
| Two Health walks | 10.5 km (22 Sep) and 10 km (21 Sep) | 200; `newlyCompleted` = walk 10 km, 25 km on foot in all |
| Claim the finished tier, twice | `POST /diaries/road/easy/claim` × 2 | first: Lesser Lamp, `duplicate: false`; second: same `claimedAt`, `duplicate: true` |
| The bag | `GET /bag` | exactly one `lamp_lesser` (saved as `qa-bag-after-claim.json`) |
| The book after all that | `GET /diaries` | saved as `qa-after-outings-and-claim.json`: Road Easy 4 of 4, claimed; notices in the order the ticks were earned, the tier message on the tier's last task |
| Acknowledge the notices | `POST /diaries/seen` with the seven task ids | `{"acknowledged": 7}`; the next read has no notices |

Checked by hand against the rules:
- "Cover 25 km on foot in all" is dated to the 23 September run (10 + 10.5 + 5.2 = 25.7 km crosses on the
  run when the outings are taken in time order), not to the later upload of the walks.
- "Walk 10 km in one outing" is dated to the earliest qualifying walk (21 September), evidence "Walk 10 km in
  2:10:00".
- The server log shows no errors or failures for the whole run.

Storage: QA data 2.1 MB and the fresh build directory 2.8 GB, both on the external SSD; the internal disk was
unchanged at 29 GiB free.

## Server acceptance of published lists, strikes and live unticking (27 September 2026)

Run against the merged head (`origin/master` merged in, migration renumbered to `v57-diaries`), on
`ironroad-qa-server` built from this branch, listening on `https://localhost:8544` with a fresh data
directory at `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/diaries-qa-0927` on the
external SSD. A hand-written `qa.env` (test-only values, never real credentials) gave the server every
credential including `CONTENT_PUBLISH_API_KEY`; `ironroad-qa reset` was not used, for the same reason as
23 September — another session had a Simulator booted, and `reset` clears its Energy documents.

| Step | Request | Result |
|---|---|---|
| Replay a real workout | `ironroad-qa send full-body-a` | completed as workout `6394d58e-2ef6-4ab3-86e5-c4e6639cc0b5` |
| What it ticked | `GET /diaries` | exactly one task, `dumbbell.easy.bench-press`, evidence "Bench Press (Dumbbell), 68 kg × 5" — matches the 23 September run exactly |
| Add a task and publish | scratch copy of `content/ironroad-content.sqlite` gains a `goblet-squat` movement (`all_of` "goblet squat") and `dumbbell.easy.goblet-squat` ("Log a goblet squat."); `swift run ironroad-content export-json --file <scratch copy>`, `POST /content` with the test publish key | receipt: `{"version":1,"added":["dumbbell.easy.goblet-squat"],"changed":[],"removed":[],"diaries":7,"tasks":126}` |
| The new task ticks immediately | `GET /diaries` | `catalogueVersion: 1`; `dumbbell.easy.goblet-squat` ticked, dated to the same replayed workout; a notice raised for it |
| Strike the bench-press tick | `POST /diaries/tasks/dumbbell.easy.bench-press/strike` | 200; task shows no `completedAt`, `strike.evidence` "Bench Press (Dumbbell), 68 kg × 5" |
| Restore it | `POST /diaries/tasks/dumbbell.easy.bench-press/restore` | 200; task ticked again, `completedAt` back, no `strike` |
| Delete the workout | `POST /dev/projection/revision` (Hevy webhook secret; `kind: "deleted"`, the workout's real id) with `--delete`-equivalent semantics | `{"applied":true,...}`; both `dumbbell.easy.bench-press` and `dumbbell.easy.goblet-squat` read back unticked, no `strike` in view |
| Restart the server | kill and relaunch against the same data directory | boots with no fallback log line (the published list decoded cleanly); `GET /diaries` still shows `catalogueVersion: 1` and the goblet-squat task |

Note on `ironroad-qa revise`: its `<fixture-name> --revision <id> --delete` form reads the *original*
workout id baked into the committed fixture file (`65141a93-…`), while `ironroad-qa send` mints a fresh
random id on every replay (`FixtureReplay.mintID()`, so repeats don't collide) — the two ids differ, so
`revise` against the fixture name is a no-op after a `send` (`{"applied":false,"run":null}`, confirmed).
The dev route it calls, `POST /dev/projection/revision`, takes the workout id directly in its JSON body,
authenticated the same way the Hevy webhook is (`HEVY_WEBHOOK_SECRET`, not any app credential) rather than
any of the four app-facing scopes — confirmed by a 401 against the app-write key first. Calling that route
directly with the id `send` actually produced is what deleted the right workout above.

Checked by hand:
- No real `CONTENT_PUBLISH_API_KEY`, or any other credential, was created, set or stored anywhere — the
  server, the client and the scratch content file all used placeholder test values.
- The real, committed `content/ironroad-content.sqlite` and `Sources/IronroadCore/Content/BuiltInContent.swift`
  are untouched (`git status` clean for both): the new task existed only in a scratch copy, exported with
  `ironroad-content export-json` (which never rewrites `BuiltInContent.swift`, unlike `check`).
- The server log shows no errors for the whole run.

Storage: QA data 1.4 MB on the external SSD; the internal disk was unaffected (252 GiB free throughout).
