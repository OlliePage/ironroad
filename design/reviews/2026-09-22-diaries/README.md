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
