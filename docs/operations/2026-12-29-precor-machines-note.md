# Precor machines in Train — session note and handover, 29 December 2026

Written at the end of a session for whoever picks this up next, Ollie included. Train is still for the owner alone.

## What this was for

Ollie tried Train (version 63) on real gym machines for the first time. A Concept2 rower joined and worked. His gym's Precor treadmill and Precor bike never appeared in the list, and the only thing that did show was something called "New HIIT Display b5cd0a" that did not answer. He wanted to know why, and whether a machine's own distance can ever drive the race on a Precor.

## What shipped this session

- **PR #796 (draft), branch `claude/sh-train-machines-nearest`.** Train now offers only a machine that is near you and of the right sort. Anything far away or of another kind drops to the bottom of the list as "Further away" or "For something else", and can still be tried by hand. With nothing suitable near, the list says many machines, Precor's among them, share nothing with an app, and what to do instead. One far machine that does not answer is now said to be perhaps somebody else's. A machine that names the common standard only in its advertisement is now heard. This removes the confusing "New HIIT Display" (almost certainly a StairMaster console elsewhere in the room, not Ollie's).
  - Checked: 28 workout-on-a-machine tests, the package tests of the link/list/words/What's-new, and simulator screenshots on iPhone 17 Pro. Not checked: real Bluetooth. The "near" threshold (-75 dBm ~ 2 m) is an estimate, not measured.
  - Roadmap node `sh-train-machines-nearest`, released to `branch`.
- **`docs/research/2026-12-27-gym-machines.md`** updated with the real-machine Precor finding.

## The finding: why the Precor will not connect, and the Concept2 does

- The Concept2 deliberately runs an open Bluetooth data service and announces it. Any app that knows the format can read it; Iron Road already does. The machine is built to be connected to.
- The Precor exposes nothing an app can connect to. Its Bluetooth is for headphones and heart-rate straps, where the console is the listener, not a broadcaster. Confirmed three ways: Precor's own spec and getting-started guide, a 2024 nRF Connect scan of a P94 that heard nothing, and Ollie's own scan today. There is no door to knock on — this is not Iron Road sending the wrong signal.
- The only channel the Precor has is Apple/Samsung GymKit: an NFC tap, then an encrypted Bluetooth link, then an Apple-licensed authentication chip on the machine. Three walls stop an iPhone app imitating the Watch, and **all three are enforced on the phone at runtime, not by App Review or the developer agreement** — so being the sole user of a personal, sideloaded build does not unlock them:
  1. Posing as the NFC tag needs the host-card-emulation entitlement. iOS hard-crashes without it; Apple must grant it to the account; it is EEA-only, and the UK is not in the EEA, so it is not even offered to a UK developer account.
  2. The out-of-band pairing GymKit uses has no CoreBluetooth API at all. Nothing to self-grant.
  3. The machine checks an Apple-authentication response the app cannot produce.
- Reading the machine's distance back through Apple Health does **not** give a live race: Watch-to-iPhone Health sync lags minutes and arrives in multi-minute blocks, and a GymKit bike's distance is stored only as end-of-workout metadata (`HKMetadataKeyIndoorBikeDistance` / `HKMetadataKeyCrossTrainerDistance`), not as readings along the way.

## Open avenue, low priority, personal tinkering only

On his own kit Ollie could legally capture and decrypt his own Watch's GymKit session (Apple's Bluetooth debug profile + PacketLogger pull the keys) and document the telemetry format — genuinely unexplored ground. But the iPhone still cannot be the Watch (walls above). The only shape that could use such a capture is a **separate hardware bridge** (an ESP32-type device posing as a Watch to the Precor and re-emitting the distance as plain open Bluetooth that Iron Road reads), and that still meets the authentication chip — which the public research only *assumes* is mandatory, so there is a real unknown. It is a hardware side-project, not an Iron Road change. Do not bet the treadmill race on it.

## Next steps, decided direction, in order

1. **Belt-speed treadmill race — build first.** The player sets the belt speed in Iron Road and taps +/- when they change it; distance = speed x time, live, driving the runner, ghost and medals. No connection, works on any treadmill, gives Ollie the live race he wanted. Weak point: forgetting to tap after a speed change. Relevant existing code: `StepDistanceSource` and `RaceDistanceSource` are the pattern to follow for a new distance source; `RunBody.isEstimate` already marks a distance the player can correct at the finish.
2. **Finish photo.** One picture of the console's summary screen; read the distance and time (and watts if shown) to correct the total. Works on any machine, any make. For the bike, reading average watts earns full XP instead of the half-pay default (`asksWatts` / `isPaidByPower` in `LiveRun`).
3. **Bike live race via pedal-cadence counting** (iPhone in pocket, or a BLE cadence sensor) — a trial, uncertain, only after 1 and 2. Resistance is the known weakness: a harder gear at the same cadence would not show as faster.
- Small separate fix: Iron Road does not read a GymKit bike's distance from finished Health workouts (it is in metadata, not `totalDistance`). Reading it would put the right distance in the log; no XP change. Low effort. See `HealthWorkoutMapping.workout(from:)`.
- Open research thread (Ollie, 29 Dec): which commercial treadmill/bike brands *broadcast* their data over Bluetooth (FTMS) the way the Concept2 does, rather than listening — so Iron Road just works. See the research note alongside this one.

## Retro — what to do differently

- I dismissed the Apple-Health-live-distance idea too fast at first, then had to walk it back after checking. Check before ruling out.
- I leaned on "App Review" and "the developer agreement" as blockers; for a personal sideloaded build neither applies, and Ollie was right to push on it. The real blockers are the on-device entitlement/API/auth walls. Separate "cannot ship globally" from "cannot build at all" next time.
- The honest conclusion held up under three rounds of pushback, but only after the framing was corrected. Lead with the on-device, runtime-enforced walls, not the policy ones.
