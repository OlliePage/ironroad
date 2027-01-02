# Privacy audit, December 2026

**Read:** 22 December 2026, at commit `0450dcdc` · **Roadmap node:** `pl-privacy-policy` ·
**Replaces:** [the September audit](2026-09-02-privacy-manifest-audit.md)

What Ironroad reads, keeps, sends and logs about a person, found by reading the source. The
[privacy policy](2026-12-22-privacy-policy.md) tells players the same in plain words. After the audit
come the [privacy manifests](#privacy-manifests), the
[App Store Connect answers](#app-store-connect-answers) and
[what only the owner can do](#what-only-the-owner-can-do).

Line numbers are for that commit. File names are unique in the repository unless a folder is given. Every
server route that accepts data is in an entry below, except two that carry nothing personal: publishing game
content and refreshing routines. Work on other branches that day was searched too. Apart from sign-in, which
is covered below, it adds no new kind of data, permission or recipient.

No app or server was run or contacted, so the live server's settings and data are not checked. This is not
legal advice.

## In short

- Ironroad reads Apple Health through four switches that start off. Since 28 December 2026 it also saves the lifts
  logged in it there, if the player allows it when asked at the first one.
- **Runs and walks recorded in Ironroad** (added 28 December 2026, and nothing in the app starts one yet):
  [what is in one](#runs-recorded-in-ironroad). The route never leaves the device except into Apple Health.
- **A heart rate goes between the player's own devices** (added 28 December 2026), from the Watch to the iPhone and, if they
  turn that on, from the iPhone to their iPad: [what is said, and how it is sealed](#heart-rate-between-the-players-own-devices).
  None of it goes to the server.
- **The iPad runs the iPhone's app** (added 27 December 2026). What this page says of the iPhone is true of an iPad
  as well, except that a Watch belongs to an iPhone.
- **Raw sleep samples do stay on the iPhone:** [how that was checked](#sleep-checked). So do heart-rate
  readings and date of birth. Scores worked out from them do not.
- **Lifts typed in Ironroad go to the server and are kept as they were sent** (added 27 December 2026, switched off
  until `IRONROAD_TRAIN_PARTS` names `lift`): [what is in one](#lifts-typed-in-ironroad).
- A summary of each recorded workout, weigh-ins, mindful XP and game choices go to the server. So does an
  Energy balance, whether the sleep switch is on or off.
- The apps contain no adverts, analytics, tracking or other companies' code.
- Three companies handle players' data: Fly.io, Apple and Hevy. Two more hold some of the owner's own: GitHub, in
  the private repository, and Anthropic (Claude), which has been shown it while working on Ironroad.
- The server keeps almost everything until somebody erases the whole account, or the player deletes
  [one kind of data](#deleting-one-kind-of-data) in Settings. The server is in London, but its daily copies and its
  logs are held in the United States.
- There is one account and one shared set of keys today. Whoever has the keys sees the owner's record, so
  friends have to wait for sign-in.
- **Both manifests were wrong.** Neither app declared that it reads the device's uptime clock. The iPhone app
  left out three kinds of data, and the Watch app said it collects nothing. Both are corrected with this
  audit.

## Where things are kept

| Place | What it is | How long |
|---|---|---|
| The server | One database on one encrypted Fly.io volume in London (`fly.toml:2,90-91`, `Dockerfile:76`, `production-runbook.md:4`) | Until erased. Age clears only Energy readings: after 14 days, unless a workout's result rests on them (`SQLiteRecoveryEnergySnapshotStore.swift:72-87`). An account that goes quiet stays. |
| Fly's daily copies | Copies of that volume. Fly says Amazon holds them for it, in the United States. | 14 days (`production-runbook.md:1227`) |
| Copies made by hand | Snapshots before a release, a backup kept off Fly, copies fetched to the owner's Mac, extracts for analysis (`production-runbook.md:716-722,1228-1234`, `analyst_export.py:2`) | No timer. Decision D7: within 30 days of an erase. |
| Server logs | What the server prints, held by Fly.io | Fly says 7 days to search, and a copy in the United States for 30 days |
| Fly's traffic samples | Some requests to the server, with the internet address ([entry 16](#16-internet-address)), held by Fly.io in the United States | Fly says up to 60 days |
| Files on the iPhone and Watch | The apps' private folders, locked until the first unlock after a restart | Until the app is deleted. Changing the server connection leaves the old ones. |
| Settings on the iPhone and Watch | The apps' saved settings (`UserDefaults`) | Until the app is deleted |
| Keychain on the iPhone and Watch | Server address, keys and notification ids. For the Watch face, also levels and the last readings. On that device only (`ConnectionSettings.swift:1810`, `NotificationInstallation.swift:67`, `WatchComplicationStore.swift:34-37`). The key for "Heart rate on your iPad" is the exception: iCloud Keychain brings it to the player's other devices (`NearbyKey.swift`). | May outlast the app ([not confirmed](#not-confirmed)) |

**Unless an entry below says otherwise,** what reaches the server stays there until erased, Fly.io is the
only other company that holds it, and `account-erase` removes it.

`account-erase` deletes every row of one account at once, and `account-export` copies them to a file. Both have
been on the server since v38, with a guide in `docs/operations/account-data.md`, and both were tried on a copy
of the real data on 23 December 2026, the erase as a dry run only. Neither reaches the copies and logs above,
files on an operator's computer or the test servers. The guide says what to do about each.

## From Apple Health

Every request but three is read-only: the iPhone's for a lift, the Watch's for a lift done on it ("A lift on the Watch", below), and
the one for a run recorded in Ironroad, also below. A lift logged in Ironroad is saved to Health as a strength workout: its start, its end
and Ironroad's ID for it (`LiftHealthWriter.swift`). The others ask to read and nothing else (`toShare: []`: `HealthKitWorkoutClient.swift:119`,
`HealthKitSleepClient.swift:48`, `HealthKitMindfulClient.swift:68`, `HealthKitBodyMassClient.swift:79`).
Each switch starts off (`CardioAwardPersistence.swift:252`, `RecoveryEnergyPersistence.swift:68`,
`PrayerAwardPersistence.swift:60`, `BodyMassHealthSyncPersistence.swift:90`).

Turning off workouts, mindful minutes or weigh-ins stops both the reading and the sending
(`CardioAwardStore.swift:382`, `PhoneDiaryStore.swift:364`, `PrayerAwardStore.swift:203`,
`BodyMassHealthSyncStore.swift:204`). Turning off sleep stops the reading (`RecoveryEnergyStore.swift:642`),
but the Energy balance is still sent (entry 4). What was already counted stays on the server, even if the
player then deletes it in Health (`CardioAwardStore.swift:445-448`, `BodyMassHealthSyncStore.swift:257-260`).

### Runs recorded in Ironroad

- **Into Health** (`AppleWorkoutRecorder.swift`): the workout, its pauses, distance, active energy as Apple works it out, and
  the route. The app also reads heart rate during that session (`SessionHeartRateSource.swift`), to show it.
- **Read back from Health** (`HealthRouteReader.swift`): the route of an earlier run that you race, so that its road can be drawn before you
  have run it again. Only routes that Ironroad saved itself, for which it asks no permission.
- **Leaves the phone:** the same summary as entry 1, and the distance at every ten seconds, whether it was indoors and what
  measured it (`ActivityTrackSubmission`). The server refuses a body with any other key, a place or a heart rate included.
- **Stays on the device:** the route, in a file of its own that is left out of backups and is removed once the run is sent or
  discarded (`RouteFile.swift`), the map drawn from it (`RunMap.swift`), which is never written down, the heart rate, and the trial
  record: when the app slept, when readings stopped, and what each
  step of saving answered. The player can send that record to somebody; it has no place, distance or heart rate in it. The Watch
  passes its own to the iPhone it belongs to, and it goes no further until the player sends it from there (`WatchTrialRecordSending.swift`).
  Neither is in a backup. Both go from the device when an account is deleted there, with whatever they hold of anybody
  else's workouts, because they do not say whose any of it was (`PlayerTraces.swift`).
- **A lift is in the trial record too** (added 28 December 2026): the time of each set and whether it was logged in the app, on the Lock
  Screen or on the Watch, a set taken back, when each rest and hold began and ended and what said so, a press on the Lock Screen that did
  nothing and why, START, Finish and Discard, and what saving answered. No weight, repetition, exercise or routine is in it
  (`TrialEvent` has no case for one, and `LiftTrialRecordTests` reads a whole one), but how long a hold or a rest was can be told from
  its times. The Watch's goes to the player's own iPhone, as a run's does. It leaves the iPhone or iPad only when the player
  presses "Send trial record".
- **Location** is asked for at the first outdoor run, "while using the app", and read only from START to Finish. Two files may
  name it, and a test holds them to that (`LocationScanTests.swift`).
- **Steps on a treadmill** (added 29 December 2026): on an iPhone, a treadmill run or walk with no machine joined is measured by Apple's step
  counter (`StepDistanceSource.swift`). Apple's question comes before the first such run's clock starts, never at launch. Only the metres from START
  to Finish are asked for, without the pauses. The server gets them as it gets any run's, with `steps` as what measured it, and never the steps.
- **A rowing machine, a treadmill or a bike** (added 28 December 2026): the app looks over
  Bluetooth while the page of a treadmill, a gym bike or a rowing machine is open in Train (since 29 December 2026, for two minutes at most), while the list of machines is open, or after a dropped link, and joins the one that is tapped (`BluetoothMachineLink.swift`). Before one is
  joined the look has no filter, because some Life Fitness machines do not say what they are. What has none of the four services and no name
  beginning "LF" is dropped at once (`NearbyMachines.belongs`), and not kept or listed. After a dropped link the look has its filter. Apple's
  question comes when such a page first opens, never at launch. It reads distance, time, speed, strokes, power and heart rate, and
  writes one byte, which asks a Concept2 to send four readings a second. The server gets the same as of a run, with `machine` as
  what measured it. The heart rate is shown only when nothing worn gives one, and is not kept. On the device stay the last ten
  machines (`KnownMachines.swift`) and what the last three sent (`MachineRawLogFile.swift`), with the heart rate blanked
  (`MachineRawLog`) and no name. The player can send those with the trial record: they do hold distances. Both
  go with a deleted account, as the trial record does.
- **On the locked iPhone** (added 28 December 2026): while a run goes on, its distance, pace, heart rate and the gap to the ghost
  show on the Lock Screen and in the Dynamic Island, where anybody who can see the iPhone can read them. iOS holds the panel on
  the device and nothing of it is sent (`TrainPanelActivities.swift`). It goes at Finish. The "Lock Screen panel" switch in
  Settings turns it off, and iOS has one of its own.

### Heart rate between the player's own devices

Added 28 December 2026. Read in the source; not yet tried on real devices. Both ways need the server's `watch` part switched on
for the player.

- **Watch to iPhone,** during a workout begun on the iPhone: one reading at most each second, with when it was taken and the
  workout's id. **iPhone to Watch:** the kind of workout, its start, pauses and distance, the next exercise's name, when the rest
  ends, how many records have fallen and ghosts been passed, and for a rowing machine or a bike its race (`BesideReader.swift`
  reads it, `PhoneBesideLink.swift` and `WatchBesideSession.swift` carry it). Apple's own link between a workout on two of one
  player's devices carries both.
- **iPhone to iPad,** for a player who has a Watch and Ironroad on an iPad (`NearbyHeart.swift`; a switch until 30 December
  2026): the same two messages, for a workout on the iPad, over Bluetooth (`NearbyRadio.swift`). Each is sealed whole with ChaChaPoly from Apple's
  CryptoKit, and opens for one minute (`NearbyParcel.swift`). A reading is sent only to an iPad that has first sent something
  the key opens (`NearbyRelay.swift`).
- **The key** is made on the iPhone once there is a Watch and an iPad. iCloud Keychain brings it to the player's other devices. Each
  player has one of their own, and it is never sent to the server. Deleting the account deletes it from all of them
  (`NearbyKey.swift`), on whichever iPhone or iPad that is done. Signing out leaves it.
- **Without a Watch, or without Ironroad on an iPad,** the iPhone does not advertise and does not ask for Bluetooth for it.
  `NearbyRelayTests.swift` and `PadBesideLinkTests.swift` hold them to it. A player who says no to Bluetooth, or turns it off
  for Ironroad in the Settings app, stops it.
- **With both,** the iPhone can be found at any time and the iPad looks during its workouts. Somebody near with a Bluetooth
  scanner can tell that such an iPhone is there. The number it gives out is the same for every player and names nobody.
- **Kept:** no reading, but for those of a gym bike, or of a run or a walk indoors, on the iPhone:
  [heart rate kept to race by](#heart-rate-kept-to-race-by). Any other is held in memory and shown for ten seconds, and it is in no file, log or trial record. The seconds in
  each of five heart zones stay in the run's file on the device it was begun on, until the run is sent or discarded.
- **Who else:** nobody. Apple carries the key in iCloud Keychain, which it says it cannot read.

### Heart rate kept to race by

Added 29 December 2026, with Ollie's yes to every reading (`docs/superpowers/plans/2026-12-29-train-race-by-heart-rate.md`). Read in the source.

- **What:** each reading that a Watch or a strap gave the iPhone during a workout begun on it, on a gym bike or a run or walk indoors, with the
  second it was measured (`LiveRun.swift`, `HeartTraceFiles.swift`). Beside them: what the workout was, when, how long, its pauses, the average, and the
  id of its result. A heart rate that a machine sends is not kept.
- **Leaves the phone:** no. It is in no request, no trial record, and no backup (`BackupListTests`), and the iPad and the Watch keep none.
- **Kept:** the newest 100 for each player. One under five minutes, or heard for less than 80 per cent of it, goes at Save.
- **Erased:** by Discard; by Delete in that iPhone's Log (`WorkoutDeletionStore.swift`); at the next START, if it was never saved; with the account, and
  when another player signs in (`PlayerTraces.swift`). **Not** by a deletion on another device: that is still to be built.
- **Older rides,** since January 2027: with Workouts on under Apple Health, opening the gym bike in Train reads the heart rate inside up to 20 indoor
  rides of the past year (`RunRecording.swift`, `HealthKitWorkoutClient.gymBikeRides`). It is held in memory while the page is open or the ride is
  raced. No file and no request has it; a race keeps only which ride it was against.
- **Who else:** nobody.

### 1. Recorded workouts

- **From:** Health, with its switch on in Settings › Connectors › Apple Health ("Every workout counts" until 30 December 2026): kind, start, end, active time, distance, energy burned,
  average cycling power and whether it was indoors (`HealthKitWorkoutClient.swift:418-446`), and the climb
  (`HealthKitDiaryOutingClient.swift:127-136`). Turning it on looks back 14 days
  (`CardioAwardStore.swift:49,256`).
- **Leaves the phone, to be scored:** the workout's Health id, kind, start, end, active time, distance,
  average power, how it was scored and, if by heart rate, the score (`HealthActivities.swift:17-29,107-110`,
  `WebhookRouter.swift:2820`). Energy burned stays.
- **Leaves the phone, for the diaries:** the Health id, kind, start, end, length, distance and climb of
  runs, walks, hikes, swims, rowing, paddling, yoga, pilates, stretching and mind-and-body sessions
  (`HealthKitDiaryOutingClient.swift:37-64`, `WebhookRouter.swift:889`). These go back to the first
  session the game has scored, or 30 days if there is none (`SQLiteDiaryStore.swift:514-520`,
  `PhoneDiaryStore.swift:368`). Older workouts copied from Hevy only for counting (entry 7) do not set that date.
  The Cycling diary, added after this audit was read, sends rides as well, just as far back, and says whether
  each was indoors. An indoor ride's distance and climb are sent and kept, although the diaries do not count them.
- **Leaves the phone, for a visitor's request:** the start, end and XP id of the workout that met it, and
  whether the switch is on (`RandomEventPayloads.swift:133-138`, `WebhookRouter.swift:797,815`).
- **Also kept on the iPhone,** left out of backups: each workout's kind, times and score
  (`CardioAwardPersistence.swift:95-129`) and the ids of up to 2,000 outings already sent
  (`PhoneDiaryOutingLedger.swift:12-15`).
- No route, map or location is read from Health for these.
- **From the Watch (added 26 December 2026):** the Watch app reads finished workouts and cycling power from
  its own Health store, while it is open, and sends the same scored summary for a run, walk, hike, swim or
  outdoor ride with a distance (`Apps/watchOS/WatchOutingReader.swift`, `WatchOutingStore.swift`). It reads no
  heart rate, sleep or date of birth. It follows the iPhone's switch, asks only when the player taps, and looks
  back no further than the day that was. Outings not sent yet wait in a file left out of backups; turning off
  "Recorded workouts" or "Watch can make changes" deletes them.
- **A lift on the Watch (added 28 December 2026):** Apple's own workout session reads heart rate and active
  energy while the lift goes on (`Apps/watchOS/Train/WatchWorkoutSession.swift`). The page shows the newest heart
  rate for ten seconds. Ironroad neither keeps nor sends it. At the end the session saves one strength workout to
  Health, with those readings and Ironroad's id for it. The server gets the sets, by the Watch's own key.
- **A run or a walk on the Watch (added 28 December 2026):** the same session also reads the distance, which is
  Apple's own total. Outdoors, and only if the player allows it, the Watch reads its location until Finish
  (`Apps/watchOS/Train/WatchRouteReader.swift`), for the route in Health and for nothing else. The places wait in a
  file left out of backups, which is deleted once the run is sent or thrown away. The server gets one finished
  activity, the distance at every ten seconds (`POST /activities/track`) and one outing, by the Watch's own key, and
  never a place or a heart rate. The seconds in each of five heart zones stay in the run's file on the Watch. They are
  counted by the player's highest and resting heart rates, which the iPhone sends to its own Watch beside the
  connection (`WatchHeartReference.swift`), and to nobody else. Each keeps them in a file left out of backups.

### 2. Heart rate

- **From:** Health, with the same switch: readings inside one recorded workout
  (`HealthKitWorkoutClient.swift:465-500`), the highest rate held in up to 400 workouts of the past year
  (`HealthKitWorkoutClient.swift:260-321`) and the median resting rate of the last 14 days
  (`HealthKitWorkoutClient.swift:329-361`, `CardioAwardStore.swift:53`). Or typed into Settings
  (`SettingsScreen.swift:868,894`). The past year is read when a workout is waiting for a score, and the figure
  is then kept for a day. It is read again if a typed-in maximum is removed, and not at all while one is set
  (`CardioAwardStore.swift:323,645-682`).
- **Leaves the phone:** no reading, maximum or resting rate. Only a score worked out from them (entry 1).
- **Kept:** readings in memory only, while a workout is scored (`CardioAwardStore.swift:124-126`). The
  iPhone keeps the maximum and resting rate it used, the median effort and the minutes in each effort band
  (`CardioAwardPersistence.swift:119-128,221-236`), left out of backups.
- **Who else:** nobody. **Erased** by deleting the app.

### 3. Date of birth

- **From:** Health, with the same switch (`HealthKitWorkoutClient.swift:111`). It estimates a maximum heart
  rate when there is nothing better (`HealthKitWorkoutClient.swift:363-379`).
- **Leaves the phone:** no.
- **Kept:** neither the date nor the age, only the maximum it led to and that it came from age
  (`CardioAwardPersistence.swift:218-223`).
- **Who else:** nobody. **Erased** by deleting the app.

### 4. Sleep

- **From:** Health, with "Sleep" on ("Sleep recovery" until 30 December 2026): each sample's times, stage and source
  (`HealthKitSleepClient.swift:98-148`, `SleepRecovery.swift:40-49`). Turning it on reads everything since the
  app made its Energy file, which is when this iPhone first connected, with no limit
  (`RecoveryEnergyStore.swift:161,377,656-659`, `HealthKitSleepClient.swift:106-118`). Someone who turns it on
  after six months has six months of sleep read.
- **Leaves the phone:** no sample. The server gets the Energy balance, and whether nights are measured or
  assumed (`RecoveryEnergySnapshot.swift:21-45`, `WebhookRouter.swift:1474`). It gets both whether the switch
  is on or off, because Energy changes what a workout earns (`RecoveryEnergyStore.swift:269-309`,
  `RecoveryEnergyPersistence.swift:300-304`). With the switch on, the balance includes what the player's sleep
  gave. With it off, each night counts as a standard eight hours (`RecoveryEnergy.swift:164-175`), and the
  balance still includes nights measured before.
- **Comes back:** the newest balance, and whether its nights were measured or assumed, to the player's other
  devices (`GET /energy/reading`), so that a second device carries on from it. Nothing about the sleep itself.
- **Also sent:** the balance before each workout (`RecoveryEnergyXP.swift:332-345`,
  `WebhookRouter.swift:1534`). Requests for a forecast carry today's Energy band, which the server uses for that
  answer and does not keep (`SkillsAPIClient.swift:505-515`).
- **Goes to the Watch:** the last 20 Energy changes, which for sleep means when it ended and the points it
  gave (`RecoveryEnergyDeviceSnapshot.swift:28,168-195`).
- **Kept:** samples in one iPhone file, left out of backups, with no age limit while the switch is on
  (`RecoveryEnergyPersistence.swift:20,203-206`, `RecoveryEnergyStore.swift:655-714`). For each night that
  counted, the same file keeps the time asleep, when the sleep ended and, if it earned a bonus, the minutes
  of deep sleep (`SleepRecovery.swift:239-267`). The list of 20 is in a file of its own on both devices,
  left out of backups (`BodyFigures`).
- **Erased:** turning the switch off deletes the samples at once (`RecoveryEnergyStore.swift:180-194`), except in
  [fault 7](#faults-found-for-other-work). What the file keeps for each counted night stays until the app is
  deleted.

### 5. Mindful minutes

- **From:** Health, with "Mindfulness from Health" on, from that moment on
  (`HealthKitMindfulClient.swift:118-168`, `PrayerAwardPersistence.swift:30-32`). If "Sleep recovery" is on
  too, it checks sleep at the same time, so that time asleep does not count (`PrayerAwardStore.swift:81-84,244`).
- **Leaves the phone:** the XP, when the session ended, and an id made from its Health id
  (`PrayerAwardStore.swift:261-265`, `WebhookRouter.swift:2731`). Since 27 December 2026 also when it began, the
  minutes that counted and the day they counted for (`SQLiteDerivedAwardStore.swift`), so that the same session
  sent by a second device counts once. The app and device that recorded it do not.
- **What the XP gave away before that:** the length, almost exactly, and so the start. The XP is 136 a minute for the first
  60 minutes of a day and 68 for the next 30, and it is sent unrounded (`CardioXP.swift:100,455-465`,
  `ScoringVersion.swift:173-174`). Only time past those 90 minutes, or shared with sleep or another session,
  hides anything. For the Prayer diary, added after this audit was read, the server works the length out
  (`mindfulSitting` in `DiaryOutings.swift`), and writes it down beside any achievement the player unticks.
- **Also kept on the iPhone,** left out of backups: the periods already counted
  (`PrayerAwardPersistence.swift:34-47,175-178`).

### 6. Weight

- **From:** Health, with "Weigh-ins from Health" on, looking back 14 days
  (`BodyMassHealthSyncStore.swift:31,156`), or typed in the app (`PhoneBodyMassScreen.swift:88`). The
  server also has a starting weight in its own settings (`ServerConfiguration.swift:435`).
- **Leaves the phone:** the weight, when, whether from Health or typed, and an id
  (`BodyMassPayloads.swift:15-19`, `WebhookRouter.swift:2632`).
- **Also kept:** the weight in use stays with each scored workout (`ScoringWorkoutProcessor.swift:1049-1054`,
  `Database.swift:1611-1617`). The iPhone keeps the last figures it loaded, in a file left out of backups
  (`PhoneBodyMassStore.swift:63`, `ReadSnapshotCache.swift:36-38`), and the server's seven-day average in its
  workout file, which is left out (`CardioAwardPersistence.swift:214-217`, `CardioAwardStore.swift:737-756`).

## Lifts typed in Ironroad

Added 27 December 2026. Switched off until `IRONROAD_TRAIN_PARTS` names `lift`, and only for the owner's account.

- **From:** the player, who types each set into the app during a workout.
- **Sent when it is finished:** a made-up id, the title, the routine it came from, when it started and ended, and for
  each exercise its name, its Hevy id and every set's kind, weight, repetitions, time and distance
  (`LoggedWorkout.swift`). No notes, heart rate or place.
- **Kept:** the message exactly as it was sent (`logged_workout`, `SQLiteLoggedWorkoutStore.swift`), and the scored
  workout beside Hevy's in the same tables as entry 7. When Hevy sends its own copy of the same workout, the server
  keeps that copy's id and which lift it repeats (`logged_workout_repeat`), and none of what is in it.
- **Who else:** nobody. It is never sent to Hevy.
- **Erased:** deleting the workout in the Log clears both ([deleting one workout](#deleting-one-workout)), and so does
  erasing the account (`AccountTableManifest.swift`).

## Routines made in Ironroad

Added 28 December 2026. Under the same switch as lifts typed in Ironroad.

- **From:** the player, who makes a routine in the app or changes one, their own or a copy of one of Hevy's.
- **Sent as it is changed:** a made-up id, its name, when it was made, which of Hevy's it stands in place of, and for each
  exercise its name, its Hevy id, its rest and every set's kind, weight, repetitions, time and distance
  (`RoutineDocument.swift`). Notes written in Hevy come along with a copy of Hevy's routine.
- **Kept:** the newest copy only (`train_routine`, `SQLiteOwnRoutineStore.swift`). A deleted one stays on the server, so that
  it can be brought back, until the account is erased.
- **Hevy's routines are kept too:** each as it was last read from Hevy, a newer one waiting for the player's answer, the
  folders, and where the player put each routine (`train_library` and the three tables beside it,
  `SQLiteRoutineLibrary.swift`). They are read when the player presses the button for it, and
  once by themselves for a player whose Hevy was never read. They are erased with the account.
- **Who else:** nobody. It is never sent to Hevy, whose own routine stays as it was.

## Deleting one kind of data

Added 28 December 2026 (`pl-data-deletion`).

- **The player does it,** in Settings on an iPhone or iPad: weigh-ins (all, or one that was wrong), Apple Health's
  workouts, mindful minutes, Energy readings, or all that came from Hevy, while Hevy is switched off. The app says
  first what would go and what the XP and levels would become. The server finds that out by deleting it and undoing
  that, and refuses the real deletion if anything has changed since (`SQLitePlayerDataStore.swift`).
- **Deleted:** the sessions, with their exercises, sets, figures, results and notices (`DeletedSessions.swift` lists every
  table, and a test fails when a new one is on no list), and XP is worked out again without them. What they wore out of
  the player's gear goes back with it (`gear_wear`). A session that two apps recorded keeps the other app's half.
- **Kept:** each one's id, end time and kind of exercise, so that it is not counted again (`data_left_out`, and
  `hevy_workout_left_out` without the kind); an entry in
  `workout_log` with the id, the time and the title "Workout"; what it won and what it cost in Energy. Deleting every weigh-in
  leaves one row that says so, and lifts of the body are then counted at 80 kg, or at the server's own `BODY_MASS_KG` for `owner`.
- **Not touched:** what was recorded or made in Ironroad, plans, backups, and files in the webhook archive.
- **Correcting** a weigh-in is deleting the wrong one and recording it again. One wrong workout has [a deletion of its
  own](#deleting-one-workout).
- **Whose a workout is.** The app says with every run, ride or row whether it recorded it or read it in Apple Health
  (`activity_record.recorded_here`), and a track says so too. Ironroad's own never go. Where an older app said neither, one
  that arrived in the last 30 days stays, because its track may still be on its way, and the question says how many those
  are. After 30 days it counts as Apple Health's.
- **Another device's copy** of something deleted is known by its kind and its end time, to within two seconds.

## Deleting one workout

Added 29 December 2026 (`pl-delete-one-workout`). The rule is in [its own page](2026-12-29-deleting-one-workout.md).

- **The player does it,** with Delete in the Log on an iPhone or iPad. The app says first what is lost, which the server
  finds out by deleting it and undoing that (`SQLiteWorkoutDeletion.swift`).
- **Deleted:** its name, times, exercises, sets, figures, results and notices, as above; the track of a run, the lift as it was
  sent, and its outing in the diaries; what it won, and the draws for it.
- **Kept:** its id, end time and what sort it was (`data_left_out`, and `hevy_workout_left_out` without the sort), so that a
  phone, Apple Health or Hevy cannot have it counted again; an entry in `workout_log` with the id, the time and the title
  "Workout"; what it cost in Energy; and, where some of its loot had been used or sold, the price that was taken for it
  (`kinetics_ledger`).
- **Hevy's late copy** of a lift logged in Ironroad and since deleted is known by its end time, to within ten minutes, for
  there are no sets left to compare.
- **Those hidden before:** until this version Delete only hid a workout and kept all of it. Nothing removes those by itself.
  Settings says how many there are, with a button that deletes them.
- **An older app** still calls the old address (`DELETE /workouts/<id>`), which still hides.

## Exercises made in Ironroad

Added 28 December 2026. Under the same switch as lifts typed in Ironroad.

- **From:** the player, who names an exercise that is in no list.
- **Sent when it is made or corrected:** a made-up id, its name in the player's own words, the muscles they chose for it and
  whether it is counted in kilograms and repetitions, repetitions or time (`OwnExercise.swift`).
- **Kept:** the newest copy only, with when it was made and last changed (`own_exercise`, `SQLiteOwnExerciseStore.swift`). A
  removed one stays on the server, because workouts and routines may still name it, until the account is erased. Its name is
  also in each workout and routine it was used in, as every exercise's is.
- **Who else:** nobody. It is never sent to Hevy, and no other player sees it.

## From Hevy

### 7. Workouts

- **From:** the server fetches them from Hevy with one key (`HevyClient.swift:27,190-194`), every five
  minutes (`fly.toml:30`) and when Hevy says one has finished (`WebhookRouter.swift:192`). It only reads. They
  do not pass through the phone.
- **Read:** title, description, times, exercises, notes, sets, weights, repetitions, distances, durations
  and effort (`HevyModels.swift:19-28,65-76,129-137`).
- **Kept, for workouts the game scores:** all of that except the description and the exercise notes
  (`SQLiteWorkoutHistoryStore.swift:506-590`). These are the workouts since the player joined and the latest one
  from the 14 days before (`SQLiteWorkoutImportStore.swift:71-73,87-94,141-146`). The `source_workout_json`
  saved with each result has neither, as it is the app's version of the workout
  (`SQLiteWorkoutCalculationReceipt.swift:86,137`).
- **Kept, for all older workouts,** copied only to count records: the workout's id, when it ended, and its
  exercises, set types, weights and repetitions (`LiftHistoryImport.swift:38-79`, `Database.swift:2053-2104`).
  This is on unless a setting turns it off (`ServerConfiguration.swift:572`).
- **On the iPhone and Watch:** the last list they loaded, titles included
  (`PhoneAdventureLogViewModel.swift:34`, `WatchWorkoutReadModels.swift:115`).
- **A player's own Hevy** (`pl-hevy-per-user`; off until the server has `HEVY_KEY_ENCRYPTION_KEY_BASE64`): the player types
  or pastes their key in the app, which sends it once and keeps no copy. The server seals it for that player alone and
  keeps it beside a fingerprint, the day it was given and the day Hevy last took it (`hevy_connection`,
  `HevyKeyVault.swift`). Everything else in this entry and the next is then read from their account in the same way. It
  also keeps which made-up exercises came from whose Hevy (`hevy_custom_exercise`). The key is in no log, answer, error
  or export. Taking it back, closing the account or erasing it deletes it at once; what was read stays, except in an erase.
- **Changed or deleted in Hevy:** an edit replaces the stored workout, but the figures it was first scored from
  are kept (`SQLiteWorkoutReingestion.swift:60-80`). A deletion takes away the XP and leaves the details
  (`SQLiteWorkoutReingestion.swift:84-115`), except that an older workout's copy goes at a weekly check
  (`LiftHistoryImportService.swift:40,322-331`).
- **Switched off in Settings › Connectors › Hevy:** the server still reads Hevy's list of what has changed, and scores
  none of what finished while it was off. It keeps when Hevy was switched on and off (`hevy_source_change`), and
  the id and end time of each workout left out (`hevy_workout_left_out`), so that it stays out afterwards. Erasing the account
  clears both (`SQLiteWorkoutSourceStore.swift`, `AccountTableManifest.swift`).
- **Who else:** Apple sees titles in notifications (entry 18).
- **Erased:** deleting a workout in the Log takes its details with it ([deleting one workout](#deleting-one-workout)).
- **A message from Hevy that cannot be read** is saved whole in a separate folder, which `account-erase`
  does not reach (`WebhookIngestService.swift:101-128`, `RawBodyArchive.swift:85-111`). These messages say that a
  workout has finished and give its id, not what was in it. The runbook keeps one until 30 days after the
  workout is recovered, and then it is deleted by hand (`production-runbook.md:1261-1265`). A request to erase
  an account overrides that.

### 8. Routines and custom exercises

- **From:** Hevy, for planning: every routine with its folder, sets and notes
  (`HevyRoutines.swift:20-25,61-68`), and the names of custom exercises. They do not come from the phone.
- **Kept:** the routines until the next refresh replaces them (`Database.swift:2382-2389`,
  `SQLiteXPForecastStore.swift:99-108`), and the exercise names (`Database.swift:118-127`).
- **Erased:** `account-erase` leaves a custom exercise that another account's workouts use.

## Made in the app

### 9. Planned sessions

- **Leaves the phone:** which routine or past session, when, the time zone and any changes
  (`XPForecastPayloads.swift:768-772`, `XPForecastRoutes.swift:188,207`).
- **Who else:** Apple sees the session's name in reminders (entry 18).
- **Erased:** also by the player, one plan at a time (`XPForecastRoutes.swift:222`,
  `SQLiteXPForecastStore.swift:83-89`).

### 10. Game choices

- **Leaves the phone:** loot opened, gear worn or thrown away, lamps, mixing, shop, journey, fights, diary
  choices, breaks from decay, and answers to "was this the same workout?" questions
  (`WebhookRouter.swift:744,942,969,993,1224,1285,2087,2143,2291,2339,2423,2478,2500,2567,2690,2711,2874,2942,2986`).
  The Watch sends its own choices straight to the server since 26 December 2026: loot opened, lamps, gear, shakes
  and answers to "Same activity?" (`Apps/watchOS/WatchActions.swift`). An older Watch build still sends lamp and
  found-gear choices through the iPhone.

### 11. What was opened, and when

- **Leaves the phone and the Watch:** that a result, a drop or a diary notice was opened. The server
  records the time (`WebhookRouter.swift:744,922,1696`, `Database.swift:815,1213`,
  `WatchNotificationCoordinator.swift:775-802`).

### 12. Notification choices

- **Leaves the phone:** which kinds are wanted (`WebhookRouter.swift:1780`, `Database.swift:826-840`).

## About the iPhone and Watch

### 13. Notification ids

- **Leaves the phone and the Watch:** the address Apple gives the device for notifications (its push
  token), a random id for the installed app, which device it is and the app's version
  (`WebhookRouter.swift:1827`, `Database.swift:850-874`).
- **Who else:** Apple, which gets its token back with each notification (`APNsPushProvider.swift:250`).
- **Erased:** switching notifications off only marks the row as off; the token stays in it
  (`WebhookRouter.swift:1898`, `SQLiteDevicePushRegistrationStore.swift:145`).

### 14. Time zone

- **Leaves the phone and the Watch:** its name, such as Europe/London, so that alerts keep quiet at night
  (`WebhookRouter.swift:1971`, `Database.swift:1952-1957`). It also goes with Energy readings and plans
  (`RecoveryEnergySnapshot.swift:37`, `XPForecastPayloads.swift:772`).

### 15. Server address and keys

- **From:** a setup code, typed or pasted from the clipboard (`SettingsScreen.swift:321`).
- **Kept:** in the Keychain. The Watch gets every key but the one that changes everything in the game
  (`ConnectionSettings.swift:472-474,1589-1609`), and since 26 December 2026 a narrow key of its own for a short
  list of game actions (`WatchGrant.swift`). The server keeps only that key's fingerprint. The Watch face gets the read key and the few results it
  shows (`WatchComplicationData.swift:88-107`). The iPhone widget gets only levels and a picture choice
  (`SkillsWidgetData.swift:19-49`). The notification extensions get no keys, only the notice they draw
  (`LevelUpNotificationContentController.swift:30-38`). A level-up notice also lists the workout's other
  level-ups, so that the extension can show one whose own push went missing. It keeps on the phone which
  notices it has shown and when (`LevelUpNotificationService.swift:230-238`), and sends nothing.
- The keys are not personal, but the read key opens the whole record, and one set serves everyone today
  (`AppAuthenticator.swift:7-12`).

### 16. Internet address

- No server code reads or logs one. Fly.io's network does see it: Fly says the traffic samples it takes for
  fixing faults include the address, and are kept for up to 60 days in the United States.
- It is left out of the App Store Connect answers. Apple wants an address declared when the developer, or a
  company whose code is in the app, keeps it. Ironroad's server does not, and Fly.io has no code in the app.
  This is a judgement call.

## Worked out by the server

### 17. The game record

- XP, levels, Power, items, fights and the evidence behind each result. `AccountTableManifest.swift`, new
  with `account-erase`, lists every table that belongs to an account.
- **What the traveller wears** is kept with its history: from migration v83 on, every change, with its date
  and time (`worn_gear_record`, `SQLiteWornGearRecord.swift`). From migration v116 on, so is which session or fight wore
  each piece, and when it was repaired (`gear_wear`, `SQLiteGearWear.swift`).
- **What each player costs to host,** from the release that carries migration v91 on: for each day, how many
  requests they made, how many jobs the server did for them, the processor time both took and how much was sent
  (`account_usage_day`, `SQLiteUsageStore.swift`). It shows which days somebody used Ironroad, and not what they
  did. Kept until the account is erased. The export has it. Product Interaction, which both apps already declare,
  covers it.

### 18. Notifications

- **Sent to Apple:** the words, with ids and a token (`APNsPushProvider.swift:40-92`). They can name a
  workout, its XP, skills and levels (`WorkoutOutcomeContent.swift:223-242,268,294,348`), a planned session
  (`XPForecastNudges.swift:116-118,163`), fading skills (`DecayDigest.swift:243-259`), found gear
  (`SQLiteEquipmentDiscoveryPush.swift:71`), finished diaries (`SQLiteDiaryTierPush.swift:252-264`) and
  visitors (`RandomEventPayloads.swift:120`). At night a silent one carries ids and no words
  (`APNsPushProvider.swift:205-216`).
- **Kept:** Apple may hold one it cannot deliver for up to 24 hours (`APNsPushProvider.swift:106`). The
  server keeps a record of each (`Database.swift:886-939`). The iPhone keeps a history, in files left out
  of backups (`PhoneNotificationArchive.swift:11-22`).

### 19. Logs

- **Written by the server:** account, workout, notification and installation ids; total XP; pets, items, gear
  and clue scrolls won, with their chance and roll; Energy bands, and the skills an Energy check protected; the
  names of exercises that could not be scored; and a time zone name the server cannot read
  (`ScoringWorkoutProcessor.swift:780-784,971-1021`, `SQLiteStores.swift:1035-1051`,
  `SQLiteRecoveryEnergyCheck.swift:244-249`, `PushDeliveryService.swift:248-272`,
  `WebhookRouter.swift:1890-1892`, `PushNotifications.swift:544-547`). A recorded workout's Health id
  appears if the phone and server score it differently (`SQLiteHealthActivityStore.swift:122-126`).
- **Written when an app comes to the front (since Server v40, 25 December 2026):** its installation id, whether it is an
  iPhone's or a Watch's, and whether the server has its notifications as on or off, with the reason for off. An
  app that registers adds its version (`WebhookRouter.swift:1714-1723,1775-1781`). So the log shows when the
  apps were opened.
- **Not written:** weight, sleep, heart rate, keys or push tokens. What Hevy says in an error is not written either,
  only what kind it was and how long.
- **On the iPhone and Watch:** nothing about a person. The apps' only two log lines are an error about
  picture files, in test builds, and a review screen (`BakeStore.swift:188`, `ItemMixingReview.swift:16`).

## TestFlight

### 20. What Apple shows the owner about testers

- **From:** Apple, not from Ironroad's code: a tester's name and email address as invited, app version,
  device, iOS version, number of sessions and crashes. Feedback adds screenshots, comments and details such
  as battery level, carrier and time zone.
- **Kept:** in App Store Connect. **Erased:** by hand. The owner removes the tester there and deletes any
  saved copies.

## Sleep, checked

The app says "raw samples stay on-device" (`RecoveryEnergyPresentation.swift:25`). They do.

- Samples are saved in one field of one iPhone file (`RecoveryEnergyPersistence.swift:20`). The same file also
  keeps, for each night that counted, the time asleep, when the sleep ended and any deep-sleep minutes that
  earned a bonus. Turning the switch off deletes the samples but not these (entry 4).
- Three things built from that file go to the server: the Energy reading, the balance before a workout and
  today's Energy band (entry 4). None holds a sample, length, stage, source or Health bookmark.
- The reading's two dates are when it was taken and when Energy or its current rules began, not when anybody
  slept (`RecoveryEnergyPersistence.swift:285-297`, `RecoveryEnergyRulesSchedule.swift:122-125`).
- The server refuses a reading with any other field (`WebhookRouter.swift:1487-1500`).
- The Watch's copy loses the length, stage and detail when it is made and again when it is read
  (`RecoveryEnergyDeviceSnapshot.swift:72-95,168-195`).

Two things can still be guessed. A run of balances shows roughly how much a night restored, and so roughly how
long it was: eight hours give 24 points, and nothing else about a night can add more than 7
(`RecoveryEnergy.swift:706-765`). The policy tells players so. The Watch's list shows when sleep ended, but it
stays on the player's own devices.

## What an iPhone backup can hold

`BackupListTests` names every place the apps write to, in a backup or not, and why. A new file or setting fails it until
somebody has said which it is. An iPhone's backup has its Watch in it too.

- **Left out** (`isExcludedFromBackup`, which Apple calls guidance to the system and not a guarantee): everything that
  came from Apple Health or says something of the player's body. The files for workouts, routes, Energy and sleep,
  weigh-in sync, mindful minutes, diaries, outings and visitors always were. Since 29 December 2026
  (`sh-health-not-in-backup`, `OutOfBackups`) so are the saved copies of server answers, weights not yet sent, notification
  history, past runs with their tracks, what a gym machine sent and the widget's picture. Three things left the
  settings, which no app can keep out of a backup, for a file that is left out (`BodyFigures`): the last 20 Energy
  changes, the highest and resting heart rate, and how far each gym machine had counted. What older builds left is
  marked or moved at the next launch, and goes with the next backup.
- **In it:** opened results, by id (`PhoneOutcomeReceiptPersistence`), a mix, a lamp and a purchase that nobody has
  answered (`ItemMixIntentStorage`, `PhoneLampSpendBook`, `PhoneShopStore`), the game's maps (`RegionDocumentFiles`), and
  the settings: switches, how pages are shown, how the next workout is set up, pets, levels and the road.
- **In it on purpose:** a copy of each finished workout that has not been sent (`LiveWorkoutFiles`, `Train/ToSend`), so that a
  new iPhone can send it: its sets, times, distance, pace and watts, with no heart rate, no route and no weight. It
  goes once the server has the workout, and its track if it is a run.
- **What a new iPhone is without:** the workout in hand, a run that had not been given to Apple Health yet, a route that
  Health did not take, a weight typed with no signal, and read notices. The rest is asked of the server or of Health.
- **Not known:** where iOS keeps the last message between an iPhone and its Watch, which carries the Energy changes and
  the heart rates.

## Who receives it

| Who | What | Where |
|---|---|---|
| Fly.io | Everything on the server, as its host | Server in London. Daily copies, logs and traffic samples in the United States. |
| Apple | Notification words and tokens, TestFlight testers' details, and players' own device backups | Mostly the United States |
| Hevy | Requests made with its own key. Nothing from Ironroad. | Spain |
| Anthropic (Claude) | Some of the owner's own records, shown to it while it worked on Ironroad. Never a friend's (D9). | The United States |
| GitHub | In the private repository, the owner's own captured workouts (`qa/fixtures/README.md:9-14`) and pages that quote their weight or results. No friend's data. | The United States |

Nobody else. The server calls only Hevy and Apple. If the owner sets `HEALTH_HEARTBEAT_URL`, it also calls an
outside service every five minutes to show that it is running. That call is one request with no body, key or
account in it, and says nothing about a player. Code that would copy workouts to the test server exists
but is not connected (`WebhookIngestService.swift:71`, `ServerComposition.swift:297-305`). The apps talk
only to the server they are pointed at, which can be the test server, and to the player's own other devices. They include only Ironroad's own code
and Apple's (`project.yml:56-61,136-139,165-168,197-200,268-275,331-335`).

**About Claude.** *Overruled by Ollie on 29 December 2026: assistants may run release rehearsals on a copy of the live
database, friends' records included.* From 22 December 2026 decision D9 kept friends' records, and copies of the live database once a
friend is on it, away from AI assistants. The October release records describe an
assistant working beside a fetched copy of the live database
(`2026-10-12-exercise-attribution-release.md:15,20,25`). So far that is the owner's own data. OpenAI's Codex
has worked in this repository too; no record shows it reading live data.

## What signing in will add (partly built)

From [the design](../superpowers/specs/2026-12-22-sign-in-design.md). Nobody can sign in yet, so only the first
item here is collected.

- **On the server already,** from the release that carries steps 3 and 4 of the design: an account for the owner,
  with the date it was made, a one-way fingerprint of the read key, and when a shared key was last used. That
  last date is written down once a day at most (`SQLiteAccountStore.swift`, `SQLiteSignInStore.swift`). Product
  Interaction, which both apps already declare, covers it.
- **On the server once people sign in:** Apple's identifier for the person, a label the owner types, dates, and
  one-way fingerprints of the keys (lines 70-73). The dates are when the account was made, linked to Apple, closed
  and marked for erasing, and when each sign-in began, was last used and ended, with why it ended. People waiting
  to be let in are forgotten after 14 days (line 354). Ended sign-ins stay, as dates (line 359).
- **On the iPhone, iPad or Watch that signed in:** Apple's identifier for the person and a tag for the account (lines 596-601).
- **The name a player goes by,** if they give one: up to 40 letters and no @, with when it was last changed (`player_name`,
  `SQLiteFriendStore.swift`). The player types it, or accepts the owner's label as a suggestion shown to them alone. See
  [what other players see](#what-other-players-see).
- **Never kept:** a name from Apple, an email or internet address, or the signed note Apple gives the phone (lines
  266-277). The app does not ask Apple for a name or email.
- **In the logs:** the account id and whether each attempt worked (lines 271-277, `SignInRoutes.swift`).
- **To Apple:** a request to end the link when an account is deleted. It carries a one-use code that Apple gave the
  phone a moment before, which the server neither keeps nor logs (`AppleRemoval.swift`).
- **Deleted by the player** in Settings, Connection, once they have signed in with Apple again
  (`AccountDeletion.swift`). The iPhone or iPad that asked and its Watch clear themselves; another iPhone or iPad
  keeps its own copy until the app is deleted there, and the app says so.

Each friend's own Hevy key on the server (`pl-hevy-per-user`) is built and waits for its secret (entry 7).

## What other players see

[The Friends decision](2026-12-28-friends-everybody.md) was updated on 1 January 2027.

- **Who sees whom** — every open account sees all other open accounts. `SQLiteFriendStore.everybody(in:)` selects them.
- **What appears** — `GET /friends` returns each player's chosen name, total level, fifteen skill levels and
  currently equipped slot and catalogue identifiers. The avatar uses the skill levels. No account id, date,
  XP, progress, workout, weight, place or unequipped item is shared.
- **Existing accounts** follow the same rule. The old `friend_outfit` preference no longer controls visibility.
  It remains covered by account export and erasure. The write route and the sharing switch have been removed.
  `FriendRoutesTests` and `TwoPlayersEveryRouteTests` check the exact fields and their owners.
- **The rival** is private. The server keeps settings and simulated training in `rival_profile`, plus
  meeting reservations in `rival_meeting`. The rowing pilot links a recorder ID and an earlier activity to the
  opponent’s pace, the race result and any returned wager copy in `row_rival_outcome`. A receipt read is
  scoped to the caller and recorder ID. Training credits are stored per event in `rook_training`.
  The offer, decision, workout link, stakes and settlement belong to `rook_wager`.
  The private scorebook keeps confirmed scores, the workout key, result, date, target and bonus decision in
  `rook_result`. A settled result survives a single session deletion to prevent duplicate rewards. The three
  permanent visitor items use the existing `random_event_reward` ledger. Only the player can read the book.
  All six rival tables belong to the account erasure manifest.
  None of them is read by `GET /friends`.
- **Without a name** a player shows as "New player". The owner's label is sent to nobody but the player it is about.
- **On the iPhone and iPad:** levels and worn items are kept only while the app is open. The names are written down in the order they
  stood in when the player last opened the list, so that it can say who has passed them (`FriendsStore.shows`). They are kept
  under the player's own account and cleared with it. The Watch does not ask for any of it.
- **In the logs:** neither a name nor who was listed.
- **When it ends:** a closed account is left out of the next read. Erasure removes its name, any legacy sharing preference and its rival.
- **Privacy manifest:** the iPhone app now declares Name. Apple counts a screen name as a User ID, which was declared
  already, but many will type the name they really go by.

## Privacy manifests

Every key, value and reason code below was checked on 22 December 2026 against Apple's lists of allowed
values. The first three files pass. The fourth is a copy of the third.

| File | Change | Reason |
|---|---|---|
| `Apps/iOS/PrivacyInfo.xcprivacy` | Added System Boot Time, `35F9.1` | Holding a lamp and hiding a visitor whose time is up both measure time passed with `systemUptime` (`PhoneLampRitualDrawer.swift:24,37,48`, `PhoneRandomEventStore.swift:187,271,331`). None of it leaves the phone. Apple has required this since 1 May 2024. |
| | Added Device ID | Push token and random installation id (entry 13), and the Energy ledger's own id (`RecoveryEnergySnapshot.swift:25`) |
| | Added Product Interaction | The server records when a result was opened (entry 11) |
| | Added Other Data Types | Time zone (entry 14) and app version (entry 13) |
| | Added Name on 29 December 2026 | [The name other players see](#what-other-players-see), which is often a real one |
| | Kept Health, Fitness, Gameplay Content, User Defaults `CA92.1` and "no tracking" | Still right: entries 1 to 6, 9 and 10 |
| `Apps/watchOS/PrivacyInfo.xcprivacy` | The list was empty. Added Device ID, Product Interaction, Other Data Types and Gameplay Content | The Watch registers itself, reports its time zone and says what was opened. Its lamp and found-gear choices reach the server through the iPhone. |
| | Added Fitness and Health on 26 December 2026 | The Watch now sends the outings it finds in Apple Health (entry 1), and its game choices by itself |
| | Added System Boot Time, `35F9.1` | Holding a lamp (`WatchLampRitualScreen.swift:194-212`) |
| | Kept User Defaults `CA92.1` and "no tracking" | Still right |
| `Apps/WatchComplications/PrivacyInfo.xcprivacy` | New: User Defaults `CA92.1`, nothing collected | Apple wants the file in each bundle whose code uses the API. This extension compiles `AppSoundPreference.swift:38-44`. It only asks the server for numbers to show. |
| `Apps/NotificationService/PrivacyInfo.xcprivacy` | New: User Defaults `CA92.1`, nothing collected | The extension keeps a list of the level-up notices it has shown (`LevelUpNotificationService.swift:230-238`). |
| `Apps/SkillsWidgets/PrivacyInfo.xcprivacy` | New: User Defaults `CA92.1`, nothing collected | It links the shared package, two of whose types keep a setting (below). |
| `Apps/NotificationContent/PrivacyInfo.xcprivacy` | New: User Defaults `CA92.1`, nothing collected | The same. |

Every collected type is marked linked to the person, not used for tracking, and for app functionality
only. The Watch had no Health or Fitness entry while it only showed results the server worked out; it has both
since 26 December 2026.

**Judgement calls.** Apple has no type for a time zone; Coarse Location was the other choice, and no
location is collected: a run's stays on the device. User ID is left out until sign-in exists. Add it in the first build that contains
the sign-in button, even if the server's switch is still off, because that switch needs no new build.

**Checked on a Mac** (23 December 2026):

- `scripts/regenerate-project.sh --check` passes at `fd9a3b75`: the project holds the new files.
- The files inside the archive of TestFlight build 3607 say what the table says. They were read from the archive
  itself, in place of Xcode's Generate Privacy Report.
- **The widget and the notification content extension needed a file too, and have had one since build 3608.** Their
  simulator programs hold no `NSUserDefaults`, but a Release build links all of `IronroadCore` into them, and two of
  its types keep a setting (`ScreenReaderPointer`, `XPForecastFolderFolding`): `nm -u` finds `NSUserDefaults` in both
  programs of build 3607's archive. TestFlight does not object. It took builds 3598 to 3604 in October, when both
  types were there and none of the four extensions had a file. An App Store review may object, so the card
  `pl-privacy-extension-files` added both files and widened the test below to the linked package. Build 3608's
  archive holds all six files.

`PrivacyManifestScanTests` fails when an app or extension, or the shared package it links, starts to use one of
Apple's five kinds of listed interface without giving a reason. It looks for the names Swift code would use, not for the C calls
`stat`, `fstat` and `lstat`.

No warning from Apple about this is recorded in the repository. One would be an email mentioning
`ITMS-91053`.

## App Store Connect answers

App Privacy, for the one app record that covers the iPhone and the Watch. Answer "Yes, we collect data".

| Data type | Why |
|---|---|
| Health & Fitness: **Health** | Weight, Energy that sleep changes, heart-rate scores, mindful XP |
| Health & Fitness: **Fitness** | Recorded workouts and planned sessions |
| User Content: **Gameplay Content** | Game choices and progress |
| Contact Info: **Name** | The name other players see, which the player chooses |
| Identifiers: **Device ID** | Push token, installation id, Energy ledger id |
| Usage Data: **Product Interaction** | When a result was opened |
| Other Data: **Other Data Types** | Time zone and app version |

For each: used for **App Functionality** only, **linked** to the person's identity, **not** used for
tracking. Leave every other type out: no other contact details, location, contacts, search history, purchases or
diagnostics are collected. The internet address is left out too, for the reason in entry 16. TestFlight's own
details are Apple's, not Ironroad's. The privacy policy address is required; the privacy choices address is
optional. Add **User ID** with sign-in.

Apple says these answers are needed to submit an app or an update to the App Store. Nothing was found that
asks for them for TestFlight alone.

## What only the owner can do

1. *Done, 27 December 2026: Ollie gave both.* **Fill in the two blanks** in the policy: a name and a contact address. TestFlight also shows testers a
   feedback email address, which can be the same one.
2. *Overruled in part, 29 December 2026: Ollie lets assistants run release rehearsals on a copy of the live database. What
   the last sentence lists is not done.* **Run exports and erases yourself once a friend has joined,** and keep AI assistants away from friends'
   records and copies of the live database. Claude settled this for you (D9, changed on 22 December), and you can
   overrule it. The reason: Apple says Health information may not go to another company, even with permission,
   unless that company also gives the person a health or fitness service. The policy already says assistants are
   not given players' records. To let one see them, the policy must name it and say it is never shown anything
   from Apple Health, each friend must agree to it separately (5.1.2(i)), and you need a Claude plan that comes
   with Anthropic's data processing agreement: Team, Enterprise or an API account.
3. *Done, 2 January 2027, on Ollie's word: it stands beside the roadmap, made by `tools/roadmap/build_privacy_page.py`.* **Host the page.** GitHub Pages costs nothing and already serves the roadmap, from a small public
   repository because the main one is private. Use a second small public repository. The roadmap's own would
   also work, but anyone who shortened the address would find the roadmap. Then put the address in App Store
   Connect, in TestFlight's test information and in `project.yml` at `IronroadPrivacyPolicy`, from where the
   app's own Privacy page takes its link.
4. **Check the ICO fee before the first friend joins.** Probably nothing is due while this is a hobby. The
   ICO exempts purely personal or household use with no link to a business, and names information held for a
   hobby as an example. Friends' health data on a server goes further than its examples, so take its
   [self-assessment](https://ico.org.uk/for-organisations/data-protection-fee/data-protection-fee-self-assessment/)
   or ring 0303 123 1113. If a fee is due it is the lowest, £52 a year or £47 by direct debit: the rate in
   force since 17 February 2025, looked up on 22 December 2026 ([how](#not-confirmed)). Payers' names and
   addresses go on a public register, and a PO box will do. Act as if the rest of the law applies either way.
5. **Accept Fly.io's data processing agreement** in its dashboard's Trust Center, if that is not done. It is
   free, counts once you sign it, and somebody with no company signs in their own name. The law wants such a
   contract with a company that holds other people's data for you. Apple also makes the policy promise that
   each company protects the data as well as the policy says (5.1.1(i)), and only a contract makes that true.
6. **Get each friend's written yes before they join, and keep it.** The ICO wants a separate choice for each
   separate use wherever possible, and nothing chosen in advance. For example:

   > I have read Ironroad's privacy policy dated [date]. I agree to my information being used to run the game
   > for me, and shared with the companies the policy names. I can say no to any of the last four and still
   > play, and I can change my mind about any of this at any time.
   >
   > - My workouts and routines from Hevy, the weight I type in, my Energy level and what I do in the game:
   >   yes / no
   > - Recorded workouts from Apple Health, with a score worked out from my heart rate: yes / no
   > - Sleep recovery: yes / no
   > - Mindful minutes: yes / no
   > - Weigh-ins from Apple Health: yes / no

7. **Confirm the promises no decision covers yet:** players are 18 or over; everyone is told before the
   policy changes; everything is deleted if Ironroad closes; and each written yes, with the messages about it, is
   kept for a year after the record is deleted, a length proposed here. Take health details, such as a weight,
   out of any message you keep, because "legitimate interest" alone does not cover those. The policy also says
   information is used only to run and fix the game. So do not run `scripts/analyst_export.py`, which copies one
   account's training data out for analysis, on a friend's account, or change the policy first.
8. **Make two promises real before anyone joins.** Release the export and erase commands and try them on real
   data. Then release the way to correct or delete [one kind of information](#deleting-one-kind-of-data), which is
   built.
9. **Prepare for Apple's TestFlight review.** Friends need a build that is not internal-only, which
   `make update-for-friends` makes. Apple asks for a description, a feedback email, a contact name, email and phone
   number, notes, and a way in for the reviewer. The words are ready in
   [A friend comes in](../operations/a-friend-comes-in.md#apples-review), with the script that makes the way in. The
   first build of a version gets a full review, and builds last 90 days.
10. **Ask Apple three things before friends' Hevy keys are built:** whether Hevy counts as a social network,
    whose keys may not be kept off the phone (5.1.1(v)); whether TestFlight is allowed with no App Store plan
    (2.2); and whether an app with health data must come from a company, not a person (5.1.1(ix)).

## Faults found, for other work

Swift, `project.yml` and the app spec were out of bounds for the audit, so these were only reported. Numbers 1, 2,
3 and 13 were put right the same day.

1. *Fixed; builds after 3606 show it.* **Two lines in the app were not true.** The Log said a mindful session's
   details "stayed on the phone", and a mobility session's too, though the app never sends that kind of award.
   The mindful session's own page said "These details stay on this device" under its Health id, start, end and
   length. The id and the end are sent, and the XP gives away the other two (entry 5). Only the app and device
   that recorded it stay. Both pages now say what the server is sent, and
   `testHealthAwardPagesSayWhatTheServerIsSent` holds them to it. A third line, "Only the finished XP reaches
   your server" (`CardioAwardPersistence.swift`), was corrected as well.
2. *Fixed.* **`ironroad-app-spec.md:886`** said "Health data never leaves the phone". It does.
3. *Fixed; builds after 3606 show it.* **The Health permission text was incomplete** (`project.yml:96`). It named workouts, sleep, mindful minutes
   and weight, but not heart rate, resting heart rate, active energy, cycling power or date of birth. Apple
   wants a full description.
4. *Fixed but for the address, 29 December 2026.* **The app had no link to a privacy policy.** Apple requires one in
   the app as well as in App Store Connect (5.1.1(i)). The app now says all of it in short lines on a page of its own,
   in Settings and before Sign in with Apple (`PrivacyCopy.swift`). `PrivacyPageTests` names every table that holds something of a
   player's, with the line that covers it. That page ends with a link to the whole policy, on iPhone and iPad and in the
   welcome, once the policy's address is in `project.yml`. Until then no link is drawn (`PrivacyCopy.policy`).
5. **One set of keys opens everything**, so nobody else can join until sign-in is built.
6. *Fixed, 29 December 2026 (`sh-health-not-in-backup`), and not released yet.* **Weight and workout history could
   reach iCloud** in a device backup. Apple's guideline 5.1.3(ii) says apps may not store personal health information
   there. The heart rates for the zones were in the settings too, which this audit had missed. See
   [what a backup can hold](#what-an-iphone-backup-can-hold).
7. **A damaged Energy file is set aside and never deleted** (`RecoveryEnergyPersistence.swift:178-187`).
   Any sleep samples in it survive turning Sleep recovery off.
8. *Fixed (`pl-delete-one-workout`), and not released yet; see [deleting one workout](#deleting-one-workout).* **Removing a
   workout only hid it** on the server (entry 7). Deleting all that
   came from Hevy or Apple Health clears the hidden ones too.
9. *Fixed (`pl-hevy-per-user`).* **Hevy's error replies went into the logs and the database** as they came, up to
   1,024 characters. Now only the kind of error and how long the reply was (`HevyError.swift`).
10. **The unconnected link to the test server** would send workout descriptions and notes, which the live
    server itself does not keep (`DevServerClient.swift:92-99`). Trim it before connecting it.
11. **One committed test workout names real people** in its file name and title. Take it out before anyone
    else is given the repository.
12. *Fixed (`pl-data-deletion`); see [deleting one kind of data](#deleting-one-kind-of-data).* **Nothing corrected or erased one
    kind of data.** `account-erase` takes a whole account. The server's only
    delete routes hide a workout, stop one device's notifications and remove a planned session
    (`WebhookRouter.swift:388,1898`, `XPForecastRoutes.swift:222`). It refuses a changed weigh-in
    (`SQLiteBodyMassStore.swift:89-95`), and nothing already counted is taken back when it is deleted in Health.
    So a wrong weigh-in cannot be put right, and somebody who says no to weigh-ins alone cannot have only their
    weight removed. UK law gives people both rights (UK GDPR Articles 16 and 17), and the policy says they can
    ask. Taking a Hevy key back deletes the key and leaves what was read (entry 7).
13. *Fixed (D32).* **The planned welcome turned all four Health switches on.** Its design said "Four switches, all on"
    (`2026-10-04-welcome-frames-design.md:64`), and the code waiting for it chose them all
    (`FirstRunHealthChoice.swift:14-17`). No screen uses that code yet. It would have made the policy's "all off to
    begin with" untrue, and the ICO does not count a choice made in advance as consent.

## Not confirmed

- **What the ICO, Fly.io and Hevy say, and the wording of the law.** The companies' and the ICO's pages were
  read through a search tool's copies on 22 December 2026, because this session's network blocks the sites of
  the ICO, Fly.io and legislation.gov.uk. The copies carry no reliable date, and one ICO page says its fee
  guidance is under review after the Data (Use and Access) Act. Open the ICO's fee page before relying on
  item 4.
- **Whether Apple's rule on sharing Health information covers a hosting company.** This audit takes it that
  keeping data on a rented server is not sharing it, and that showing it to an assistant is. Apple's pages were
  not found to say.
- **The live server:** its release, settings, the 14-day copy setting and what it holds.
- **What a deleted app leaves in the Keychain.** The account guide says entries can remain; Apple's own
  documentation was not found to say either way.
- **Whether iOS keeps server answers in its web cache.** The apps ask for fresh ones. From the release
  that carries steps 1 and 2 of the sign-in design, the server also marks every player's answer, the health
  report and the operator's summary not to be stored (`PlayerRoutes.swift`). Nobody has checked on a phone
  what earlier answers left behind.
- **Which Claude account handled the owner's live data, and its settings.** They decide how long Anthropic keeps it, and
  whether its data processing agreement applied.
- **The built apps.** Nothing here was compiled, archived or installed.
- **Whether the Watch's readings stay in Apple Health** when it has only helped with a workout on the iPhone or iPad. Ironroad
  throws that session away, but the Watch may keep what it measured, as it does all day.

## Sources

Read directly on 22 December 2026:

- Apple: [privacy manifest files](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files),
  [allowed data types](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacycollecteddatatypes/nsprivacycollecteddatatype),
  [required-reason APIs](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype)
  and [reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons),
  [invalid manifests](https://developer.apple.com/documentation/technotes/tn3181-debugging-invalid-privacy-manifest),
  [App Privacy answers](https://developer.apple.com/app-store/app-privacy-details/),
  [Health data rules](https://developer.apple.com/documentation/healthkit/protecting-user-privacy),
  [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) (last updated 16 October 2026),
  [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/).
- Anthropic: [which terms cover which plans](https://www.anthropic.com/legal),
  [data processing agreement](https://www.anthropic.com/legal/data-processing-addendum),
  [privacy policy](https://www.anthropic.com/legal/privacy) (in force from 10 December 2026) and
  [its role on business plans](https://support.claude.com/en/articles/9267385-does-anthropic-act-as-a-data-processor-or-controller).

Read through a search tool's copies on 22 December 2026:

- ICO: [the fee](https://ico.org.uk/for-organisations/data-protection-fee/data-protection-fee/),
  [who is exempt](https://ico.org.uk/for-organisations/data-protection-fee/data-protection-fee/exemptions/),
  [making a complaint](https://ico.org.uk/make-a-complaint/). The rates are in
  [SI 2025/63](https://www.legislation.gov.uk/uksi/2025/63).
- ICO, for the policy's wording:
  [valid consent](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/lawful-basis/consent/what-is-valid-consent/),
  [keeping a record of it](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/lawful-basis/consent/how-should-we-obtain-record-and-manage-consent/),
  [the right to object](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/individual-rights/individual-rights/right-to-object/)
  and [what a policy must say](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/individual-rights/the-right-to-be-informed/what-privacy-information-should-we-provide/).
- The regulator's name: on 30 September 2026 the Information Commission replaced the Information Commissioner,
  and its office became the Information Commission's Office
  ([ICO](https://ico.org.uk/about-the-ico/media-centre/news-and-blogs/2026/09/ico-welcomes-transition-to-new-information-commission-and-marks-new-chapter-with-manchester-head-office-opening/),
  [GOV.UK](https://www.gov.uk/government/news/information-commission-succeeds-the-ico-as-uks-data-protection-regulator)).
- Fly.io: [security questionnaire](https://fly.io/legal/security-questionnaire/),
  [sub-processors](https://fly.io/legal/sub-processors/),
  [transfers](https://fly.io/legal/data-privacy-framework/). Hevy's privacy policy.
