# Joint release, December 2026: what has to happen, in order

One release, on one branch: `claude/tf-october-reports`. It holds the fixes for the October
TestFlight reports, made on the Mac, and everything in
[#426](https://github.com/OlliePage/ironroad/pull/426) up to `a2e58c49` (server and shared code,
built on Linux). #426 stayed open for later pieces, which went out as Server v39. **Ollie gave the go-ahead on 23 December 2026**, once
for the merge, the server deploy and the TestFlight upload, each only after its checks have passed. Later
that morning Ollie let the merge and the deploy go ahead of the tests that tap through the iPhone app, and in the
afternoon the upload too, once the tests inside both apps and the tap tests for the faults found by then had passed. The
commands are in the
[production runbook](production-runbook.md); this page is only what is different this time.

**The server went live as v38 at 07:53:40 UTC on 23 December 2026**, and v39 replaced it that night. What happened, with times and counts, is in the
[release record](2026-12-23-october-fixes-release.md).

## What is new for the server

| Change | Migration | Switch |
|---|---|---|
| Why a device's notifications were switched off, and a way for it to ask | `v80-push-disabled-reason` | none |
| A repeated fight submission gets its stored result | `v81-fight-submission-result` | none (fights are hidden from players) |
| Comeback bonus | `v82-comeback-source` | `IRONROAD_COMEBACK_BONUS`, off |
| A dated record of what each traveller wears, for a later boss | `v83-worn-gear-record` | none (nothing shows it) |
| Preservation Potions stop dropping; workouts already scored keep what they won | `v84-drop-table-version-and-drinking` | none |
| Whey and creatine drop, and a creatine shake can be drunk | `v84-drop-table-version-and-drinking` | `IRONROAD_ITEM_MIXING`, off; leave it off until the phone can drink |
| A knock-out sends the traveller back to the last campfire | none | none (the world is hidden from players) |
| A beaten boss stays dead, wins from before this release included | none | none (the world is hidden from players) |
| The health report counts failed notifications of all nine kinds, not three | none | none; expect it to warn more readily |
| The health report leaves out workouts from before the Hevy connection, counts the notices lost to one refused registration of a device as one failure, treats quiet weeks as a warning while Hevy is answering, and is critical while the database is locked | none | none; expect `/health/report` to answer 200, not 503 |
| The server can call an outside heartbeat service, which emails when the calls stop | none | `HEALTH_HEARTBEAT_URL`, a secret, not set |
| A page of Hevy's edits and deletions that cannot be read fails that check and is asked for again, instead of passing for an empty page | none | none |
| Apple's sign-in note can be checked, which nothing uses yet | none | none |
| Apple Health outings that read a moment longer than their own times are accepted, not refused | none | none; it helps the app people already have |
| An Apple Health result that comes a day or more late sends no notice, and is handed to the apps after newer ones | none | none |
| Indoor bike rides score by effort | none | none; rides already recorded keep their XP |
| Runs, rides and swims get the loot they win; those already recorded get theirs once, unopened | `v87-activity-chests` | none |
| Deleting a run, ride or swim takes its XP back. Ones deleted before this release lose theirs at the server's first settlement pass, with one note in the inbox if a level changes, and no alert | none | none; total level can go down |
| An operator can export or erase one account | none | none; two commands run by hand, never over HTTP |
| `grant-item` and `list-users` refuse a database that is not there | none | none |

## On a Mac

**Done on 23 December 2026 at `0fdf4dbe`**, the app in the TestFlight build, on an M4 Mac mini with Xcode 27.3, iOS 27.2
and watchOS 27.0 simulators. To the merged commit it adds the faults that the tap-through tests turned up,
[fixed in a pull request of their own](../qa/2026-12-23-december-test-finds.md), and nothing else that either app or the
server runs.

| Check | Result |
|---|---|
| `scripts/regenerate-project.sh --check` | The committed project is current |
| Package tests, through `./scripts/test.sh` | 5,032 tests passed at `01aeab03`, the last commit that changes the server; 5,035 at `0fdf4dbe` |
| iPhone tests inside the app | 1,096 tests: 1,094 passed. One is skipped: the upload to a practice server, which passed on its own. One, a scan of the source files, cannot read them from a simulator here, so the same check was made directly |
| iPhone tests that tap through the app | All 168 ran: 155 passed, 13 skipped themselves (below) |
| Watch tests | 238 tests passed |

Not run on this Mac:

- Seven classes of tap-through tests skip themselves without a practice server or a switch:
  `IronroadWorkoutOutcomeAcceptanceTests`, `IronroadPersonalBestAcceptanceTests`,
  `IronroadFightAcceptanceTests`, `IronroadDecayWarningAcceptanceTests`,
  `IronroadNotificationSurfaceAcceptanceTests`, `IronroadSkillHistoryAcceptanceTests` and
  `IronroadLampRitualCaptureTests`. A workout sent and a workout removed, the
  notifications, a lost fight, a new best and the phone's own uploads were tried with a practice server
  after the TestFlight upload. The uploads passed as they were. The other five tests had fallen behind the
  app. Once corrected, three passed on this app and one, a workout sent, on the next build's. The lost
  fight passed on 25 December 2026.
- The Python suites of `tools/character`, `tools/world` and `tools/art`: they need packages this Mac does
  not have, and this release changes none of those tools. `tools/art/validate_art.py` passes.

Left for the release itself:

1. In Xcode's Organizer, choose Generate Privacy Report for the archive and compare it with the table in
   the [privacy audit](../product/2026-12-22-privacy-audit.md#privacy-manifests).
2. Look at three things: the "Aura sight, unmet creature" preview; one lost fight on a simulator; and
   "Next to wear" on the Watch's Shoulders page (`--watch-master-proof skill`).

The Mac that builds the TestFlight upload needs Apple's Metal toolchain, because the pause curtain and the
Roadwarden's cloth are drawn by shaders: `xcodebuild -downloadComponent MetalToolchain`. The Mac above has it.

**On Linux**, a cloud session ran the same server code (`01aeab03`) on the same day:
`scripts/linux-migration-gate.sh`, all nine test modules and the Release build pass. Nothing under
`Sources`, `Package.*`, `content` or the Dockerfile has changed since.

## Order

**Loot that past runs, rides and swims won is paid at this deploy.** That was number 53 in
[Questions only Ollie can answer](../product/2026-12-22-questions-for-ollie.md#from-the-october-testflight-reports).
Ollie gave the go-ahead on 23 December after reading that the code pays it.

1. Merge this release's pull request, and not #426: what that holds after `a2e58c49` is for later.
   Its migrations go out in one deploy. `v87-activity-chests` counts on nothing having been scored
   between `v84` and itself.
2. Run the runbook's sections 1 to 3 on the merged commit. The Linux SQLite gate matters, because
   this release adds migrations. `v87-activity-chests` also adds rows, so count them before and after:
   `SELECT item_id, SUM(quantity) FROM session_drop WHERE workout_id LIKE 'activity-%' AND opened_at
   IS NULL GROUP BY item_id`. For "before", open the downloaded database read-only
   (`<label>/download-N/ironroad.sqlite`). For "after", use the copy the release image has upgraded
   in the boot check (`<label>/bootcheck-N/data/ironroad.sqlite`). If `sqlite3 -readonly` says `unable
   to open database file`, there is no `-wal` file beside the copy: open `file:<path>?immutable=1`
   instead.
   Read off the upgraded copy what deleted runs, rides and swims still hold, which is what the new
   server takes back:

   ```sql
   SELECT held.user_id, held.skill, COUNT(DISTINCT held.workout_id) AS activities,
          ROUND(SUM(held.xp), 1) AS xp, ROUND(SUM(held.bonus), 1) AS muscle_memory
   FROM (SELECT user_id, workout_id, skill, xp, 0 AS bonus FROM xp_event WHERE kind = 'earned'
         UNION ALL
         SELECT user_id, workout_id, skill, 0, xp_bonus FROM muscle_memory_event) held
   JOIN activity ON activity.user_id = held.user_id AND activity.activity_id = held.workout_id
   JOIN workout_log log ON log.user_id = held.user_id AND log.workout_id = held.workout_id
   WHERE log.deleted_at IS NOT NULL
   GROUP BY held.user_id, held.skill;
   ```

   The rehearsal itself does not show this: it runs with that pass switched off
   (`ACTIVITY_SETTLEMENT_INTERVAL_SECONDS=0`). To see it, start the release image once more, offline,
   on another copy of the upgraded database, with that setting at 60, and compare each skill's XP.
   The pass can also settle a recording that waited on a deleted one, or price a later class again,
   so the XP can differ a little from what the query shows.
   Optional: to have the email when the server stops from this release on, do steps 1 to 4 of "Turn the
   email on" in the runbook's section 9 before the deploy. One deploy then covers both.
3. **Deploy the server first.** The new phone build sends two things an older server refuses: the leg
   a walk was priced from, and the question about its notifications. It also sends back the outings
   refused since 2 October, and only the new server knows not to send a notice for each one.
   While that upgraded copy of the production database is at hand, copy it once more and run
   `account-export` and a dry run of `account-erase` on that for `owner`. Both refuse a database whose
   tables differ from their list. On 23 December both ran cleanly on Ollie's data. They need not hold
   up the deploy. Delete the copies once step 4 has passed, not before: until then the rehearsal can still
   use them to test the way back.
   Deploy with the exact command `predeploy` prints under `TO DEPLOY NOW`, which releases the image
   that was rehearsed. Never a bare `fly deploy`, which builds a new one nobody has tested.
4. Check the server: section 5 of the runbook and `scripts/verify-notifications.sh`, which now
   tests the new route. If a notification switch has ever been changed, set
   `EXPECT_DEFAULT_NOTIFICATION_PREFERENCES=0` first, or the script fails at the switches.
   The runbook expects a total level no lower than the baseline. If the query above returned rows, a
   total level lower by what that XP was worth is expected, and is no reason to roll back.
   `/health/report` should answer 200, with `unscoredWorkouts` saying "Leaves out 6 from before the
   Hevy connection." If it still answers 503, the second health report command in section 5 names the
   signal: failed notifications of all nine kinds count for the first time.
   The log should not say `Workout reconciliation pass ended on a Hevy error`. If it does, the line
   gives the reason. `Could not decode the Hevy response` names the field the server could not read.
   Anything else means Hevy was out of reach, busy or refusing the key, and is not a fault in this
   release.
   Then write in `HANDOVER.md`, under "Worn gear is remembered", when `v83-worn-gear-record` ran.
5. Upload the TestFlight build with `make update`.

## On Ollie's own iPhone and Watch, afterwards

1. Open Settings. If Sleep recovery is off, switch it on once: the app can't tell a wrong off from a
   chosen one. Check after the next update that it is still on.
2. Put a stat on the Watch face, including Hitpoints and Total level, and check it matches the app
   (six checks at the end of the
   [Watch stats spec](../superpowers/specs/2026-10-05-nt-watch-stat-complications.md)).
3. Let a notification arrive, look at it, then open the app. The server of this release logs nothing
   when the app asks about its registration, only a failure (`Could not read device push
   registration`); [later ones say so](push-notifications.md#allow-alerts-and-verify-registration).
   Check with `python3 scripts/update_push.py --list-installations` that the iPhone and the Watch are
   both still listed as on.
4. Record an indoor bike ride and compare its XP with the minutes and effort, not the distance.
5. Open the Log. Runs, rides and swims recorded since late September show a loot box if they won
   something; a run logged in Hevy shows it on its workout's row. One whose clue reward is already
   opened gains nothing more. Entries older than the newest 50 are listed below them for as long as
   a loot box waits on them, and go once it is opened.

## If something goes wrong

Follow the runbook's section 7. The new migrations add tables, columns and unopened loot boxes. The
only stored rows they change are clue rewards still unopened on a run, ride or swim, which can gain
one more of the same item. So the previous server should be able to open the database. This was tried
on 22 December on practice data (19 gym sessions and 9 runs, both servers' own code on Linux), with
every migration of this release:

- The server that was live then, v37, starts on a database the new one has upgraded, leaves workouts, XP
  and events as they were, and stops cleanly. (Tried as `c58f89f`. The build that was live is `10e661b5`, which
  differs from it only in the wording of one Energy receipt.)
- It gives later workouts and outings exactly the XP it gives on a database that was never upgraded,
  also when the new server has scored sessions of its own first.
- The new server takes the same database up again afterwards.

The previous server pays a deleted run, ride or swim again the next time it works its XP out afresh.

**The rehearsal tried it on a copy of Ollie's own data on 23 December 2026 (`rel1223`): PROVEN.** Once the release image has
upgraded a copy of the snapshot, the boot check starts today's production image on a copy of the
result. A passing `predeploy` then says one of three things, and so does
`python3 scripts/snapshot_rehearsal.py report --label <label>`, where `<label>` is the rehearsal you
are deploying. Read that line before you deploy:

- **PROVEN:** going back works on the snapshot it names, and the exact command is printed. Run it
  only to undo the new server, from the same checkout with Docker quit. The command to deploy with
  is the other one, under `TO DEPLOY NOW`.
- **does NOT WORK** or **NOT TESTED:** count only on the snapshot the line says to count on, which
  is the newest one `predeploy` saw before the deploy. Everything recorded after it would be lost.
  A snapshot taken after a bad deploy may hold the upgraded database, so it is not a way back.

PROVEN shows that the old server starts and leaves workouts, XP and events as they were. It does not
compare items, Energy, decay, outings or diaries. How that server scores later workouts was compared
only on the practice data above, and fights were not tried at all. If you can, go back before the
TestFlight build is out: the new phone build sends two things an older server refuses (step 3 of the
order above), and an installed build cannot be rolled back quickly. That is the other reason the
server goes first.

If the heartbeat was turned on, an older image never calls it, so its email will come after a rollback
even though the server is well.
