# Ironroad on the Watch with the iPhone at home: the first release

Date: 26 December 2026 · Roadmap node: `sh-watch-first`
Status: **live since 27 December 2026** ([the release](../../operations/2026-12-27-watch-by-itself-release.md)). Ollie
had asked on the 26th: "When design is done move straight onto implementing". What Ollie said is quoted. Everything marked *mine* is Claude's choice and can be
overruled.
Read with: [the Watch's own key](2026-12-26-watch-key-design.md),
[the phone-off test evening](../plans/2026-12-26-watch-phone-off-test-evening.md), and the
[whole design](../../../design/concepts/watch-first/README.md) this is the first step of, which also says who builds the rest.

## In plain words

Leave the iPhone at home. Go for a run in Apple's Workout app. Open Ironroad on your Watch: it finds the
run, sends it, and shows what it earned. Open the box there and then. Put on what was inside. Rub a lamp
while you cool down. If there is no signal, the run is kept on the Watch and goes by itself next time you
open Ironroad with signal.

Once, before you leave the iPhone behind: "Recorded workouts" has to be on in the iPhone's Settings, and
you tap one button on the Watch to let it look in Apple Health. History on the Watch shows that button at
the top until you have.

No new layout, no recorder of our own and no sign-in. Those are later stages. This release takes the
screens you have and lets them finish what they start.

**One thing it cannot change.** A lifting session logged in Hevy's Watch app reaches Hevy when the Watch
is next near your iPhone. That is Hevy's own rule. Runs, walks, hikes, swims and outdoor rides no longer
need the iPhone; Hevy lifts still do, until the lifting stage.

## What was asked for

- "Rethink every screen of the Watch app as if it were the only surface that we were to use Iron Road
  on", because people leave their phones behind at the gym or on a run.
- "Spec then when finished go to Plan and at the end we can rework the key so it enables it all."
- "When design is done move straight onto implementing."

**It has worked when**, with the iPhone switched off, Ollie can finish a run, see its XP on the Watch,
open its box, wear what came out and rub a lamp.

**It would be a failure if** the same run paid twice; a box or lamp looked spent when it was not; the
Watch said "sent" about something still waiting; a player had to type or paste anything; or a player who
never leaves the iPhone behind noticed anything worse.

## What changes on the Watch

**Boxes.** A result with a shut box has one main button, "Open loot" or "Open casket". It leads to a page
with the chest alone. One tap opens it and lists what was inside, first finds marked NEW, with "View
inventory" beneath. If gear came out, each piece opens its own page, where it can be worn. The same chest
is offered from the entry in History, so an older box can be opened too, one after another if there are
several. (This is the paused
`sh-watch-opens-boxes` design with the iPhone taken out of the middle.)

**Lamps.** The ritual is unchanged. Only the messages about the iPhone go.

**Gear.** An item's page gets one button: Wield or Wear, or "Take off" when it is on. If the server says
no, its sentence appears under the button. The Watch also says what the iPhone says: "What you have on
when your lifts arrive is what counts."

**Finds.** Equip and Keep work without the iPhone.

**Shakes.** An item you can drink gets "Drink". One tap, as on the iPhone. *Mine to include: the key allows
it and the page would otherwise still say "Drink it in Ironroad on iPhone".*

**Same activity?** The question gets its two buttons, Same and Separate.

**Outings.** While Ironroad is open it looks for finished outings in Apple Health on the Watch and sends what
it finds. When one is accepted and you are on the launcher or in History, its result opens by itself, once.
One that has not gone yet sits at the top of History with its name, its time and the reason:

| Why it is waiting | What the row says |
|---|---|
| No connection | Kept on this Watch until there is signal. |
| The server is down or busy | Kept on this Watch. Ironroad isn't answering; it will try again. |
| No key, or it was refused | Kept on this Watch. Open Ironroad on your iPhone once to send it. |
| No key can be had (added 27 December 2026 after review) | Kept on this Watch. Ironroad Settings on your iPhone says why it can't go yet. |

- What counts: exactly what the iPhone would score by distance. Runs, walks, hikes, swims and outdoor
  rides, from any app that saves them to Health. *Mine: the page said Apple's own app; the iPhone takes
  any, and two rules would confuse.*
- What waits for the iPhone: indoor rides, anything without a distance, and anything scored by heart rate.
  The Watch reads no heart rate at all. Achievements that count an outing also wait, because the iPhone
  sends those with the climb. One line at the foot of History says so: "Lifts from Hevy, and outings with no
  distance, arrive through your iPhone."
- It follows the iPhone's "Recorded workouts" switch, which starts off. Off means the Watch stops looking
  and forgets what it had kept. So does turning off "Watch can make changes": the iPhone sends the same
  outings itself.
- The Watch asks for Health permission only from your tap. The panel is at the top of History until you have
  tapped it, and always in Watch Settings. If "Recorded workouts" is off, it says to turn that on in
  Ironroad on your iPhone.

**The visitor.** If he asked for a run or walk and the Watch sends one that answers him, his errand is
settled then, not when the iPhone next wakes. Otherwise he can leave first.

**Honest messages**, the same everywhere:

| What happened | What it says |
|---|---|
| No key on this Watch yet | Open Ironroad on your iPhone once, then try again. |
| The iPhone can get no key for it (added 27 December 2026 after review) | This Watch can't do that. Use Ironroad on your iPhone. |
| You turned Watch changes off | Changes from this Watch are off. Turn them on in Ironroad Settings on your iPhone. |
| No connection; nothing was sent | No signal. Try again when this Watch is online. |
| Connected, but the server could not be reached; nothing was sent | Can't reach Ironroad. Nothing was sent; try again. |
| Sent, but no answer came | No answer yet. Tap to check. |
| The server refused | Its own sentence for wearing and drinking; otherwise one written for that action |

## What changes on the iPhone

- Settings gets "Watch can make changes", on unless you turn it off. It shows when a Watch is paired or one
  still holds a key.
- Inventory and Equipment catch up while they are open, because the Watch can now change them.
- Nothing else. It still finds and sends the same outings; the server recognises them.

## What changes on the server

**The Watch's key**: [its own page](2026-12-26-watch-key-design.md).

**One outing pays once, whichever device sends it.** Apple does not promise that a run has the same ID on
the Watch and the iPhone. So the server also compares: the same kind of outing, starting and ending
within two seconds of each other, is the same outing. The first to arrive is the one that counts and the
second is told "already have it". Today only the ID is compared.

**An old Energy reading stops counting.** Energy comes from the iPhone. With it at home, the server goes
on using the last reading and spends it down, workout after workout, though you have slept since. From
now on a reading more than three days old when the workout began counts as no reading, which already pays
the normal rate. If the iPhone checks in within seven days, the workout is put right as it is today, up or
down. The iPhone sends a reading when Ironroad is opened on it, so an iPhone left unopened counts the same
as one left behind.

| Four 60-minute sessions a week, last reading 50 | Session 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|
| Today | ×1.00 | 1.00 | 1.00 | 0.75 | 1.00 | 0.75 | 0.75 | 0.25 |
| After | ×1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 |

It works both ways. A very rested player gets 1.00 where they might have had 1.10. And a tired player who
does not open the iPhone app for three days is paid the normal rate instead of a reduced one, and keeps it
if they stay away seven days. The October design closed that gap on purpose; this opens it again, because
the same rule was cutting honest players to a quarter. Readings from a player with Sleep recovery off do not go stale, because the server already
counts a standard night for them.

## Decided, suggested and open

**Ollie's**: the direction, the three steps and building straight after. "Configure on iPhone once;
supported Watch reward actions subsequently work directly with the server" (EP8).

**Mine, going ahead unless overruled**
1. Three days for Energy, and the exemption for Sleep recovery off. This replaces two October rules, both
   chosen for Ollie: a reading never expires, and there is no normal rate for a missing check.
2. Swims and indoor walks and runs count, because the iPhone already scores them the same way.
3. The visitor's errand and shakes are in. A shake is drunk with one tap (D49, chosen for Ollie on
   22 December).
4. Gear still counts at the moment lifts arrive. The page suggested "from when you trained". That rule is
   less generous to a player whose gear change waited for signal, and gear does nothing for outings. Left
   for later.
5. An outing that arrives more than a day late still sends no notice (D39). The Watch shows it instead.
6. Opening a box needs signal. The page drew one opening without. It would mean showing contents the
   server has not confirmed.
7. The Watch no longer relays through the iPhone at all. The iPhone keeps answering Watches that have not
   updated.

**Open, for the test evening**: whether Ollie's Watch, with the iPhone off, reaches the server on Wi-Fi and on
mobile signal; how soon it can read a finished run; when a Hevy session arrives. None blocks building.
Step 1 comes before anything is uploaded; the rest before calling it live.

## Approaches

**A. Finish the paused design: the Watch asks the iPhone, the iPhone asks the server.** Mostly written.
It fails the one thing asked for, because the iPhone has to be near.

**B. The Watch talks to the server and keeps nothing.** Simplest direct version. A run finished in the
woods would wait for the iPhone after all.

**C. The Watch talks to the server, and keeps finished outings until they are taken.** *Picked.* Outings
are safe to repeat and lose nothing by waiting. Boxes, lamps and gear are not kept: they need an answer
to mean anything.

**D. Straight to our own recorder.** What the page ends with. It needs all of C first, and a real Watch to
prove heart rate on.

## Not in this release

The live centre cell, the Train page, the gear wardrobe, one notice per workout, Ironroad's own run or
lifting screens, sign-in on the Watch, planning, selling, dropping, mixing, deleting, the map. No
accessibility work, as always in Ironroad.

---

# For the builder

Facts below were read from the code on 26 December 2026. File names are where each thing lives today.

## Shape

- **Base.** `master`. The sign-in work (PR 441) also changes `ConnectionSettings`, but nothing here depends
  on it: the grant is its own record and uses `ReadRequestIdentity.current(settings).scope`, which both
  have.
- **After any write on the Watch**, call `refresh()` on the affected models directly, never
  `hub.refresh()`, which can hand back a pass that began before the write
  (`WatchLampRitualScreen.swift:297` says why). Do it after a failure that is not a refusal too.
  - box: bag, results, list of boxes · lamp: bag, skills · wear, take off, find: equipment **and** bag ·
    drink: bag · question or sent outing: the open entry, history, skills, results.
- **Words** live in one table under `Apps/Shared/Orchestration`, registered with `DisplayCopyRegistry`.
  The speech rule bans "workout", "set", "session", "training" and others; say "outing" and "connect".
- **Requests** go through the one small Watch type on the key's page, which uses the shared clients and
  records what really happened underneath. `SkillsAPIError.errorDescription` is never shown on an action
  page: its words are about keys and Energy XP.
- "Nothing was sent" may be claimed only for a first send, and only for no key, changes off, 401, 403 or a
  URL error that proves it. "No signal": `notConnectedToInternet`, `dataNotAllowed`,
  `internationalRoamingOff`. "Can't reach Ironroad": `cannotFindHost`, `cannotConnectToHost`,
  `dnsLookupFailed`, `secureConnectionFailed`. Everything else is "No answer yet".

## Boxes

Take from `origin/claude/watch-opens-boxes`: `WatchResultBoxStore`, `WatchResultBox`, the casket pictures
and `LOOT_ASSETS.md`, haptics, `firstFinds`, `openTitle`, proof samples and their tests. Leave
`DropRelay`, `PhoneDropRelay`, the relay wiring and its sentences. Do not merge the branch.
`WatchBoxScreen` was never written.

- `open` is `openDrop(workoutID:)`. A repeat answers the same items with `duplicate: true`, so nothing is
  remembered. 409: "This loot isn't ready yet. Try again in a moment." 404: "This loot is no longer on
  the server, so it can't be opened." After every try, read the list of boxes again.
- Opening state must survive the wrist dropping or another result arriving: rebuild it from the list of
  boxes, with no second celebration.
- If the list cannot be read, do not claim to know the box is shut. The button may stay; a repeat is safe.
- Entry page: offer the chest when `drops.unopened(for: entry ID)` returns a bundle, and open *that bundle's*
  `workoutID`: a box earned by an activity kept inside a Hevy entry has its own. Then offer the next.

## Lamps

Keep `WatchLampRitualStore`'s saved request and one-unresolved-rub rule. Swap the send closure for
`spendLamps` with `request.serverRequestID`, so a rub left unresolved by the old relay finishes under its
old ID. A rub settles only on a 200 with the same ID or one of the four `LampSpendRefusal` codes.

**First send only:** 401, 403, no key, changes off and the "nothing was sent" errors mean nothing was spent.
Clear it and say so. **On Check result, or for any rub loaded from disk,** the same answers prove nothing
about the first send: keep it under the same ID, show the reason, ask for a key after a 401. New rubs are
never queued.

*Added 27 December 2026 after review:* Inventory shows a row, "Check result", for as long as the player has not
heard the end of a rub: on its way, waiting for Check result, or over with nobody looking. It does not depend on
the bag, because the last lamp takes its space with it. An outcome counts as read once the page has had it in
view for a second; until then the next visit shows it. A rub whose reward has come stays saved until it has been
read, so after a restart Check result asks again under the same ID and the server repeats what it gave.

## Gear, finds, shakes

- Barbell copies: `updateEquipment(slot:itemID:copyID:)`. Everything else: `wear(itemID:slot:)`, nil takes
  off. Each clears the other's slot where hands clash, so read both afterwards. `WearRefusal` carries the
  sentence. The Barbell's route sends none: 404 "You no longer have this one.", 400 "That doesn't go in
  that slot." Never queued.
- Finds: replace the two `#if os(iOS)` branches in `EquipmentDiscoveryStore`. Operation ID, saved pending
  action and `stale_slot` handling stay. On the Watch a 401 or 403 keeps the saved action, which today it
  would drop. When the list could not be read, say so instead of "No saved
  finds here yet."
  *Added 27 December 2026 after review:* the saved action is for trying the same choice again. The other choice
  is a new action that takes its place, on both devices; the server judges each by itself.
- Shakes: `drink(_:)`, the iPhone's request and answer handling, button disabled while sending.
- **Added 27 December 2026, from the first real run with the iPhone off:** Inventory gives anything held the
  next free space at once, in the iPhone's own order. Until then a lamp or a piece of gear had a space only
  after the iPhone's Inventory had been opened, and what the Watch had just won sat under 28 empty squares.

## Same activity?

Draw the server's `question.prompt` and `detail` with `sameLabel` and `separateLabel` in
`WatchActivityReceiptView`. 200, 409 and 404 all mean: reload the entry, history, skills and results. No
signal: say so and leave it open.

## Outings

- **Share the mapping.** Move HKWorkout → `RecordedCardioWorkout`, and the activity table, from
  `HealthKitWorkoutClient.swift` to `Apps/Shared/HealthWorkoutMapping.swift`, used by both apps. Not in
  `Orchestration`, which the watch-face extension and the SwiftPM target compile without HealthKit. The
  heart-rate query stays where it is: `HeartRateQueryScanTests` allows the text `.heartRate` in that one
  file only, and a name such as `.heartRateFallback` counts.
- **Permission.** Read workouts and cycling power, nothing to write. Ask from a tap, when
  `getRequestStatusForAuthorization` says it should. Apple says a Watch app inherits the iPhone's answer, so
  often no page appears. Health never says it was refused, so the panel says only: "This Watch looks for
  outings while Ironroad is open. Last found: …".
- **Qualify.** Run `HealthActivityAdapter` with no samples and no heart-rate reference. Send only when the
  method is `performanceDistance`. Everything else is ignored, silently.
- **Start line.** The start of the local day on which reading was first turned on for this account on this
  Watch. Saved once, never moved back. Turning it off and on again draws a new one. Without it, a new Watch
  would be paid for old runs. An outing counts when it *ends* on or after the line, as on the iPhone;
  check that in code, not in the predicate.
- **Reading.** While the app is active, one anchored query with its update handler, so a run that Health
  hands over a few seconds late is still caught. Move the anchor only after every qualifying outing in the
  batch is on disk. "Database inaccessible" means locked: try next time.
- **Keeping.** Encode once, save the exact bytes, resend them unchanged, oldest first, at most 20 a pass.
  File by account. File protection until first unlock; excluded from backup.
- **Sending** on activation, when one is found, and after each hub cycle while something waits:
  200 or 409 → remove; 400 → remove and log; no connection, 404, 5xx → keep; 429 → keep, wait 60 s;
  401 → keep, stop, ask for a key; 403 → keep, stop, do not ask, try again next day.
  *Added 27 December 2026 after review:* after a round the server failed in, outings wait 1, 2, 4, 8, then 15
  minutes, until one is answered for good. Each send counts towards the Watch's 60 a day, whatever the answer.
  The visitor's answer is still sent meanwhile.
  *Added 27 December 2026 after review:* while the grant says `unavailable`, what is kept stays and waits as it
  does for a missing key, but the panel offers no button and says that the iPhone's Settings has the reason.
- A workout purged from the Watch's Health does not remove its kept summary. Only these do: `readsOutings`
  false or `changes: "off"` for the current account, or a different configured account. Never a missing
  answer, an unreadable Keychain or a Watch not yet unlocked.
- **Showing it.** After a new 200 that is not `pending` or a repeat, refresh results and open the newest new
  one once, through the coordinator's foreground path so that a notice for the same event does not open it
  twice. Never over another open page.
  *Added 27 December 2026 after review:* the server lists unread results oldest first and the Watch reads
  twenty, so a player who leaves results unopened would never see today's. `GET /workouts/<id>` therefore names
  the entry's own result (`resultID`, an optional field that older apps ignore). The Watch asks for that one
  alone when its page has left it out, and the entry in History leads to it for good. The result also opens
  before the visitor is answered, who can take a minute.
- No background promise. Background delivery is hourly at best on watchOS and reported unreliable.
- **Visitor.** Before removing an accepted outing, save its facts by account (ID, activity, start, end,
  distance, award ID). Judge them with `RandomEventHealthProof` against the visit he is on and any he has
  left unfinished. Resend the proof on each pass until 200, 400, 404 or 409. For a `pending` outing, keep
  the facts until its question is answered. Failure here never affects the outing.
  *Added 27 December 2026 after review:* nothing tells the Watch when the question is answered on the iPhone, so
  it keeps that outing's bytes and sends them again, one waiting outing an hour in all. The answer says whether
  it still waits.

## Server: the same outing

One helper answers "is this the same outing?": this player's Health record of the same activity whose start
and end each differ by at most 2 s, and whose distance is within 5% (`ActivityMatching.Rules.v1
.figureTolerance`) or missing on either side. The distance is there for corrections: a run typed into
Health as 50 km, deleted and typed again as 5 km with the same times, is a new one. A copy that Health
syncs carries the workout's own saved distance, so it always matches. The 2 s is one named constant,
`sameOutingSeconds`. The helper is used in three places.

- **Recording** (`SQLiteHealthActivityStore.record`). The same ID, or no row with this ID and the helper
  finds one → `duplicate`; store nothing. The first figures stand: two devices can work out slightly
  different ones. The same ID never goes through the distance test. The same ID with another activity or
  other times is still 409.
  - The reply echoes the ID the caller sent. The installed iPhone app rejects any other and would resend for
    ever. It carries the first record's activity and link state, and no XP while that is pending.
  - Deleted outings match too, and nothing comes back. The cost: one deleted from the Log and saved to Health
    again with the same times stays gone. If several match, prefer one still in the Log, then the earliest.
- **The visitor** (`SQLiteRandomEventStore.complete`). When the claimed ID is unknown, use the helper with
  the claim's times; allow the same 2 s on the end. The stored record's own times still decide. A visit
  already claimed is compared exactly today, so the second device gets a 409. When both times are within
  2 s of the saved claim's, answer `duplicate` with the caller's own award ID (the iPhone refuses a receipt
  that names another), and give nothing again. Any other claim on it is still 409.
- **Achievements** (`SQLiteDiaryStore.readStoredOutings`), so a deleted run still unticks. That file belongs
  to the iPad work just now; agreed with that session who adds it.

**Not here: a better copy that arrives second.** A session known only by its length is paid half, and stays
so if its heart rate comes later from another device. The Watch cannot cause that: it sends only outings
with a distance, which the server scores by first. An iPad can. The iPad work adds the rule on top of this
one, in the branch that answers a repeat, so keep that branch easy to find.

Log one line for every repeat, saying which it was (same ID and figures, same ID with other figures, or
matched by times) and the differences, with no player data. The test evening reads that line.

## Server: old Energy readings

In `cachedEnergySnapshotRow` (`SQLiteRecoveryEnergyCostRevision.swift:43`), after fetching the newest row:
return nil when `rollForwardSnapshot(from: row).assumedNightTimeZone` is nil and `startedAt − as_of` is
more than 72 h. Not in the SQL: an older sleep-off reading must not step forward in its place. Exactly
72 h still counts. No migration, no new scoring or rules version; the existing no-reading path does the
rest. The age tested is that of the reading the estimate would start from. After a re-price that can be
older than the iPhone's latest, because readings that still hold the old cost are skipped. Log "reading too
old" with both ages.
*Added 27 December 2026, after the review with the iPad work:* a workout scored from no reading names no device,
and only the device that keeps Energy now, or the one a workout was scored from, may put its score right. So the
devices that sent the last reading before the workout began and the first one after may as well: when Energy
changes hands around a workout, they are the ones that know what it started with. The first one after may only
if it carried on from the reading before, which its passive anchor shows, or if that reading has been cleared
away. An app from before devices shared one Energy counts on its own, and is refused once another device keeps
the Energy again. Known gaps, all needing a second device on such an app: while it keeps the Energy it may
always answer, and two counts that both began before 14 October 2026 look alike.

Monitoring: a critical report sends an email, and a week away from the iPhone must not. The cause cannot be
told apart later, so change the levels: `energySnapshotStale` turns critical at 14 days instead of 7, and
`energyProvisionalScores` only when there is no reading at all or none in 14 days. The cost: an iPhone whose
uploads have silently broken emails a week later than now. Three test files and the runbook hold the old
numbers.

Amend the October multiplier spec (lines 21, 175, 233, 446), the prune comment and the guide sentence in
`PhoneWikiScreen.swift`.

## Watch target, privacy, release checks

- `project.yml`: HealthKit.framework, `com.apple.developer.healthkit`, `NSHealthShareUsageDescription`
  ("Ironroad reads the outings you record on your Watch to work out XP. Your server gets a summary of each
  one, never your heart rate."), and the **update** string too: Apple refused build 3553 without it on the
  iPhone.
- Watch `PrivacyInfo.xcprivacy`: add Fitness and Health, linked, not tracking, app functionality.
- Extend `prepare_testflight.py` and `verify-push-build-metadata.py` to require these on the Watch.
- Update the privacy audit, the draft policy (the Watch may ask too; it sends outings and game choices;
  it keeps unsent outings), `ironroad-app-spec.md:928`, the runbook, HANDOVER.
- The new capability means new signing profiles. Prove a signed archive before release day.

## Order of release

Ollie does steps 1 and 2 of the test evening with today's app while this is being built. If step 1 fails,
nothing is uploaded until the cause is known. Then the server; today's apps are unaffected. Then one
TestFlight build, which holds both apps. The way back is the iPhone switch for one player, `WATCH_KEYS_ENABLED=false`
for everyone, or the previous server image, which ignores the new table.

## Proof

- Server: the key's list on its own page. A second copy of an outing by ID, by times, with other figures,
  while pending, after deletion, and a genuinely different one 3 s apart; one outing one payment, in both
  orders; the visitor completed by the second device under another ID. Energy at 72 h and one second over,
  unknown sleep source, sleep-off at 14 days, a skipped fresh reading, sweep and later iPhone check.
- Watch unit: every action with success, refusal, lost answer, no signal, no key, account change part-way.
  Lamps: spent, answer lost, key replaced, Check result gets 401, new key gives `duplicate` and one lamp
  gone. Outings: before, on and across the start line, indoor ride, no distance, too fast, lost answer then
  resend, purge while waiting, each switch off, "not known", account change, wrist locked, signal lost before
  the visitor's proof.
- Both apps encode the same workout to the same bytes.
- Watch screens at 40 mm and 46 mm for each new state, against the visual standard.
- Not provable here: a real Watch with no iPhone. That is the test evening, before the roadmap says live.
