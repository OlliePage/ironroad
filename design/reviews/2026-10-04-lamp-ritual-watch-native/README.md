# Lamp ritual on Apple Watch: native simulator captures

Captured 2026-10-04 on the Apple Watch Ultra 3 (49mm) simulator (watchOS 26.5) from the Debug build of the `IronroadWatch`
scheme, after merging `claude/lamp-ritual-watch` into `claude/lamp-ritual-design` and applying the hold-gesture fix in
`Apps/watchOS/WatchLampRitualScreen.swift`. These are review evidence, not device acceptance: physical Apple Watch Ultra
(first generation) and iPhone acceptance has not been done.

`comparison.png` places each approved Watch frame
(`design/concepts/items/2026-10-03-lamp-ritual/lamp-ritual-watch-W1..W4-*.png`) beside its native capture, labelled
Approved and Built.

## Since 27 December 2026

The Watch sends a rub itself, so the iPhone relay and `--watch-lamp-ritual-review-away` are gone. The fake now stands
in for the server. To see W4 today, set `IRONROAD_LAMP_REVIEW_NOT_SENT` to a case of `WatchNotSent`, such as
`noSignal`: with `simctl launch`, put `SIMCTL_CHILD_` in front of the name.

## Review data

`--watch-master-proof inventory` seeds a bag with three of each lamp grade (`WatchMasterProof.swift`).
`--watch-lamp-ritual-review` swaps the iPhone relay for a fake that answers after 500 ms with a reply priced by the
real lamp rule from the review skill levels (Quads 27, close to level 28). `--watch-lamp-ritual-review-away` makes that
fake throw `phoneUnavailable` before anything is sent, which is the same error the real relay throws when the iPhone is
unreachable.

| File | State |
| --- | --- |
| `watch-w1-choose.png` | Lesser Lamp x3, Quads 27 first (it levels up), +22 XP and level up!, Hold to rub |
| `watch-w2-hold.png` | About half a second into a held press: gold fill part way across Rubbing... |
| `watch-w3-reward.png` | After a full one-second hold: ring around Quads, +22 XP, Quads reached level 28, Rub another |
| `watch-w4-phone-away.png` | Phone-away review path: Bring your iPhone closer., Your lamp is safe and hasn't been rubbed., Try again |

## Hold behaviour checked

A 0.4 s press on Hold to rub sent nothing: the screen stayed on W1 with Lesser Lamp x3. A 1.5 s press reached the W3
reward. In one of three 1.5 s presses, started about a second after the lamp screen was pushed, the press did not
register at all (no fill, nothing sent); the same press started after the screen had settled worked each time.

## Remaining differences from the approved frames

| Frame | Difference | Reason |
| --- | --- | --- |
| All | The title row carries the system back button and the clock beside the lamp name | watchOS draws both; the render omits them |
| W1, W2 | +22 XP where the render shows +412 XP | Demo data: the render's numbers are illustrative; one Lesser Lamp pays 2% of level 27's cost under the real rule |
| W3 | +22 XP where the render shows +412 XP | Same |
| W4 | "Bring your iPhone closer." breaks after "your" rather than after "iPhone" | Narrower title width beside the clock |
| W1 | Skill order under the Digital Crown (level-ups first) was not exercised | The Digital Crown cannot be turned from the simulator tooling used here |

## Regenerating

```sh
S=<scratch dir>
U=<Apple Watch Ultra simulator id>
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination id=$U -derivedDataPath $S/DerivedData-watch \
  CODE_SIGNING_ALLOWED=NO build
xcrun simctl install $U $S/DerivedData-watch/Build/Products/Debug-watchsimulator/Ironroad.app
xcrun simctl launch $U uk.co.ollie.ironroad.watch --watch-master-proof inventory --watch-lamp-ritual-review
```

Tap the Lesser Lamp (top-left slot) and capture W1 with `xcrun simctl io $U screenshot <file>`. Wait for the screen to
settle, press and hold Hold to rub for 1.5 s while taking screenshots every 0.35 s from another shell; the second shot
is W2 and a shot after the press is W3. For W4, terminate the app and launch it again with
`--watch-lamp-ritual-review-away` added, open the lamp and hold (since 27 December 2026, see below). `simctl io` could not write directly to the external
SSD from this session, so shots were taken to a temporary folder and copied here. `comparison.png` is built with Python
and Pillow: each approved frame and capture scaled to 800 px high, side by side, four pairs on one sheet.
