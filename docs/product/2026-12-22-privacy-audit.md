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

- Ironroad reads Apple Health through four switches that start off. It never writes to it.
- **Raw sleep samples do stay on the iPhone:** [how that was checked](#sleep-checked). So do heart-rate
  readings and date of birth. Scores worked out from them do not.
- A summary of each recorded workout, weigh-ins, an Energy balance and game choices go to the server.
- The apps contain no adverts, analytics, tracking or other companies' code.
- Four companies handle some of the data: Fly.io, Apple, Hevy and Anthropic (Claude). A fifth, GitHub,
  holds some of the owner's own workouts and results in the private repository.
- The server keeps everything until somebody erases it. It is in London, but its daily copies and its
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
| Files on the iPhone and Watch | The apps' private folders, locked until the first unlock after a restart | Until the app is deleted. Changing the server connection leaves the old ones. |
| Settings on the iPhone and Watch | The apps' saved settings (`UserDefaults`) | Until the app is deleted |
| Keychain on the iPhone and Watch | Server address, keys and notification ids. For the Watch face, also levels and the last readings. On that device only (`ConnectionSettings.swift:1810`, `NotificationInstallation.swift:67`, `WatchComplicationStore.swift:34-37`). | May outlast the app ([not confirmed](#not-confirmed)) |

**Unless an entry below says otherwise,** what reaches the server stays there until erased, Fly.io is the
only other company that holds it, and `account-erase` removes it.

`account-erase` deletes every row of one account at once, and `account-export` copies them to a file. Both are
written, with a guide in `docs/operations/account-data.md`, but not yet merged to `master`, deployed or tried
on real data. Neither reaches the copies and logs above, files on an operator's computer or the test servers.
The guide says what to do about each.

## From Apple Health

Every request is read-only (`toShare: []`: `HealthKitWorkoutClient.swift:119`,
`HealthKitSleepClient.swift:48`, `HealthKitMindfulClient.swift:68`, `HealthKitBodyMassClient.swift:79`).
Each switch starts off (`CardioAwardPersistence.swift:252`, `RecoveryEnergyPersistence.swift:68`,
`PrayerAwardPersistence.swift:60`, `BodyMassHealthSyncPersistence.swift:90`). Turning one off stops both
the reading and the sending (`CardioAwardStore.swift:382`, `PhoneDiaryStore.swift:364`,
`RecoveryEnergyStore.swift:642`, `PrayerAwardStore.swift:203`, `BodyMassHealthSyncStore.swift:204`). What
was already counted stays.

### 1. Recorded workouts

- **From:** Health, with "Recorded workouts" on: kind, start, end, active time, distance, energy burned,
  average cycling power and whether it was indoors (`HealthKitWorkoutClient.swift:418-446`), and the climb
  (`HealthKitDiaryOutingClient.swift:127-136`). Turning it on looks back 14 days
  (`CardioAwardStore.swift:49,256`).
- **Leaves the phone, to be scored:** the workout's Health id, kind, start, end, active time, distance,
  average power, how it was scored and, if by heart rate, the score (`HealthActivities.swift:17-29,107-110`,
  `WebhookRouter.swift:2820`). Energy burned stays.
- **Leaves the phone, for the diaries:** the Health id, kind, start, end, length, distance and climb of
  runs, walks, hikes, swims, rowing, paddling, yoga, pilates, stretching and mind-and-body sessions
  (`HealthKitDiaryOutingClient.swift:37-64`, `WebhookRouter.swift:889`). These go back to the first
  workout the server holds, or 30 days if it holds none (`SQLiteDiaryStore.swift:514-520`,
  `PhoneDiaryStore.swift:368`).
- **Leaves the phone, for a visitor's request:** the start, end and XP id of the workout that met it, and
  whether the switch is on (`RandomEventPayloads.swift:133-138`, `WebhookRouter.swift:797,815`).
- **Also kept on the iPhone,** left out of backups: each workout's kind, times and score
  (`CardioAwardPersistence.swift:95-129`) and the ids of up to 2,000 outings already sent
  (`PhoneDiaryOutingLedger.swift:12-15`).
- No route, map or location: nothing in the source asks for one.

### 2. Heart rate

- **From:** Health, with the same switch: readings inside one recorded workout
  (`HealthKitWorkoutClient.swift:465-500`), the highest rate held in up to 400 workouts of the past year
  (`HealthKitWorkoutClient.swift:260-321`) and the median resting rate of the last 14 days
  (`HealthKitWorkoutClient.swift:329-361`, `CardioAwardStore.swift:53`). Or typed into Settings
  (`SettingsScreen.swift:868,894`).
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

- **From:** Health, with "Sleep recovery" on: each sample's times, stage and source
  (`HealthKitSleepClient.swift:98-148`, `SleepRecovery.swift:40-49`).
- **Leaves the phone:** no sample. The server gets the Energy balance, which sleep raises, and whether
  nights are measured or assumed (`RecoveryEnergySnapshot.swift:21-45`, `WebhookRouter.swift:1474`). It gets
  the balance before each workout too (`RecoveryEnergyXP.swift:332-345`, `WebhookRouter.swift:1534`). Requests
  for a forecast carry today's Energy band, which it uses for that answer and does not keep
  (`SkillsAPIClient.swift:505-515`).
- **Goes to the Watch:** the last 20 Energy changes, which for sleep means when it ended and the points it
  gave (`RecoveryEnergyDeviceSnapshot.swift:28,168-195`).
- **Kept:** samples in one iPhone file, left out of backups, with no age limit while the switch is on
  (`RecoveryEnergyPersistence.swift:20,203-206`, `RecoveryEnergyStore.swift:655-714`). The list of 20 is
  in the settings of both devices, which a backup can hold (`ConnectionSettings.swift:871,1528`).
- **Erased:** turning the switch off deletes the samples at once and keeps the Energy they gave
  (`RecoveryEnergyStore.swift:180-190`). [Fault 7](#faults-found-for-other-work) is the exception.

### 5. Mindful minutes

- **From:** Health, with "Mindfulness from Health" on, from that moment on
  (`HealthKitMindfulClient.swift:118-168`, `PrayerAwardPersistence.swift:30-32`). It also checks sleep at
  the same time, so that time asleep does not count (`PrayerAwardStore.swift:244`).
- **Leaves the phone:** the XP, when the session ended, and an id made from its Health id
  (`PrayerAwardStore.swift:261-265`, `WebhookRouter.swift:2731`). Its start, length and source app do not,
  though the XP gives a rough idea of the length.
- **Also kept on the iPhone,** left out of backups: the periods already counted
  (`PrayerAwardPersistence.swift:34-47,175-178`).

### 6. Weight

- **From:** Health, with "Weigh-ins from Health" on, looking back 14 days
  (`BodyMassHealthSyncStore.swift:31,156`), or typed in the app (`PhoneBodyMassScreen.swift:88`). The
  server also has a starting weight in its own settings (`ServerConfiguration.swift:435`).
- **Leaves the phone:** the weight, when, whether from Health or typed, and an id
  (`BodyMassPayloads.swift:15-19`, `WebhookRouter.swift:2632`).
- **Also kept:** the weight in use stays with each scored workout (`ScoringWorkoutProcessor.swift:1049-1054`,
  `Database.swift:1611-1617`). The iPhone keeps the last figures it loaded, in a file a backup can hold
  (`PhoneBodyMassStore.swift:63`, `ReadSnapshotCache.swift:36-38`).

## From Hevy

### 7. Workouts

- **From:** the server fetches them from Hevy with one key (`HevyClient.swift:27,190-194`), every five
  minutes (`fly.toml:30`) and when Hevy says one has finished (`WebhookRouter.swift:192`). It only reads. They
  do not pass through the phone.
- **Read:** title, description, times, exercises, notes, sets, weights, repetitions, distances, durations
  and effort (`HevyModels.swift:19-28,65-76,129-137`).
- **Kept:** all of that except the description and the exercise notes
  (`SQLiteWorkoutHistoryStore.swift:506-590`), and older workouts copied for counting
  (`Database.swift:2053-2110`). The `source_workout_json` saved with each result has neither, as it is
  the app's version of the workout (`SQLiteWorkoutCalculationReceipt.swift:86,137`). The iPhone and Watch
  keep the last list they loaded, titles included (`PhoneAdventureLogViewModel.swift:34`,
  `WatchWorkoutReadModels.swift:115`).
- **Who else:** Apple sees titles in notifications (entry 18).
- **Erased:** removing a workout in the app takes its XP away, but its details stay on the server until the
  account is erased (`WebhookRouter.swift:388`, `SQLiteWorkoutReingestion.swift:104-115`).
- **A message from Hevy that cannot be read** is saved whole in a separate folder, which `account-erase`
  does not reach (`WebhookIngestService.swift:101-128`, `RawBodyArchive.swift:85-111`). The runbook keeps it
  until 30 days after the workout is recovered, and then it is deleted by hand
  (`production-runbook.md:1261-1265`). A request to erase an account overrides that.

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
  The Watch sends lamp and found-gear choices through the iPhone (`ConnectionSettings.swift:1997,2039`).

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
- **Kept:** in the Keychain. The Watch gets every key but the one that changes the game
  (`ConnectionSettings.swift:472-474,1589-1609`). The Watch face gets the read key and the few results it
  shows (`WatchComplicationData.swift:88-107`). The iPhone widget gets only levels and a picture choice
  (`SkillsWidgetData.swift:19-49`). The notification extensions get only the notice they draw
  (`LevelUpNotificationContentController.swift:30-38`).
- The keys are not personal, but the read key opens the whole record, and one set serves everyone today
  (`AppAuthenticator.swift:7-12`).

### 16. Internet address

- No server code reads or logs one. Fly.io's network does see it: Fly says it keeps samples of traffic that
  include the address for up to 60 days, in the United States.

## Worked out by the server

### 17. The game record

- XP, levels, Power, items, fights and the evidence behind each result. `AccountTableManifest.swift`, new
  with `account-erase`, lists every table that belongs to an account.

### 18. Notifications

- **Sent to Apple:** the words, with ids and a token (`APNsPushProvider.swift:40-92`). They can name a
  workout, its XP, skills and levels (`WorkoutOutcomeContent.swift:223-242,268,294,348`), a planned session
  (`XPForecastNudges.swift:116-118,163`), fading skills (`DecayDigest.swift:243-259`), found gear
  (`SQLiteEquipmentDiscoveryPush.swift:71`), finished diaries (`SQLiteDiaryTierPush.swift:252-264`) and
  visitors (`RandomEventPayloads.swift:120`). At night a silent one carries ids and no words
  (`APNsPushProvider.swift:205-216`).
- **Kept:** Apple may hold one it cannot deliver for up to 24 hours (`APNsPushProvider.swift:106`). The
  server keeps a record of each (`Database.swift:886-939`). The iPhone keeps a history, in files a backup
  can hold (`PhoneNotificationArchive.swift:11-22`).

### 19. Logs

- **Written by the server:** account, workout, notification and installation ids; total XP; Energy bands; and
  the names of exercises that could not be scored (`ScoringWorkoutProcessor.swift:780-784,1011-1020`,
  `SQLiteStores.swift:1035-1051`, `SQLiteRecoveryEnergyCheck.swift:244-249`,
  `PushDeliveryService.swift:248-272`, `WebhookRouter.swift:1890-1892`). A recorded workout's Health id
  appears if the phone and server score it differently (`SQLiteHealthActivityStore.swift:122-126`).
- **Not written:** weight, sleep, heart rate, keys or push tokens. [Fault 9](#faults-found-for-other-work)
  is a gap: an error from Hevy is logged as it came.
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

- Samples are saved in one field of one iPhone file (`RecoveryEnergyPersistence.swift:20`).
- Three things built from that file go to the server: the Energy reading, the balance before a workout and
  today's Energy band (entry 4). None holds a sample, length, stage, source or Health bookmark.
- The reading's two dates are when it was taken and when Energy or its current rules began, not when anybody
  slept (`RecoveryEnergyPersistence.swift:285-297`, `RecoveryEnergyRulesSchedule.swift:122-125`).
- The server refuses a reading with any other field (`WebhookRouter.swift:1487-1500`).
- The Watch's copy loses the length, stage and detail when it is made and again when it is read
  (`RecoveryEnergyDeviceSnapshot.swift:72-95,168-195`).

Two things can still be guessed. A run of balances shows roughly how much a night restored, which the policy
tells players. The Watch's list shows when sleep ended, but it stays on the player's own devices.

## What an iPhone backup can hold

- **Left out** (`isExcludedFromBackup`): the files for workouts, Energy and sleep, weigh-in sync, mindful
  minutes, diaries, outings and visitors (`CardioAwardPersistence.swift:435`,
  `RecoveryEnergyPersistence.swift:205`, `BodyMassHealthSyncPersistence.swift:206`,
  `PrayerAwardPersistence.swift:177`, `PhoneDiaryPersistence.swift:56`, `PhoneDiaryOutingLedger.swift:77`,
  `PhoneRandomEventPersistence.swift:94`). Apple calls this guidance to the system, not a guarantee.
- **Can be in it:** saved copies of server answers, including workout history and weight
  (`ReadSnapshotCache.swift:36-38,73-74`), weights not yet sent (`PhoneBodyMassIntentPersistence.swift:34-35`),
  notification history (`PhoneNotificationArchive.swift:21-22`), opened results
  (`PhoneOutcomeReceiptPersistence.swift:40-41`), unfinished mixes and lamps
  (`ItemMixIntentStorage.swift:9-10`, `PhoneLampSpendBook.swift:18-19`) and the settings, which hold the
  last 20 Energy changes.

## Who receives it

| Who | What | Where |
|---|---|---|
| Fly.io | Everything on the server, as its host | Server in London. Daily copies and logs in the United States. |
| Apple | Notification words and tokens, TestFlight testers' details, and players' own device backups | Mostly the United States |
| Hevy | Requests made with its own key. Nothing from Ironroad. | Spain |
| Anthropic (Claude) | Whatever records it is shown when it works on Ironroad | The United States |
| GitHub | In the private repository, the owner's own captured workouts (`qa/fixtures/README.md:9-14`) and pages that quote their weight or results. No friend's data. | The United States |

Nobody else. The server calls only Hevy and Apple. Code that would copy workouts to the test server exists
but is not connected (`WebhookIngestService.swift:71`, `ServerComposition.swift:297-305`). The apps talk
only to the server they are pointed at, which can be the test server, and include only Ironroad's own code
and Apple's (`project.yml:56-61,136-139,165-168,197-200,268-275,331-335`).

**About Claude.** Decision D9 lets Claude run exports and erases. The October release records describe an
assistant working beside a fetched copy of the live database
(`2026-10-12-exercise-attribution-release.md:15,20,25`). So far that is the owner's own data. OpenAI's Codex
has worked in this repository too; no record shows it reading live data.

## What signing in will add (not built)

From [the design](../superpowers/specs/2026-12-22-sign-in-design.md). Nothing here is collected today.

- **On the server:** Apple's identifier for the person, a label the owner types, dates, and one-way
  fingerprints of the keys (lines 70-73). People waiting to be let in are forgotten after 14 days
  (line 354). Ended sign-ins stay, as dates (line 359).
- **On the iPhone:** Apple's identifier for the person and a tag for the account (lines 596-601).
- **Never kept:** a name, an email or internet address, or the signed note Apple gives the phone (lines
  266-277). The app does not ask Apple for a name or email.
- **In the logs:** the account id and whether each attempt worked (lines 271-277).
- **To Apple:** a request to end the link when an account is deleted.

Other planned work adds more: each friend's own Hevy key on the server (`pl-hevy-per-user`), and friends
seeing each other's total level and skill grid (`sh-friends`). `pl-alerting` will call an outside address so
that the owner gets an email when the server stops. Check, once it is built, that the call says nothing
about a player.

## Privacy manifests

Every key, value and reason code below was checked on 22 December 2026 against Apple's lists of allowed
values. All three files pass.

| File | Change | Reason |
|---|---|---|
| `Apps/iOS/PrivacyInfo.xcprivacy` | Added System Boot Time, `35F9.1` | Holding a lamp and hiding a visitor whose time is up both measure time passed with `systemUptime` (`PhoneLampRitualDrawer.swift:24,37,48`, `PhoneRandomEventStore.swift:187,271,331`). None of it leaves the phone. Apple has required this since 1 May 2024. |
| | Added Device ID | Push token and random installation id (entry 13), and the Energy ledger's own id (`RecoveryEnergySnapshot.swift:25`) |
| | Added Product Interaction | The server records when a result was opened (entry 11) |
| | Added Other Data Types | Time zone (entry 14) and app version (entry 13) |
| | Kept Health, Fitness, Gameplay Content, User Defaults `CA92.1` and "no tracking" | Still right: entries 1 to 6, 9 and 10 |
| `Apps/watchOS/PrivacyInfo.xcprivacy` | The list was empty. Added Device ID, Product Interaction, Other Data Types and Gameplay Content | The Watch registers itself, reports its time zone and says what was opened. Its lamp and found-gear choices reach the server through the iPhone. |
| | Added System Boot Time, `35F9.1` | Holding a lamp (`WatchLampRitualScreen.swift:194-212`) |
| | Kept User Defaults `CA92.1` and "no tracking" | Still right |
| `Apps/WatchComplications/PrivacyInfo.xcprivacy` | New: User Defaults `CA92.1`, nothing collected | Apple wants the file in each bundle whose code uses the API. This extension compiles `AppSoundPreference.swift:38-44`. It only asks the server for numbers to show. |

Every collected type is marked linked to the person, not used for tracking, and for app functionality
only. The Watch has no Health or Fitness entry because it only shows results the server worked out.

**Judgement calls.** Apple has no type for a time zone; Coarse Location was the other choice, and nothing
here reads a location. User ID is left out until sign-in exists. Add it in the first build that contains
the sign-in button, even if the server's switch is still off, because that switch needs no new build.

**To check on a Mac:**

1. Run `scripts/regenerate-project.sh`, already step 1 of the joint release. Until then the new file is not
   in the project, and `make update` and `make update-local` stop (`prepare_testflight.py:259`,
   `update_apps.py:839`).
2. In Xcode's Organizer, choose Generate Privacy Report for the archive and compare it with the table.
3. Run `nm -u` on the widget's and both notification extensions' programs and look for `NSUserDefaults`.
   They get it only through two unused types in the shared code (`XPForecastFolderFolding.swift:12`,
   `ScreenReaderPointer.swift:12`), which the build may drop. If it is there, give that extension the same
   file as the Watch face. The two notification extensions list their files one by one in `project.yml`,
   so they also need a line there.

No warning from Apple about this is recorded in the repository. One would be an email mentioning
`ITMS-91053`.

## App Store Connect answers

App Privacy, for the one app record that covers the iPhone and the Watch. Answer "Yes, we collect data".

| Data type | Why |
|---|---|
| Health & Fitness: **Health** | Weight, Energy that sleep changes, heart-rate scores, mindful XP |
| Health & Fitness: **Fitness** | Recorded workouts and planned sessions |
| User Content: **Gameplay Content** | Game choices and progress |
| Identifiers: **Device ID** | Push token, installation id, Energy ledger id |
| Usage Data: **Product Interaction** | When a result was opened |
| Other Data: **Other Data Types** | Time zone and app version |

For each: used for **App Functionality** only, **linked** to the person's identity, **not** used for
tracking. Leave every other type out: no contact details, location, contacts, search history, purchases or
diagnostics are collected. TestFlight's own details are Apple's, not Ironroad's. The privacy policy address
is required; the privacy choices address is optional. Add **User ID** with sign-in.

Apple says these answers are needed to submit an app or an update to the App Store. Nothing was found that
asks for them for TestFlight alone.

## What only the owner can do

1. **Fill in the two blanks** in the policy: a name and a contact address. TestFlight also shows testers a
   feedback email address, which can be the same one.
2. **Decide about Claude before publishing.** Apple says Health information may not go to another company,
   even with permission, unless that company also gives the person a health or fitness service. Suggested:
   run exports and erases yourself, keep assistants away from friends' records and copies of the live
   database, change D9 to say so, and replace the policy's Claude line with: "I use AI assistants to write
   Ironroad's code. They are not given players' records."
3. **Host the page.** GitHub Pages costs nothing and already serves the roadmap, from a small public
   repository because the main one is private. Use a second small public repository. The roadmap's own would
   also work, but anyone who shortened the address would find the roadmap. Then put the address in App Store
   Connect, in TestFlight's test information and in the app, which has no link yet.
4. **Check the ICO fee before the first friend joins.** Probably nothing is due while this is a hobby. The
   ICO exempts purely personal or household use with no link to a business, and names information held for a
   hobby as an example. Friends' health data on a server goes further than its examples, so take its
   [self-assessment](https://ico.org.uk/for-organisations/data-protection-fee/data-protection-fee-self-assessment/)
   or ring 0303 123 1113. If a fee is due it is the lowest, £52 a year or £47 by direct debit: the rate in
   force since 17 February 2025, looked up on 22 December 2026 ([how](#not-confirmed)). Payers' names and
   addresses go on a public register, and a PO box will do. The rest of the law applies either way.
5. **Accept Fly.io's data processing agreement** in its dashboard, if that is not done. The law wants a
   contract with a company that holds other people's data for you. Fly's is free, and counts once you sign it.
6. **Get each friend's written yes before they join, and keep it.** For example: "I have read Ironroad's
   privacy policy dated [date]. I agree to my workouts, weight, heart-rate scores, sleep-based Energy and
   mindful minutes being used, and shared with the companies it names, to run the game for me. I know I can
   change my mind at any time."
7. **Confirm the promises no decision covers yet:** players are 18 or over, everyone is told before the
   policy changes, and everything is deleted if Ironroad closes.
8. **Prepare for Apple's TestFlight review.** Friends need a build that is not internal-only, which
   `prepare_testflight.py:117` does not make yet (`pl-friend-build`). Apple asks for a description, a
   feedback email, a contact name, email and phone number, notes, and a way in for the reviewer, such as a
   made-up player. The first build of a version gets a full review, and builds last 90 days.
9. **Ask Apple three things before friends' Hevy keys are built:** whether Hevy counts as a social network,
   whose keys may not be kept off the phone (5.1.1(v)); whether TestFlight is allowed with no App Store plan
   (2.2); and whether an app with health data must come from a company, not a person (5.1.1(ix)).

## Faults found, for other work

Swift, `project.yml` and the app spec were out of bounds here, so these are only reported.

1. **Two lines in the app are not true.** `PhoneAdventureLogScreen.swift:817` says a mindful session's
   details "stayed on the phone", and `PhoneMindfulAwardDetailScreen.swift:53` says "These details stay on
   this device" beside the Health id and end time, which are both sent. A third, "Only the finished XP
   reaches your server" (`CardioAwardPersistence.swift:29`), is already corrected in commit `8dd6d22c`, on
   the branch with the October report fixes.
2. **`ironroad-app-spec.md:886`** says "Health data never leaves the phone". It does.
3. **The Health permission text is incomplete** (`project.yml:96`). It names workouts, sleep, mindful minutes
   and weight, but not heart rate, resting heart rate, active energy, cycling power or date of birth. Apple
   wants a full description.
4. **The app has no link to a privacy policy.** Apple requires one in the app as well as in App Store
   Connect (5.1.1(i)).
5. **One set of keys opens everything**, so nobody else can join until sign-in is built.
6. **Weight and workout history can reach iCloud** in a device backup. Apple's guideline 5.1.3(ii) says apps
   may not store personal health information there. Leaving `Ironroad/ReadSnapshots`, `BodyMassIntents` and
   `NotificationHistory` out of backups, and moving the Energy list out of the settings, would settle it.
7. **A damaged Energy file is set aside and never deleted** (`RecoveryEnergyPersistence.swift:178-187`).
   Any sleep samples in it survive turning Sleep recovery off.
8. **Removing a workout only hides it** on the server (entry 7). The app should say so, or delete it.
9. **Hevy's error replies go into the logs and the database** as they came, up to 1,024 characters
   (`HevyClient.swift:270-280`, `HevyError.swift:61-64`, `WebhookIngestService.swift:258-265`).
10. **The unconnected link to the test server** would send workout descriptions and notes, which the live
    server itself does not keep (`DevServerClient.swift:92-99`). Trim it before connecting it.
11. **One committed test workout names real people** in its file name and title. Take it out before anyone
    else is given the repository.

## Not confirmed

- **What the ICO, Fly.io, Hevy and Anthropic say.** Their pages were read through a search tool's copies on
  22 December 2026, because this session's network blocks the ICO's site. The copies carry no reliable date,
  and one ICO page says its fee guidance is under review after the Data (Use and Access) Act. Open the ICO's
  fee page before relying on item 4.
- **The live server:** its release, settings, the 14-day copy setting and what it holds.
- **What a deleted app leaves in the Keychain.** The account guide says entries can remain; Apple's own
  documentation was not found to say either way.
- **Whether iOS keeps server answers in its web cache.** The apps ask for fresh ones, but only the health
  report is marked not to be stored (`WebhookRouter.swift:1119`). The sign-in design will mark every answer
  that way (line 437).
- **Which Claude account handled live data, and its settings,** which decide how long Anthropic keeps it.
- **The built apps.** Nothing here was compiled, archived or installed.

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

Read through a search tool's copies on 22 December 2026:

- ICO: [the fee](https://ico.org.uk/for-organisations/data-protection-fee/data-protection-fee/),
  [who is exempt](https://ico.org.uk/for-organisations/data-protection-fee/data-protection-fee/exemptions/),
  [making a complaint](https://ico.org.uk/make-a-complaint/). The rates are in
  [SI 2025/63](https://www.legislation.gov.uk/uksi/2025/63).
- Fly.io: [security questionnaire](https://fly.io/legal/security-questionnaire/),
  [sub-processors](https://fly.io/legal/sub-processors/),
  [transfers](https://fly.io/legal/data-privacy-framework/). Hevy's and Anthropic's privacy policies.
