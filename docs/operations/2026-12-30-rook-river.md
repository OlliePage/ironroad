# Rowing with Rook on iPad, iPhone and Watch

The iPhone or iPad pairs with the rower and records the workout. A paired Watch can show the target and previous time before the first stroke. The recording device owns the clock, the draft and the single save. A Watch with no recorder cannot pair with a rowing machine on its own yet.

## Choosing the recorder

Use one recorder. [Concept2’s PM5 guidance](https://www.concept2.com/support/monitors/pm5/troubleshooting) under errors 396 and 22291 warns that competing recording apps can interfere. Close ErgData before joining from Ironroad. Pair the PM5 inside Ironroad on the device keeping the workout. A heart strap can feed the PM5 separately.

On iPadOS 26 or later the iPad can use the machine directly, including without a nearby iPhone. Set up a distance row and pick the earlier effort there. The machine supplies distance and stroke rate. The app prefers fresh wearable readings, with the machine pulse available as a fallback. A live pulse and a known maximum are needed for the zone graph.

For an iPad recording with the Watch as the main display, complete the key handoff first. The iPad creates a key, iCloud Keychain carries it to the player's iPhone, and the iPhone hands it to the Watch. Open Ironroad on the Watch at the machine. The direct Bluetooth link uses Ironroad’s service on iPad. It leaves the PM5 connection with the iPad. With the iPhone away, keep the iPad in Bluetooth range of both the Watch and PM5. The iPad keeps the draft and handles Save, including retry after a network outage.

The recording device identifies itself on a new invitation. A phone relaying an iPad invitation preserves the iPad identity. Older invitations can omit it. Never infer a phone recording from a relay alone.

A direct Watch-to-PM5 connection is technically plausible. [Apple documents BLE connections on watchOS](https://developer.apple.com/videos/play/wwdc2021/10005/) and [Brisaloca describes this combination](https://apps.apple.com/us/app/brisaloca-rowing/id6817373000). Ironroad's standalone Watch workout picker currently offers running and walking. A Watch-only row still needs a machine connection, real readings, reconnection and a single saved workout verified with hardware.

## Starting from Watch

Choose a distance and pair the machine on the recording device. Start on Watch becomes available when a Watch connects, even if the machine joined first. On iPad, a paired iPhone can relay the invitation when there is no direct Watch connection. The phone alone does not mean the Watch is connected.

The invitation has an ID. A different target, a different ghost, leaving setup or losing the machine cancels it. Start checks the same invitation and machine again after permission prompts. The clock starts with the row. Time spent deciding on the invitation does not count.

## What the branch checks

- Seven core checks cover the race and the exchange of Watch commands. The receiving device checks the player, row, phase, clock and age of each command.
- The Watch simulator passed 31 session checks. The seven rowing views use the existing boat artwork. The native captures are layout evidence, with no sign-off on a new portrait or rowing animation.
- The iPhone simulator passed four distinct recorder and connection checks. One follows Rook on a scripted rowing machine. Two cover a late iPhone relay and a direct Watch connection taking priority. The fourth cancels an invitation during preparation and then starts a new row. A 25-second wait does not count. After 60 active seconds and 240 m, two offline Save commands leave one queued workout and a cleared draft. The test server receives one submission after reconnection.
- Both native journeys passed on an iPhone 17 Pro and an 11-inch iPad Pro in landscape. The iPhone win led to Save, View rewards and the XP total. The iPad loss kept the 4-second personal best on the left and showed the XP breakdown on the right after Save. Both used simulated results.
- In the iPad simulator the three recorder checks and the rotation and live zone check passed. At 158 bpm, Zone 4 advanced from 0:24 to 0:35 while the other four times held. A scripted Watch start identified the iPad on both sizes. The Watch zone navigation check passed.
- On 40 mm and 46 mm Watch simulators the result opened the figures after a win and after a loss. Back to finish restored Save workout. Cancelling Discard kept the row. Both test results include a launch warning about an invalid frame dimension. There is no source location in the warning. The reviewed captures show both boats and the controls. Check launch on a physical Watch.
- After the wide iPad lane adjustment, the rotation and zone check passed again. The ghost sat under the 43 m label. Zone 4 advanced from 0:17 to 0:21. Xcode also reported a state change during a view update. Earlier simulator runs reported the same warning, without a source location.
- A physical rower and Watch still need the handoff checks below. A simulated receipt can show the layout. Only the server can confirm what the player earned.

## Reviewing the native screens

Run `TrainRunTests/testSavingARivalRowReachesWorkoutRewards` on a phone and a landscape iPad. The test follows the page from the result through Save to the XP total. The phone uses the win and the iPad uses the loss. The separate offline recorder test checks how many submissions reach the server.

For a visual check, follow the previous effort from a slow opening to a tie at halfway. On the phone the portrait sits beside the view switch. The ghost, Rook and the traveller should be distinguishable at the tie. When the boats separate, read each gap beside its boat. The iPhone gives the river and figures the space from the ghost graph. Solo pace, pause and map views keep their usual controls. Landscape iPad retains its chart and pace caption, with the current gap shown only on the river.

On iPhone and iPad with a fresh pulse and a known heart zone, check that all five times fit and the highlighted zone follows the pulse. At the scripted arrival Zone 3 is active. At 3,458 m the longest bar still belongs to Zone 3, but Zone 4 is active. Play the race forward and check that Zone 4 time changes while the other clocks stay still. A lost Watch keeps its connection notice and a missing reading never supplies a guessed zone. The larger XP figure uses the existing forecast.

In a disposable simulator test, the Row and PadRow fixtures take the rival scenes arrival, race, win and loss. For finishes, add the existing `--ironroad-race-plays` argument so the button guard can advance beyond the instant the controls appear. Keep the guard in the app. Confirm that Save disappears and the saved result arrives. A tap by itself is insufficient.

Check the iPad in both orientations. In the wide layout the five times sit under the river. Keep the split chart and the Finish control in view when rotating. At 3,458 m the ghost should sit below the 43 m label with water between the hull and the bank.

Capture the entire iPad screen after rotation with `XCUIScreen.main.screenshot()`. Read the image orientation when checking dimensions. A landscape app frame alone can still produce a cropped attachment.

On the Watch simulator, check both the 40 mm and 46 mm screens. Use `--ironroad-train-state` with `WatchRiverRivalControls`, `WatchRiverRivalNumbers` and `WatchRiverRivalFinish`. The fixtures supply the readings. The clock at the top right belongs to watchOS.

- On Controls, Pause and Finish should be reachable without scrolling.
- On Numbers, read the distance and pulse separately. Rook is 3 m ahead and Last time is 43 m back.
- On the river, tap Zones or swipe up. Check the five times against Watch readings. Swipe down to return. A stale pulse must never imply a current zone.
- On Finish, read who won above the two boats. The leading boat should match the verdict even after the last live pace expires. A tie goes to Rook. A solo row has one boat and no verdict against Rook.
- Tap the result beside the information icon to check distance, active time and any pending XP. Choose Back to finish to return to the crossing. The result button stays below the system clock and outside the live swipe gestures. The time advantage includes pauses, so it can differ from a comparison of active times.
- Save workout sends the request to the recording device. Keep going reopens the row. The bin asks before discarding. No reward is confirmed here.

## Checks before release

- With a joined rower and a distance target, choose Start on Watch. Cancel once, then offer the row again. Check that the previous invitation cannot start it, and that waiting on the start screen adds no time to the race.
- With a comparable previous effort, check a quiet race and one with Rook at halfway. The ghost keeps its own split. The optional rival changes neither the player's XP nor the original ghost result.
- Compare the gap, pace and strokes per minute with the connected machine. Swipe from the river to the controls or the figures. Pause, resume and finish. Try Keep going and finish a second time.
- Check Discard asks for confirmation. With no network, save a row from the Watch and press Save again. Verify one queued row on the recording device and one entry in the Log after reconnecting. Check a stale message or a different player cannot act on a new row.
- Repeat with iPhone, iPad connected directly to Watch and iPad using iPhone as relay. A simulated reading can check layout and a scripted machine can check the recorder. Neither proves a physical pairing.

## Returning a lost pair of gauntlets

QA and production use the same stores. No environment switch is required. A clear qualifying win
returns the original pair. There is no second loot roll or extra XP. The usual one-in-four invitation,
weekly limit and previous wager loss make this uncommon. Other players keep ordinary rowing encounters.

### Repeatable QA check

Run the `SQLiteRowRivalEvidenceTests` suite in the normal package tests. Its `rowReturn` case starts
with an isolated player, accepts a wager, settles the loss and records a previous row. It reserves
a visit through the authenticated meeting route, saves a winning machine track twice and reads the
receipt with a fresh router. Expect exactly one pair in the bag, none on Rook and no new return offer.
The same suite covers a normal race without a loss, a lost race, an offline save, a mismatched
meeting and another account. No live player data or random wait for an invitation is necessary.

### What to check on a device

- Start with a private active rival and an available weekly visit. The player must have lost Stoker’s Gauntlets
  through an accepted equipment wager. Rook must still have that exact pair, with no stake in progress and
  none in the player’s bag. An old pair without a recorded loss identity is ineligible.
- On an invited indoor machine row, the recorder waits for distance before asking for a visit.
  The server checks the earlier row and freezes the target, ghost speed, pace factor and eligible copy.
  A repeat with the same recorder ID gets the original draw. A changed ghost or target is refused.
- Only the recorder sends the meeting ID, alongside the saved track after an observed win.
  The first accepted upload decides the race using both players’ crossing bounds and time spent paused.
  A local win too close to verify from ten-second samples earns no item. A missing or late visit, a loss,
  a second copy in the bag or a new stake cannot take equipment from the player.
- The transfer, the outcome and the saved track share one transaction. Repeat uploads cannot pay again.
  The Watch keeps a short list of pending row IDs per account, checks after the companion session ends
  and retries on wake or reconnection. It reads `GET /rival/rowing/{runID}/receipt` with its read credential.
  A return is shown only for that player and row. Discarded finishes expire from the queue after seven days.

### Physical checks and evidence limits

The server compares the app’s saved evidence. The PM5 does not sign it. The recorder is still an iPhone or iPad.
A Watch that missed the finish message has no queued receipt to read, though the bag keeps any confirmed return.
Test pairing, disconnection during save, identity changes and reconnection with a physical rower.
Record the recorder, Watch size and app build alongside the result. A simulator or a local receipt replay
does not establish a physical pairing. Check the bag after reconnecting and confirm that a repeated
save cannot return a second pair.
