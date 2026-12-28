# Handover: Train in Ironroad, 28 December 2026, 17:10

Read this, then `docs/superpowers/plans/2026-12-27-train-0-programme.md`. Ollie is the customer, not an engineer.

## First thing to do: finish the release

The server is live as **v53**, commit `9caa1934e`, since 16:19 (migrations v98 and v99). Runs, the Lock Screen and
Watch lifting are on for the owner only.

The app was still being released when this was written, from master `f62b5b58b` (same server inputs):

- Log: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/release-train-all/release4.log`
- It uploads by itself if its tests pass. If it stopped, read the last `[ERROR]` in the newest
  `Scratch/ironroad/testflight/runs/*/upload.log`.
- At 17:11 `LiveRunTests` line 196 failed on rounding alone (-9.000000000000028 against -9). A script of the lead session
  resumes the run by itself, twice at most, if that is the only failure. Its logs are `release5-1.log` and `release5-2.log`
  beside the first. The test is mended on master for later releases.
- Resume an unchanged run from `Worktrees/ironroad/release-app`:
  `python3 scripts/prepare_testflight.py upload --resume <run folder>`. A code change needs a merge, then `make update-after-server`.
- Earlier attempts stopped on: a Python lane that ran out of time while the 2 TB drive was on slow USB; the drive being
  unplugged; and two outdated or misreading tests, mended in PR 535.

When it is on TestFlight:

1. Remove `Scratch/ironroad/RELEASE-RUNNING` and run `colima stop ironroad`.
2. Write the release record and Ollie's note in `docs/operations/` (copy `2026-12-28-train-holds-release.md` and `-note.md`).
   One record can cover two releases: build 3632 (lifts in Apple Health: app `0856d4764`, server v52 `34d117c88`,
   not yet recorded) and this one.
3. `python3 tools/roadmap/shipped.py --app-commit f62b5b58b --server-commit 9caa1934e --label "Server v53, TestFlight build N" --dry-run`.
   Do not let it move an uncompared card (below) to live: `train_contract.py check` would then stop the next release.
4. Tell the session "Menu bar open animation" (`local_497abd3e-c9d9-4734-b844-96abf5ea5b08`) the build number. PR 531,
   card `sh-drawer-quick-press`, is in it.
5. Tell Ollie what to try, and plainly what was not checked.

Going back to server v52 is proven: `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-34d117c88f8a --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
A single part can be switched off instead with `IRONROAD_TRAIN_PARTS` in `fly.toml`.

## Built, merged, and still owed something

**Never checked in the joined app:** a full lift through to XP from a real server; a real GPS run; the Lock Screen
buttons with the app closed (+15 s, -1, +1 never tried at all; Log set was tried on the Lock Screen part alone); the Dynamic Island;
lifting from the Watch; the finish of an iPhone run. Checked on simulators: changing and starting a routine on iPhone and iPad,
an iPad run through to its forge and chest, and an iPhone run up to Pause.

`tools/one-test.zsh` runs the missing ones on the spare M4 Mac (`tools/m4.py`). It makes a practice certificate first;
its absence is why they never started. `claude/train-all` had used its 30 minutes of testing for 28 December.

**Compare with the drawings** (somebody who built none of it, once each). These cards stay at `branch` until then:
in-train-records, sh-train-records, in-train-sources, in-train-exercise-list, sh-train-swap, sh-train-any-exercise,
sh-train-run-recorder, sh-train-run, in-train-run-history, sh-train-ghost, in-train-routines, sh-train-routines,
nt-train-lock-screen. Use `python3 tools/design/train_contract.py capture|pair|gate|record|live`; templates are
`tools/record3.py` and `tools/record4.py`. The eight Lock Screen boards and the drawn bar were looked at and match.

## Designed and signed off, not built

Ollie approved these plans in advance: "Once the plans are done, you can start building, and I pre-approve the plans at that
approval gate". Each has its plan in `docs/superpowers/plans/`; the design is
`docs/superpowers/specs/2026-12-27-train-in-ironroad-design.md`.

| Piece | Plan | Roadmap cards |
|---|---|---|
| Your own exercise | `2026-12-27-train-10-your-own-exercise.md` | in-train-own-exercise, sh-train-own-exercise, in-train-resplit |
| A run on the Lock Screen | `2026-12-27-train-11-the-locked-phone.md` (second half) | nt-train-lock-screen-run |
| Watch beside the iPhone and iPad | `2026-12-27-train-12-watch-beside-iphone.md` | sh-train-watch-beside, sh-train-beside-link, sh-train-pad-beside, sh-train-watch-session |
| Run from the Watch | `2026-12-27-train-13-run-from-the-watch.md` | sh-train-watch-run, sh-train-watch-run-adapters |
| Row a boat | `2026-12-27-train-14-row-a-boat.md` | sh-train-river, sh-train-machines, in-train-machine-bytes |
| Treadmill and bicycle | `2026-12-27-train-15-treadmill-and-bicycle.md` | sh-train-treadmill, sh-train-treadmill-bike, in-train-ride-history |
| The inked map | `2026-12-27-train-16-the-inked-map.md` | sh-train-map, sh-train-map-layout, sh-train-map-painter; sh-train-map-proof waits for Ollie |
| Try it all and mend it | `2026-12-27-train-17-tried-and-mended.md` | qa-train-hands-on, qa-train-replay |
| Trophies on the running road | `2026-12-28-train-medals.md`, spec `2026-12-28-medal-ghosts-design.md` | sh-train-medals, sh-train-medals-road. The climb and its rules are merged but hidden. Whole-pixel sprites on iPad |
| No written plan yet | | sh-train-lift-page, sh-train-stretches, sh-train-friends |

Smaller things still to do: swap and add on the Watch; records at the finish; a "record in reach" tile; upload the finish, rest,
hold and Lock Screen boards to the canvas; larger iPad paintings for the closed gate and lamp stone; iPad road photographs;
sending older outings with real Health history now runs are on; the empty bar on the iPad rush screen; the Log's bell count after
a Train workout; the routine picker's Refresh waiting three times ten seconds; "20 sets" counting warm-ups; the run panel going
stale after 30 seconds; `RestRoadScreenTests` flaking at width 402; `PhoneResultsOnTwoDevicesTests` using a fixed 15 January 2027 time.

## Questions only Ollie can answer (asked, not answered; nothing waits)

1. Do the maps look like maps somebody drew of those runs? (slice 16 only)
2. Keep the small muscle marks on the XP line while lifting? Recommended: remove.
3. List finished exercises at the foot of the iPhone screen, so a mistake can be fixed? Recommended: yes.

Before Train opens to anyone but Ollie, a decision on what it stores about other people is owed.

## Where everything is

- **Designs:** `design/contract/train/` (the contract), `design/canvas/train/` (the rest of the canvas), `design/concepts/train/`.
- **Live canvas:** https://claude.ai/artifact/SVHzxQ8PJ5HyLCqJKuoeh9 (slug `ce67c4a9-1c61-4a5b-baa3-aff414a08a3c`).
- **Ollie's seven answered questions:** https://claude.ai/artifact/PU6LN9o7CpvLM1jSjBL5Ro .
- **Roadmap preview:** slug `83226f18-9293-408c-840b-0bdaaba66308`. It has not been refreshed since this handover was written.
- **Memories:** `memory/` is a copy. The live ones are in `~/.claude/projects/-Users-olliepage-Developer-ironroad/memory/`
  and load by themselves for a session opened in `/Users/olliepage/Developer/ironroad`.
- **Reports Ollie read:** `reports/`. **Helper scripts:** `tools/` (paths inside are for the M5 Mac).

Worktrees, under `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/`:

| Folder | Branch | State |
|---|---|---|
| `ironroad/release-app` | `claude/release-app` | the running app release: do not touch until it ends |
| `ironroad/release-finish` | detached at `9caa1934e` | the server release; undo from here |
| `ironroad/train-all` | `claude/train-all` | this handover and two test mends |
| `ironroad/finish-record` | `claude/holds-record` | merged; free for the release record |
| `ironroad/in-train-routines`, `ironroad/sh-train-routines` | same names | code is in master through PR 533; PR 527 is closed |
| `Claude/ironroad/unruffled-snyder-696a7e` | `claude/unruffled-snyder-696a7e` | the lead session's old folder; merged, do not commit there |

The other Train folders are finished parts, merged through PR 533. Clear each with `claim.py <node> --teardown`.
The ten building agents had all handed in their work and none was running; nothing is held only by them.

Not from this session, but holding uncommitted files on a drive that is not backed up: `ch-lift-mechanics-controlled` (93 files),
`cardio-workout-details` (21), `asset-inventory-plan` (15), `tf-activity-receipt-basis` (12), `nt-return-presentation-ledger` (8),
`design-audit` (6), `tf-diary-task-sheet` (6). Ask before touching them.

## How Ollie wants this done

- 30 minutes a day per branch for builds, tests and waiting; a hook enforces it. Never work round it.
- Join finished parts, test once at the end, release. No chain of checkers. Releases take 20 minutes at most.
- One agent for each independent piece, with steady updates. Only builds take turns. The spare M4 Mac is approved for builds.
- iPhone 17 Pro, iPad and Watch all matter. No accessibility work, no Reduce Motion variants. Sprites stay sharp on iPad.
- What Ollie finds in a release is mended before anything new. Ask before spending, deleting or widening access.
- The 2 TB drive must stay plugged in during a release. After a sudden unplug it took 16 minutes to open again.
