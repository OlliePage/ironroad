# One player, two devices

How an iPhone and an iPad, or two iPhones, share one account without one harming the other. The rules are the server's
wherever they can be, because installed builds cannot be changed. Nobody is ever asked which device is the main one.

## Energy: one device keeps it, the others show it

Each install has its own record of rest and training, and used to send its own Energy. Two devices then disagreed, and a
new one started at 100, so a tired player could be paid as if fresh.

- The **keeper** is the device whose reading the server stored last. Only its readings are stored, and only its answers
  about a workout's Energy count, but for the devices that knew what a workout started with
  ([who else may answer](../2026-12-26-watch-first-release-design.md)). Nothing marks it in the database: it is the newest reading's `store_instance_id`.
- Any other device **follows**. It reads `GET /energy/reading`, shows that Energy and sends nothing.
- A follower takes over by itself when the keeper has gone quiet, carrying on from the keeper's last reading
  (`continuesSnapshotID`). How long it waits depends on whether it knows of a night the keeper does not:

| The device asking | Waits after the keeper was last heard from |
|---|---|
| Holds a real night the keeper has not counted | Not at all |
| Holds none | 8 hours, then counts a standard night |
| Either one is an older build that does not say how it counts sleep | 36 hours |

- "Holds a real night" means Health has shown it one, at least an hour after waking, not that its sleep switch is on.
  Making it wait would price the morning's workout without that night: iCloud can bring it to the keeper days late.
- Eight hours is enough because a standard night is within about seven points of a real one, while waiting for a real one
  that never comes costs all 24. With 36 hours, an iPad taken away for a weekend showed 45 on the Saturday, not 69.
- No night is meant to count twice. The price is that some real nights count as standard ones, and a few are missed when
  the only device that holds them stays shut for a day or more.
- A device whose sleep switch is on but whose Health has shown it no night yet counts standard ones until the first real
  one, whether it carried its Energy on or began at 100. An iPad on its own does not drain.
- After that first real night, real ones count. **When none has ended for 36 hours, standard ones count again until the
  next.** Ollie, 27 December 2026: "bring them back" (`en-standard-nights-return`). A Watch forgotten on Monday night
  costs nothing from Tuesday evening. The rules a later change must keep:
  - A morning is owed a standard night when no real night ended within 12 hours of its 07:00, and the real nights either
    side of it are at least 36 hours apart (`nightIsMissing`). Until a later one comes, the far side is now. So it makes
    no difference when the app happened to be open.
  - Each sleep stands for its own day. A night's row ends at 12:00 UTC, so it can hold two sleeps, and outside the UK it
    can cut one in half (`realNightEnds`). A night still going on settles nothing until it has stopped moving
    (`newestSettledNight`), and for a workout not until twelve hours after it seemed to end.
  - Only a read of Health that worked can say a night is missing. After that, each morning's counts at 07:00, as with
    sleep off, and the reading says `assumed`, so the server adds the same nights to its own estimate.
  - A real night that turns up later takes the place of the standard one, so no night counts twice, and takes nothing
    from the mornings after it. Standard nights from while sleep was off, or from before the first real night, are never
    replaced.
  - A workout waits until every night that could change its answer is settled (`nightsAreSettled`). In a stretch without
    real nights that is 19:00 the same day, because last night's sleep may still be on its way from the Watch. If the
    last real sleep was over 20 hours before it and no standard night followed, it is never answered, as before.
  - The answer holds what had been slept when the workout began (`events(asOf:)`), whatever a later sleep has done to the
    same row since.
  - A device that has let go of the Energy keeps such a workout's question, and answers it, before it starts to follow.
  - Switching Sleep recovery off settles a missing morning at once, with a standard night.
  - Nights missing from before an update stay missing, apart from the run that is still going on.
  - Any sleep Health holds counts as a night, so a nap with the Watch on stands for that day's sleep.
  - **Accepted limit:** another device can take over before the 36 hours are up, from a reading that says `measured`. If
    it had not been opened since the last real night, the morning just before that reading is not made up. The reading
    does not say whether that night was in it, and guessing could count it twice. It would need one more field, from the
    server too.
  - **Accepted limit:** if the app is opened after the 36 hours are up but before last night's sleep has reached Health,
    a workout can be answered with a standard night that the late sleep then takes back. The answer is up to 24 points
    too high. In simulated histories that was about 1 workout in 5,000.
- Once a device has taken over, the old keeper's uploads are refused (409 `energy_kept_elsewhere`) and it follows.
- A follower's answer about a workout is met with "pending", never an error. The keeper has seven days to answer.
- A device that used to keep the Energy answers, before it lets go, for the workouts that began before its last reading.
  Only it knows how rested the player was then. It waits a day and a half for that at most.
- Asking to take over lasts one refresh. If the upload is lost, the device goes back to following and asks again next
  time. If only the server's answer is lost, the next reading names this device as the keeper, and it carries on.
- A player with one device notices nothing. A new iPhone, or the app deleted and put back, carries on from the last
  reading instead of starting at 100.

The rule is `RecoveryEnergyKeeping` in `Sources/IronroadCore`. The server decides with it, and the app uses the same code
to know when to ask.

**Before each release that carries this:** on the rehearsal copy, check that every player's newest reading comes from the
iPhone they use. The query is in the production runbook.

## Apple Health: one outing, one sitting, one weigh-in

iCloud gives both devices the same records, usually with the same ID, but not always and not at the same moment.

- **An outing** of the same kind with the same start and end, to two seconds, is one outing. It is paid once and stored
  once. Two seconds and no more: recordings ten seconds apart are two on purpose.
- **The fuller copy pays.** On an iPad a tennis match can arrive hours before its heart rate, and time alone earns half.
  If the better copy comes later, from either device, the outing is priced again. This only ever raises the pay. XP a
  player has seen never goes down.
- **An iPad waits** twelve hours, from when it first saw a workout, for a heart rate that may still be on its way.
- **Mindful minutes** are paid minute by minute: the server pays only for minutes no other sitting has covered, and runs
  one daily limit for the player.
- **A weigh-in** with the same time and weight is one weigh-in. A corrected weight is a new one.
- **Two players on one iPad** share its Health records. An outing pays the first account to send it; the other is told
  it is already recorded and stops sending it.
- **In the diaries** an outing belongs to the player whose Health switch was on when the app read it, on an iPhone too.
  The app keeps it for them, even unsent, when another player signs in. The server refuses a second player's copy,
  unless that player is the one who was paid for the outing.
- **Deleting** an outing from the Log deletes it for both devices. A copy never brings it back.

## Visitors

- Only a tap on the switch says "visits are off". A device that has never been asked, or where cardio was never on, says
  nothing, so it cannot send the Roadwarden away from the other one.
- A visit's reward or farewell belongs to the player. The first device to show it tells the server
  (`POST /events/:id/seen`), and the others leave it out. Anything a device meets for the first time more than three days
  late is kept in the visitors' list but not played.

## Results, level-ups and diaries

- A result is new until one device has opened it. Another device then drops its forge, its banner and its unread mark.
- A device works out what was opened elsewhere only from a complete list of new results, and asks about each one once.
- A banner raised while the app is in the background does not count as seen.
- A forge that has not been played yet is saved with the bell, so closing the app does not lose it.
- A diary page saved on the device never celebrates. The celebration waits for the server's answer.
- "Same activity?" can be answered on either device. If it was answered on the other one, this one shows the answer.

## Signing in

One sign-in for each kind of device is a separate card. As sign-in was first designed, signing in on an iPad would sign
the iPhone out. That must change before sign-in opens to players.

## What stays on one device, on purpose

Sleep and heart-rate readings, the two heart-rate limits set by hand, notification permission, the map's place, the lift
on Home and which switches are on. The words beside those switches name the device in the player's hands.
