# Machines at David Lloyd's Bristol clubs, and how a locked iPhone can say rest is over

Read on 27 December 2026 from public pages, then checked a second time by somebody who tried to prove the first answer wrong. This is
the checked version. "Proven", "likely" and "unknown" mean what they say. No machine has been touched yet: slice 17 does that.

**What the plans take from it.** Slice 14 speaks Concept2's own format first. Slice 15 speaks the common standard, looks for machines
whose Bluetooth name starts "LF" as well, reads distance where it is sent, and never depends on the make of a treadmill. Typed distance
works on every machine. Slice 11 uses the ordinary notification until the scheduled Lock Screen card has passed on a real, locked iPhone.

## What the three clubs have

In short: the mix of machines is well evidenced at all three clubs. The make of the ordinary motorised treadmills is not stated for any of them, and no badge can be read. I reopened the club pages and looked at the photographs again on 27 December 2026.

### Long Ashton
- Proven, the club publishes this list: 18 treadmills, 2 Woodway Curve treadmills, 11 cross trainers, 5 upright bikes, 3 recumbent bikes, 5 Wattbikes, 5 "Concept rowers", 2 WaterRowers, 2 Octane bikes and 2 Octane laterals. The list is undated and still mentions old "Bilt by Agassi" kit, so it may be out of date.
- Weak, a guess only: the treadmills and exercise bikes are Life Fitness. This rests on a 2014 supply contract and a photo in which Life Fitness is readable on the weight machines. The photo is not labelled Long Ashton, and the site says its pictures may be of another club. The earlier "likely" was too strong.
- Unknown: when the gym was last re-equipped.
Source: https://www.davidlloyd.co.uk/clubs/bristol-long-ashton/club-facilities/gym/

### Westbury (best evidence for current kit)
- Proven, from the club's gym page: Woodway Curve treadmills, Wattbikes, rowing machines, WaterRowers, cross trainers and Octane machines, with no counts. I read this list directly in the page, so it moves up from "likely".
- Proven, from photos named for this club, with the brand readable: Concept2 rowers and SkiErgs, Wattbikes, an Assault bike and Woodway treadmills. At least three Woodway-type curved treadmills stand in one row. The photos are undated.
- Proven: the club says it has spent £5 million and that the gym has "a range of brand new equipment".
- Possible to likely, not proven: the ordinary treadmills are Precor. Precor is readable on a weight machine beside them. The treadmills visible in that photo have simple lit-number displays, not touchscreens. The Precor supply deal of September 2024 names no Bristol club that I could find.
Sources: https://www.davidlloyd.co.uk/clubs/bristol-westbury/club-facilities/gym/ ; https://www.davidlloyd.co.uk/clubs/bristol-westbury/ ; https://imagelibrary.davidlloyd.co.uk/transform/ca8be6e6-0d4b-4328-b1d6-02a1c8c6e356/Bristol-Westbury-Facility-027 ; https://imagelibrary.davidlloyd.co.uk/transform/9f898e44-ecb8-4aea-b528-e24a477416d0/Bristol-Westbury-Facility-031

### Emersons Green
- Proven, from the club's gym page: Woodway Curve treadmills, Wattbikes, Assault bikes, rowing machines, cross trainers and Octane machines, with no counts.
- The earlier research says press photos from the November 2019 opening show Concept2 machines. I did not recheck those photos.
- Weak to possible: the ordinary treadmills are Life Fitness. A photo on the club's page shows a row of touchscreen treadmills, but no badge is readable and the photo is not labelled as this club.
- Unknown: whether the 2019 kit has been replaced. Only unofficial membership-guide sites say so.
Source: https://www.davidlloyd.co.uk/clubs/bristol-emersons-green/club-facilities/gym/

### What is safe to assume
- Wattbikes and Woodway curved treadmills are at all three clubs: proven.
- Concept2 rowers: proven at Long Ashton (as "Concept rowers") and at Westbury. Likely at Emersons Green.
- Do not build anything that depends on the make of an ordinary treadmill. One photo of the badge and screen on a treadmill and a bike would settle it.
- I found no Technogym or Matrix cardio named at any Bristol club. That does not prove there is none.
- Which of the three clubs is used is still unknown to me.

## Which machines can send live distance

In short: build for the Concept2 rower first. Support the common Bluetooth fitness standard (called FTMS) second. Keep typed-in distance everywhere. Do not promise treadmills until one has been scanned in the actual club.

### What David Lloyd fits
I repeated the count on 27 December 2026. The club list has 164 addresses; 110 gym pages loaded and 54 did not.
- Wattbike is named on 108 pages and Woodway on 86.
- WaterRower is named on 45, and Concept2 on 25 (24 was a slight undercount: Long Ashton writes "Concept rowers").
- Life Fitness is named on 15, Precor on 8, Technogym on 3 and Matrix on none.
- Many pages just say "treadmills", so a missing brand proves nothing.
- There is no single supplier. Life Fitness had a four-year contract reported in 2014. Precor announced a deal for "a number of" clubs in September 2024. I found no newer group-wide deal.
Sources: https://www.davidlloyd.co.uk/clubs/ ; https://www.healthclubmanagement.co.uk/health-club-management-press-releases/Precor-forms-partnership-with-David-Lloyd-Clubs/354158 ; https://attractionsmanagement.com/index.cfm?codeID=312800&pagetype=news

### Make by make

1. Concept2 rower: YES, proven.
- Concept2 says newer PM5 monitors with firmware above 150 support the common standard. The PM5 also has Concept2's own Bluetooth format, which carries distance.
- One owner of a 2016 monitor got zero distance through another app, so use Concept2's own format first and test on an older monitor.
Sources: https://www.concept2.com/blog/training-with-peloton-apple-fitness-and-other-apps ; https://github.com/cagnulein/qdomyos-zwift/issues/4854 ; https://github.com/cagnulein/qdomyos-zwift/issues/4609

2. Life Fitness: PARTLY, and it depends on the machine and its console.
- Cross trainers: proven to send live distance on two gym machines, in a capture of about an hour. The speed they sent was always zero, so read distance itself.
- Older 95T treadmill (Discover SE3 screen): the treadmill has the standard treadmill data channel, but the open-source app QZ completes a Life Fitness login over Bluetooth first. A guest version of that login was accepted on one treadmill. The notes list distance in metres among the data, but I found no confirmed live gym session. This login was worked out by studying Life Fitness's own app, so I would not copy it without a deliberate decision.
- SE3 HD bike: the data channel is there, but live data was still unconfirmed on 7 December 2026.
- SE4 bike: likely. It offers the standard. One report says a phone must be tapped on the console first, yet the scan shows several Life Fitness machines announcing themselves at once. Whether the tap is always needed is unknown.
- Newer commercial treadmills: unknown.
- For the build: one report says some machines do not announce that they support the standard, while another scan shows one that does. The app should therefore also look for Bluetooth names starting "LF", then check after connecting. Bikes, cross trainers and treadmills share the same style of name, so the player must say which machine it is.
Sources: https://github.com/cagnulein/qdomyos-zwift/pull/4818 ; https://github.com/cagnulein/qdomyos-zwift/pull/5273 ; https://github.com/cagnulein/qdomyos-zwift/blob/master/src/devices/lifefitnesstreadmill/LIFE_FITNESS_95T_PROTOCOL.md ; https://github.com/cagnulein/qdomyos-zwift/pull/6139 ; https://github.com/cagnulein/qdomyos-zwift/pull/5287

3. Precor: ASSUME NO, likely.
- In one July 2024 gym test of a P94 treadmill, a scanner saw no signal from it. The P84/P94 guide mentions Bluetooth only for headphones and heart-rate devices. That is one test and one guide, so it is not proof for every Precor or for newer software.
Sources: https://github.com/cagnulein/qdomyos-zwift/discussions/2432 ; https://broadcastvision.com/wp-content/uploads/2025/09/P84-P94-Consoles-Getting-Started-Guide-2.pdf

4. Technogym: VARIES.
- Skillbike: live power, pedalling rate and resistance worked in one gym test. Distance was not confirmed.
- Skillrun: a scan submitted under that name announces the standard. No live distance was shown.
- Skillrow: connects to the rowing app EXR by Bluetooth, but the page does not say how.
- Excite Run with the Unity screen: a February 2024 log shows a phone app can connect to it, so "closed" was too strong. No usable workout data was shown. Unknown.
Sources: https://github.com/cagnulein/qdomyos-zwift/pull/6031 ; https://github.com/cagnulein/qdomyos-zwift/issues/3097 ; https://exrgame.com/support/technogym ; https://github.com/cagnulein/qdomyos-zwift/issues/2166

5. Matrix: SOME BIKES, likely.
- One gym user got a bike working in November 2025, only by connecting before starting a workout on it. He did not say which figures arrived. Matrix treadmills in gyms are unknown.
Source: https://github.com/cagnulein/qdomyos-zwift/issues/3837

6. Wattbike Pro/Trainer: POWER AND PEDALLING RATE, proven. DISTANCE, assume no.
- Wattbike's own help page says a speed source does not apply. A search summary of its specification sheet lists the common standard, but I did not open that sheet. Any distance would be our estimate and should be labelled as one.
Source: https://support.wattbike.com/en-GB/how-to-connect-your-wattbike-pro-trainer-to-zwift-2477594

### Apple's own gym link (GymKit)
On iOS 27 an iPhone can be held to a compatible machine and records through Apple's Fitness app. I found no way for another app to receive that live feed. That is an absence of evidence, not a statement from Apple.
Source: https://support.apple.com/en-gb/guide/iphone/ajr140mppfx5/27/ios/27

### Gym settings
I found no document naming a setting a gym must switch on. Some machines need an action from the player first: a phone tap, ending the maker's own session, or connecting before pressing Start.

### What the plans do
1. Build Concept2, using its own format first.
2. Build the common standard, and also list machines whose Bluetooth name starts "LF". Distance is only ever read from the machine, never worked out from its speed. Where a machine sends none there is no race, and the distance is typed.
3. Keep typed distance on every machine.
4. Before starting treadmill work, scan one treadmill and one bike in the club with a free Bluetooth scanner, once idle and once moving. Write down the badge, the screen type and whether distance climbs. That settles what the web cannot.

## Telling the player that rest is over

### Recommendation
Build the ordinary notification as the version that must work. Then try iOS 26's scheduled Lock Screen card, and use it only if it passes on a real iPhone. The earlier advice put the scheduled card first. That is too strong, because every successful test I found was on a simulator.

This is close to what plan 11 already says. It uses the card's alert when the app can stay awake to the end of rest, the ordinary notification otherwise, and never both. Its Task 6 already includes a one-hour trial of the scheduled card. I would change one thing: that trial is written for a simulator, and it should finish on a locked physical iPhone.

### Why the app cannot simply do it itself
A lifting workout does not keep the app running once the phone is locked. Plan 11 allows for about 30 seconds awake. A two-minute rest will therefore normally end with the ordinary notification.

### The scheduled card
Proven, from Apple's documentation and the iPhoneOS 27.0 developer kit on this Mac:
- From iOS 26 an app can ask iOS to start a Live Activity (the Lock Screen card) at a set time, and an alert is compulsory. Apple says it starts "even if the app is in the background".
- The request must be made with the app open, or from a button on the card built as a "Live Activity intent".
- It starts a new card. I found no way to schedule a change to the card already showing.
- Scheduled cards count towards the system's limit on cards.
Likely, seen only on simulators:
- It started within about 3 seconds of the set time.
- Cancelling a waiting card stops it. Apple's documentation does not promise this. Every +15, skip, undo and early log depends on it, so test it first.
Unknown:
- Whether it lights a locked iPhone and makes a sound.
- Whether it still starts after the player swipes the app away.
- Whether it obeys the silent switch and Focus, and whether the sound needs notification permission.
- Whether Log set on the new card then works.
- Whether the change from old card to new looks like one card.
Sources: https://developer.apple.com/documentation/activitykit/activity/request(attributes:content:pushtype:style:alertconfiguration:start:) ; https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities ; https://github.com/expo/expo/pull/50248 ; https://github.com/expo/expo/pull/52921

### The countdown card at zero
iOS can mark the card out of date at the end of rest, and the card can then read "Rest over" with no app code running. Do not rely on the timing: one simulator test saw about a minute's delay, and another developer found it too imprecise. It makes no sound. "Rest 0:00" beside the next set must stay a sensible thing to see.
Sources: https://github.com/Real-Solutions-PH/personal-sop/pull/276 ; https://github.com/gadshushan3030/pacebeep/issues/13

### The other routes
- Apple workout session on the iPhone: possible later, not for this. Several developers say it keeps their app running while locked, but I found no plain Apple statement for iPhone. The one physical-phone test I found was in an app with other background permissions, so it does not settle it. One developer also reports card updates being dropped with the screen off, even with the app kept running by audio. It needs Health permission. Sources: https://developer.apple.com/videos/play/wwdc2025/322/ ; https://github.com/cagnulein/qdomyos-zwift/pull/6315
- Apple's alarm feature (AlarmKit): it breaks through silent mode and Focus, and needs its own permission. Too forceful as the default for a rest; reasonable later as an option the player turns on. Source: https://developer.apple.com/videos/play/wwdc2025/230/
- A message from our server: it can change the same card, but needs signal in the gym and a server timer that moves with every change. Not worth it for a time the phone already knows. Source: https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications
- Ordinary notification: iOS holds it, so the app need not be running. It needs normal notification permission and appears as a separate banner. I did not test it after a swipe-away.

### Rules that stop a double alert
1. One voice is chosen for each rest: the card or the notification, never both.
2. Every change (minus 15, plus 15, undo, skip, early log, save, discard) cancels the waiting alert and sets a new one if rest continues.
3. This must also happen when the button is pressed on the locked phone, because the app never "leaves the screen" then.
4. If the player is in the app at zero, cancel the alert and use the in-app cue.
5. On iOS 18 to 25, or if the scheduling request fails, use the ordinary notification.

### The test that decides it (a locked physical iPhone, two-minute rest)
(a) It lights and sounds within 3 seconds of zero. (b) Plus 15 and skip truly cancel the old one. (c) It works after the app is swiped away. (d) Note what it does on silent and in a Focus. (e) Log set works on the new card. (f) The player never sees two confusing cards. If (a), (b), (c), (e) or (f) fails, keep the ordinary notification.
