# Handover: Train in Ironroad, 28 December 2026, 17:10

Read this, then `docs/superpowers/plans/2026-12-27-train-0-programme.md`. Ollie is the customer, not an engineer.

## Update, 28 December, 22:01: build 3640 and server v54 are out

**Build 3640 is on TestFlight**, app commit `55a4c4499`, with **server v54**, commit `8b76ff323`, live since 21:53 (migration v100). Both left
from the M4 Mac mini. The record is `docs/operations/2026-12-28-train-v54-release.md`. It carries your own exercise, a run from the Watch and
on the Lock Screen, medals and the records of each lift. Going back to v53 is proven, and the command is in the record. The way back to v52
further down is history now. Every line below about build 3638 or v53 is older than this one.

## Update, 28 December, 20:15: the app is out and recorded

**Build 3638 is on TestFlight**, app commit `f5da28b69`, server v53 `9caa1934e`. The record is `docs/operations/2026-12-28-train-joined-release.md`
and the cards are moved. Skip "First thing to do" and "When it is on TestFlight": both are finished and kept only as history.
Start at "Built, merged, and still owed something".

## Update, 28 December, 21:20: what Ollie decided this evening

- **The run map is decided.** Ollie answered "Yes" that the maps look drawn, and "One per skill" for the red mountains. The rule is in
  slice 16's plan under "Held", and wins over any line here that calls the map open. Pull request 563 is building it.
- **The private roadmap page shows the progress graph** after every ordinary build of the page, once a branch has joined master.
- **54 old branches and 15 folders were removed from the M5 Mac mini**, with Ollie's yes. All of it is in
  `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/branch-tidy-2026-12-28/`.
- The session that wrote this note builds nothing more. The open pull requests belong to the sessions that opened them.

## First thing to do: finish the release

The server is live as **v53**, commit `9caa1934e`, since 16:19 (migrations v98 and v99). Runs, the Lock Screen and
Watch lifting are on for the owner only.

**The app is not on TestFlight.** The release of `f62b5b58b` stopped at 17:16 on 28 December. Nothing was uploaded and nothing is running.
Mend these two, then release from merged master:

1. `IronroadJourneyTests.testTheMapAFightAndSettings` (line 791, iPhone, `--ironroad-train-state Choice`): the Hevy switch
   `phone.settings.hevy.toggle` never appeared in Settings, Choose what counts. `HevyWorkoutsCard` in
   `app/sources/iOS/EveryWorkoutCountsPage.swift` draws it only when `PhoneHevySwitchStore.isOn` is not nil, which needs an answer from
   `workoutSources()`. **Not yet known** whether only the practice data lacks that answer (`app/sources/iOS/Train/TrainFixture.swift`, `.choice`;
   the iPad's `PadSettingsSamples.swift` gives the store a practice server, `PhoneRootScreen.swift:212` does not) or the real app is
   missing the switch too. Prove which first; do not just change the test.
2. `LiveWorkoutPresentationTests.nameBesideSwap` (line 109, the `LoadAdded` page): "Triceps Dip (Weighted)" was read on one
   line, and the test wants two. It passed in the 15:20 release, before the drawn bar and Swap were joined. Compare the page with
   `design/contract/train/source/LoadAdded.dc.html`, then mend whichever is wrong.

`LiveRunTests` line 196 also failed, on rounding alone (-9.000000000000028 against -9). That is mended on master, not yet run.
Every other package and server test passed in the 16:53 attempt. The app's screen tests after `testTheMapAFightAndSettings` may not have run.

### If you are on another computer

- Everything needed to build is on `master`. The worktrees, build folders and logs named below exist only on the M5 Mac mini.
  A pushed branch or master holds all of this session's work; nothing has to be copied from that Mac.
- Copy `memory/*.md` from this folder into your own project memory folder, so the notes load by themselves. On a laptop, follow
  "Laptop exception" in `CLAUDE.md`: no external drive is needed.
- **The M4 Mac mini can release too.** Checked on 28 December: it has Xcode, the App Store Connect settings, the tools and 801 GB free,
  and it put builds 3607 to 3611 on TestFlight between 23 and 27 December. Its last run, 27 December 18:39, stopped before uploading; the reason was
  not looked into. After the mends are merged, run `make update` in its checkout, `~/Developer/ironroad`. Plain `make update` does not wait
  for a server. `make update-after-server` does, and looks for a receipt that only the M5 has (`.git/ironroad-rehearsals/v53`).
  Server v53 is already live, so use the plain one unless a server file changed (`SERVER_INPUTS` in `tools/scripts/testflight_upload.py`).
  Start it in a session opened on the M4 itself: over SSH its signing key stays locked. It has Xcode 27.3, the M5 has 27.0.
- Logs on the M5: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/release-train-all/` and
  `Scratch/ironroad/testflight/runs/20261228T170151Z-56f364f2/upload.log`.

When it is on TestFlight:

1. Remove `Scratch/ironroad/RELEASE-RUNNING` and run `colima stop ironroad`.
2. Write the release record and Ollie's note in `docs/operations/` (copy `2026-12-28-train-holds-release.md` and `-note.md`).
   One record can cover two releases: build 3632 (lifts in Apple Health: app `0856d4764`, server v52 `34d117c88`,
   not yet recorded) and this one.
3. `python3 tools/roadmap/shipped.py --app-commit <released commit> --server-commit 9caa1934e --label "Server v53, TestFlight build N" --dry-run`.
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
| No written plan yet | | sh-train-lift-page, sh-train-stretches |

Smaller things still to do:

- Upload the finish, rest, hold and Lock Screen boards to the canvas.
- Larger iPad paintings for the closed gate and lamp stone; iPad road photographs.

Smaller things that were on this list and are done:

- ~~Friends who do not use Hevy~~ (`sh-train-friends`): whoever has been let in logs lifts, scored by their own weight.
- ~~Swap and add on the Watch~~: `31261c9ea`.
- ~~Records at the finish, and a "record in reach" tile~~: `fce53f459`.
- ~~The run panel going stale after 30 seconds~~: `226bac0da` made it two minutes, the soonest that iOS allows.
- ~~The routine picker's Refresh waiting three times ten seconds~~: a try that ran out of time is not made again (`game/sources/HevyKit/HevyClient.swift`).
- ~~"20 sets" counting warm-ups~~: `d40ce71a0` on TRAIN's cards, and now on a workout's page from Home (`XPForecastText.setCount`).
- ~~The Log's bell count after a Train workout~~: a result shown whole at the finish stays in the bell and is not counted as unread (`PhoneOutcomeInbox.releaseClaim`).
- ~~The empty bar on the iPad rush screen~~: it was the raised skill's bar under its banner (`PadRushUp`). It starts with the sliver the board draws, on iPhone and after a run too (`FinishSkillRow`).
- ~~`RestRoadScreenTests` flaking at width 402; `PhoneResultsOnTwoDevicesTests` using a fixed 15 January 2027 time~~: the first waits for the road and reads it at several sizes, the second takes its time from the clock.
- ~~Sending older outings with real Health history now runs are on~~: read through on 28 December, and a run saved in Ironroad cannot
  be paid twice this way. What pays leaves out Ironroad's own workouts by who wrote them (`e038619cb`). An older outing goes only to
  the diaries (`0ba551618`), where nothing pays XP and an old one ticks nothing; `paidOnce` in
  `SQLiteActivityTrackStoreTests` holds that. Only a real phone can show the sending itself.

## Ollie's answers of 28 December 2026, evening

Written on [the page of four questions](https://claude.ai/artifact/RNXY5Yw94aiLnSzPkLuR5S) and copied from it. The programme's section
"Answered by Ollie, 28 December 2026" says where each is built.

1. The small muscle marks on the XP line: "A". **They stay.** (Claude had recommended removing them.)
2. Finished exercises on the iPhone screen: "B". **They are listed at the bottom, in green.** Card `sh-train-finished-list`.
3. What to build next: "All of it in parallel."
4. The maps: at first not answered. At about 20:46, shown the twenty maps again, Ollie answered "Yes": **their look is approved and slice 16 is
   being built.** How the red mountains scale, which Ollie asked, is still open. See the top of slice 16's plan.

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
| `ironroad/release-app` | `claude/release-app` | the app release starts from here; nothing is running |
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
