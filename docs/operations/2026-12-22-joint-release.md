# Joint release, December 2026: what has to happen, in order

One release carries two branches: [#426](https://github.com/OlliePage/ironroad/pull/426) (server
and shared code, built on Linux) and the Mac session's TestFlight fixes. Nothing here has been
deployed. **Ollie gives the go-ahead once, for the server deploy and the TestFlight upload
together.** The commands are in the [production runbook](production-runbook.md); this page is only
what is different this time.

## What is new for the server

| Change | Migration | Switch |
|---|---|---|
| Why a device's notifications were switched off, and a way for it to ask | `v80-push-disabled-reason` | none |
| A repeated fight submission gets its stored result | `v81-fight-submission-result` | none (fights are hidden from players) |
| Comeback bonus | `v82-comeback-source` | `IRONROAD_COMEBACK_BONUS`, off |
| A knock-out sends the traveller back to the last campfire | none | none (the world is hidden from players) |
| A beaten boss stays dead, wins from before this release included | none | none (the world is hidden from players) |
| The health report counts failed notifications of all nine kinds, not three | none | none; expect it to warn more readily |
| Indoor bike rides score by effort | none | none; rides already recorded keep their XP |
| Runs, rides and swims get the loot they win; those already recorded get theirs once, unopened | `v87-activity-chests` | none |
| Deleting a run, ride or swim takes its XP back. Ones deleted before this release lose theirs at the server's first settlement pass, with one note in the inbox if a level changes, and no alert | none | none; total level can go down |
| An operator can export or erase one account | none | none; two commands run by hand, never over HTTP |
| `grant-item` and `list-users` refuse a database that is not there | none | none |

## On a Mac, before anything is merged

1. Regenerate the project: `scripts/regenerate-project.sh` (XcodeGen 2.46.0). Until then the Watch
   app does not build, because new shared files are not in the project.
2. Build both apps. These files were edited on Linux and have never been compiled:
   `Apps/iOS/HealthKitWorkoutClient.swift`, `Apps/iOS/CardioAwardStore.swift`,
   `Apps/iOS/PhoneRootScreen.swift`, `Apps/iOS/Fight/FightEncounterCard.swift`,
   `Apps/iOS/Fight/PhoneFightCoordinator.swift`, `Apps/iOS/WorldMap/WorldMapView.swift`,
   `Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift`, `Apps/Shared/SkillsAPIClient.swift`,
   `Apps/watchOS/WatchSkillDetailScreen.swift`, `Apps/watchOS/WatchMasterProof.swift`,
   `Apps/watchOS/IronroadWatchApp.swift`, the Watch face stats, and both apps' notification
   coordinators.
3. Run these native suites: `CardioAwardStoreTests`, `PhoneFightCoordinatorTests`,
   `FightEncounterClientTests`, `PhoneNotificationCoordinatorTests`, `PhoneOutcomeInboxTests`,
   `NotificationInstallationTests`, `WorkoutOutcomeClientTests`, `PhoneNotificationRetryUITests`,
   `WatchNotificationCoordinatorTests`, `WatchComplicationTests`, `WatchSkillComplicationTests`
   and `WatchStatComplicationTests`.
4. Look at three things: the "Aura sight, unmet creature" preview; one lost fight on a simulator;
   and "Next to wear" on the Watch's Shoulders page (`--watch-master-proof skill`).

## Order

1. Merge #426, then the Mac session's branch, each after its own checks.
2. Run the runbook's sections 1 to 3 on the merged commit. The Linux SQLite gate matters, because
   this release adds migrations. `v87-activity-chests` also adds rows, so count them on the
   rehearsal copy before and after: `SELECT item_id, SUM(quantity) FROM session_drop WHERE
   workout_id LIKE 'activity-%' AND opened_at IS NULL GROUP BY item_id`.
   Read off the same copy what deleted runs, rides and swims still hold, which is what the new
   server takes back:

   ```sql
   SELECT event.user_id, event.skill, COUNT(*), SUM(event.xp)
   FROM xp_event event
   JOIN activity ON activity.user_id = event.user_id AND activity.activity_id = event.workout_id
   JOIN workout_log log ON log.user_id = event.user_id AND log.workout_id = event.workout_id
   WHERE event.kind = 'earned' AND log.deleted_at IS NOT NULL
   GROUP BY event.user_id, event.skill;
   ```

   The rehearsal itself does not show this: it runs with that pass switched off
   (`ACTIVITY_SETTLEMENT_INTERVAL_SECONDS=0`).
3. **Deploy the server first.** The new phone build sends two things an older server refuses: the leg
   a walk was priced from, and the question about its notifications.
   While the migration rehearsal's copy of the production database is at hand, run `account-export`
   and a dry run of `account-erase` on that copy for `owner`. Neither has met real data yet, and both
   refuse a database whose tables differ from their list. Then delete the copy.
4. Check the server: section 5 of the runbook and `scripts/verify-notifications.sh`, which now
   tests the new route. The runbook expects a total level no lower than the baseline. If the query
   above returned rows, a total level lower by what that XP was worth is expected, and is no reason
   to roll back.
5. Upload the TestFlight build with `make update`.

## On Ollie's own iPhone and Watch, afterwards

1. Put a stat on the Watch face, including Hitpoints and Total level, and check it matches the app
   (six checks at the end of the
   [Watch stats spec](../superpowers/specs/2026-10-05-nt-watch-stat-complications.md)).
2. Let a notification arrive, look at it, then open the app. The server logs nothing when the app
   asks about its registration, only a failure (`Could not read device push registration`). Check
   with `python3 scripts/update_push.py --list-installations` that the iPhone and the Watch are both
   still listed as on.
3. Record an indoor bike ride and compare its XP with the minutes and effort, not the distance.
4. Open the Log. Runs, rides and swims recorded since late September show a loot box if they won
   something; a run logged in Hevy shows it on its workout's row. Entries older than the newest 50
   are listed below them for as long as a loot box waits on them, and go once it is opened.

## If something goes wrong

Follow the runbook's section 7. The new migrations add tables, columns and unopened loot boxes. The
only stored rows they change are clue rewards still unopened on a run, ride or swim, which can gain
one more of the same item. But nobody has yet started the previous server image on a database that
has them, so do not count on rolling back until the rehearsal has shown it. The previous server
also pays a deleted run, ride or swim again the next time it works its XP out afresh. An installed
phone build cannot be rolled back quickly, which is the other reason the server goes first.
