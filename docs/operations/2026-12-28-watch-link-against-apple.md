# The Watch link, checked against Apple's own pages

28 December 2026. The iPhone asks the Watch to help with a workout, shows its heart rate, and lets it tap the
wrist as a rest ends. This compares each step with what Apple says, and names what was mended for it on
`claude/sh-train-beside-switch`. Line numbers are those of its commit `3701bfa1f`.

Nothing here was run on an iPhone and a Watch. Apple's own sample works on real devices alone, and so does this.

**Who says it.** **Apple** is Apple's documentation, a WWDC session, a header in Xcode 27.3, or the code of Apple's sample
project. **Developers** are people outside Apple, on Apple's forum or their own site: useful, and not a promise. No answer by
Apple's own staff was found on the forum. Its pages turned most readers away, so those threads marked † were
read only in a search engine's extracts. The sample's code was read from a public copy, not from Apple's download.

## The four that matter most

| | What Apple says | What we do | |
|---|---|---|---|
| **The heart arrives on the iPhone** | The Watch runs the session, mirrors it, and sends data; the iPhone sets its handler at every launch and its delegate on the session it is given [1][2][4][9] | The same: `AppleWatchCalling.swift:39`, `:62`; `WatchWorkoutSession.swift:260`, `:265`, `:370` | **Same**, once Health was asked in time. That was the fault the trial met, and it is mended (row 3) |
| **A rest ends once** | A notice set on a locked iPhone goes to a worn Watch [12]. If the Watch app is in front, the app is asked first and may silence it [13] | The Watch taps by the date it holds. The iPhone's notice stands ready and is silenced on the Watch | **Mended** (rows 11 and 12). Only a real pair can show it felt once |
| **Losing the link loses nothing** | The mirrored session is no good after a disconnect. The Watch finds the iPhone again and hands over a new one [2][3] | The workout is the iPhone's and never waits for the Watch. A new session replaces the old one: `PhoneBesideLink.swift:119` | **Same** |
| **Saved to Health once, paid once** | In Apple's sample the Watch saves and the iPhone does not [9][10] | The other way round: the iPhone saves, and the Watch always throws its session away (`WatchWorkoutSession.swift:250`). One is saved either way | **Different on purpose**. Safe: Apple says that `discardWorkout()` saves nothing [8] |

## Step by step

| # | Step | What Apple says | What we do | Same? |
|---|---|---|---|---|
| 1 | The iPhone wakes the Watch app | `startWatchApp(toHandle:)` opens it, or wakes it, in the background [1][7] | `AppleWatchCalling.swift:45`, at START | Same |
| 2 | The Watch app is told | The app delegate's `handle(_:)` makes the session [7][10] | `IronroadWatchAppDelegate.swift:54` | Same |
| 3 | Health's question on the Watch | Permission has to be asked before a workout session is made [5]. Apple's sample and its WWDC21 app both ask as the Watch app's first page appears [10][11]. From watchOS 6 the Watch asks for itself [5][6] | It was asked only at START, so the sheet opened on a wrist nobody was looking at. **Now** asked as the app opens in front, once TRAIN is offered: `WatchTrain.swift:205` | **Different. Mended** |
| 4 | START before the question was ever answered | Nothing said about how long it may stay open | The iPhone stops *showing* that it waits after 10 seconds, but still takes the Watch up whenever it comes: `PhoneBesideLink.swift:119`. The Watch counted its own waits from before the sheet, so a slow answer said "No heart rate" at once. **Now** they start once the session runs: `WatchBesideSession.swift:98` | iPhone already right. Watch **mended** |
| 5 | Health refused on the Watch | A session needs leave to save workouts [5]. An app is never told that reading was refused | No session, no link, and the iPhone goes on alone. With only the heart refused the Watch still helps, and says so after 30 seconds | Same |
| 6 | The order of the start | The sample mirrors, then starts [1][10] | Starts, then mirrors | **Different, left.** Apple refuses only a session that has ended. Developers found the other order fails on iOS 26 † [14], and that nothing can be sent before the session is prepared [15] |
| 7 | Mirroring that is never answered | Nothing said | Developers have seen it neither fail nor finish † [14]. The Watch then waited for ever with its session running. **Now** it looks again every 15 seconds until it hears the iPhone, and goes after 15 minutes: `WatchBesideSession.swift:102`, `:191` | **Mended** |
| 8 | Messages | Either side may send, 100 KB in ten seconds at most. A sleeping iPhone app gets them later, sometimes minutes later [4] | One small message a second at most. A late reading is shown by when it was taken, and dropped after 10 seconds: `PhoneBesideLink.swift:247` | Same |
| 9 | A message that is never answered | Nothing said | Seen by developers in about one workout in twenty † [16]. One of these stopped every later message, and Save could not let the Watch go. **Now** the iPhone waits 5 seconds and sends the newest again; at the end it closes the Watch's session from its own side: `PhoneBesideLink.swift:173`, `:178` | **Mended** |
| 10 | The heart's figure | `statistics(for:)` of the live builder, newest reading [5][10] | `WatchWorkoutSession.swift:370` | Same |
| 11 | A tap with the wrist down | An app with haptics in a workout "must also add the Audio background mode" [5]. `play` does nothing in the background without a workout session [17] | The Watch app had `workout-processing` and not `audio`. **Now** both, and the release check looks for it: `project.yml:334`, `prepare_testflight.py` | **Different. Mended** |
| 12 | The iPhone's notice, passed on to the wrist | See the table above [12][13] | It was silenced whenever the Watch app was in front, even where that Watch knew nothing of the rest, or of a run's set time. Then nobody told the player. **Now** it is silent only where this Watch taps for that rest: `IronroadWatchAppDelegate.swift:122`, `WatchBesideSession.swift:264` | **Mended** |
| 13 | Out of reach | The Watch looks for the iPhone again by itself [2][3] | The same, and we ask again every 15 seconds as well | Same, with an extra ask that does no harm |
| 14 | The iPhone app is closed | Set the handler as the app launches; the system opens the app for it [2] | `IronroadApp.swift:260`, in the app's `init`, seen or unseen | Same |
| 15 | The Watch app crashes | `handleActiveWorkoutRecovery()`, then `recoverActiveWorkoutSession()` [5] | A helper's session is known by its mark and thrown away; the player's own is taken up: `IronroadWatchAppDelegate.swift:46` | Same |
| 16 | Two workouts at once | A Watch runs one. A second ends the first [18] | START on the Watch waits until the helper's session is thrown away. A Watch with a workout of its own does not help: `WatchBesideSession.swift:254` | Same |
| 17 | The end, for a workout of the Watch's own | Now: stop, wait for `.stopped`, end the collection, save, end the session [5]. WWDC21 ended the session first [11] | As WWDC21: `WatchWorkoutSession.swift:229` | **Different, left**, for the reasons below |
| 18 | Saved once | `finishWorkout()` saves [8] | The iPhone looks for the workout's own ID in Health first: `LiftsToHealth.swift:75`, `AppleWorkoutRecorder.swift:181` | Same |
| 19 | Paid once | Not Apple's | The helper has no server to send to. The server holds one workout for each ID: `SQLiteLoggedWorkoutStore.swift:92`. What Ironroad wrote to Health is not read back for a second payment: `HealthWorkoutMapping.swift:38`, `WatchOutingReader.swift:88` | One |
| 20 | Entitlements | HealthKit on both apps, and `workout-processing` on the Watch alone [5] | Both, and the release check looks for them | Same |
| 21 | An iPad | Apple mirrors to the Watch's own iPhone and to nothing else [1] | The iPhone passes the readings on by Bluetooth, sealed: `PadBesideLink.swift`, `NearbyRelay.swift` | Apple has no way of its own |

**The Watch app closed, never opened, or not there.** Closed or never opened, Apple opens it for START and `handle(_:)` is called. Never
opened, Health has not been asked, so the sheet comes then, on the wrist: answer it and the heart follows. Opening Ironroad once on the
Watch settles it beforehand. Not installed, the iPhone does not ask at all.

## The end of a workout, when Health is slow or says nothing

Apple gives no time within which Health answers. The Watch's own wait of ten seconds did not end if Health never answered. Now it does, and
each device lets go of the workout's session before it asks Health anything, so the next workout has one of its own. A lift is
sent before Health is asked. A run waits ten seconds for Health and is then sent under Ironroad's own ID. Health's copy, if it comes later, is
never sent, because Ironroad wrote it: one payment.

**START has the same limit.** A START that Health never answered kept every later run from starting until the app was opened again. Now START,
and the asking for a session after the app was closed, wait ten seconds and go on. A session is known by its workout from the moment it is asked
for, so an answer that comes late never settles another workout. Only Health's own question still waits for as long as the player reads it.

**Why the Watch keeps the order of WWDC21 (row 17).** Today's order keeps the session open until Health has saved. Its gain is that the
app stays awake if the wrist drops while it saves. It was left for three reasons, none of which can be settled without a real Watch:

- If `.stopped` or Health never came, the session would stay open and the next workout would have none, unless each step had a limit of its own.
- If the app closed between the saving and the end, Apple could hand back a session whose workout is saved already. Nothing looks for that after a lift.
- Save can be pressed long after Finish. Apple's pages do not say how `stopActivity(with:)` takes an end that far back.

The length saved is the same in both, because `endCollection(at:)` sets it.

## What only a real iPhone and Watch can show

1. START on the iPhone with the Watch app closed: how long until the first heart rate.
2. Health's sheet answered after START, with the app opened unseen: whether Apple lets the session begin. Its error
   `errorBackgroundWorkoutSessionNotAllowed` exists with no word on when it comes.
3. iPhone locked, rest ends: one tap or two. Then the same with the Watch turned to its clock face, where the notice may not be silenced.
4. A tap with the wrist down, now that `audio` is named.
5. A **run, ride or row** on the iPhone with the Watch helping. The iPhone has a session of its own beside the mirrored one, and no page of
   Apple's says that both may stand. If Apple ends the iPhone's, the workout goes on and is saved from what Ironroad measured.
6. Walk 30 metres off and back during a rest: one tap, and the heart returns.
7. After each: one workout in Health, one in the Log.

## Where it is written

Add `.md` to a documentation address to read it as plain text.

- **[1]** Apple, starting the Watch app and mirroring: <https://developer.apple.com/documentation/healthkit/hkhealthstore/startwatchapp(with:completion:)>,
  <https://developer.apple.com/documentation/healthkit/hkworkoutsession/startmirroringtocompaniondevice(completion:)>
- **[2]** Apple, the handler on the iPhone: <https://developer.apple.com/documentation/healthkit/hkhealthstore/workoutsessionmirroringstarthandler>
- **[3]** Apple, the disconnect: <https://developer.apple.com/documentation/healthkit/hkworkoutsessiondelegate/workoutsession(_:diddisconnectfromremotedevicewitherror:)>
- **[4]** Apple, messages: <https://developer.apple.com/documentation/healthkit/hkworkoutsession/sendtoremoteworkoutsession(data:completion:)>,
  <https://developer.apple.com/documentation/healthkit/hkworkoutsessiondelegate/workoutsession(_:didreceivedatafromremoteworkoutsession:)>.
  The 100 KB is in `HKWorkoutSession.h`
- **[5]** Apple, permission, background modes, the end and crashes: <https://developer.apple.com/documentation/healthkit/running-workout-sessions>
- **[6]** Apple, asking: <https://developer.apple.com/documentation/healthkit/hkhealthstore/requestauthorization(toshare:read:completion:)>,
  <https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data>.
  WWDC16 session 209 said an iPhone and its Watch share one permission; whether that still spares the Watch its own question was not found
- **[7]** Apple, `handle(_:)`: <https://developer.apple.com/documentation/watchkit/wkapplicationdelegate/handle(_:)-1pfoc>
- **[8]** Apple, saving and throwing away: <https://developer.apple.com/documentation/healthkit/hkworkoutbuilder/finishworkout(completion:)>,
  <https://developer.apple.com/documentation/healthkit/hkworkoutbuilder/discardworkout()>
- **[9]** Apple, WWDC23 session 10023: <https://developer.apple.com/videos/play/wwdc2023/10023/>
- **[10]** Apple's sample project: <https://developer.apple.com/documentation/healthkit/building-a-multidevice-workout-app>. Its code, in the copy that was
  read: <https://github.com/gromb57/ios-wwdc23__BuildingAMultideviceWorkoutApp>
- **[11]** Apple, WWDC21 session 10009 and WWDC25 session 322: <https://developer.apple.com/videos/play/wwdc2021/10009/>,
  <https://developer.apple.com/videos/play/wwdc2025/322/>
- **[12]** Apple, which device a notice goes to: <https://developer.apple.com/documentation/watchos-apps/taking-advantage-of-notification-forwarding>
- **[13]** Apple, a notice while the Watch app is in front: <https://developer.apple.com/documentation/watchos-apps/enabling-and-receiving-notifications>
- **[14]** Developers †: <https://developer.apple.com/forums/thread/804276>
- **[15]** A developer's own site: <https://nonstrict.eu/blog/2024/hkworkoutsession-remote-delegate-not-setup-error/>
- **[16]** Developers †: <https://developer.apple.com/forums/thread/769355>
- **[17]** Apple, haptics and modes: <https://developer.apple.com/documentation/watchkit/wkinterfacedevice/play(_:)>,
  <https://developer.apple.com/documentation/xcode/configuring-background-execution-modes>
- **[18]** Apple, a second workout: <https://developer.apple.com/documentation/healthkit/hkerror/code/erroranotherworkoutsessionstarted>
