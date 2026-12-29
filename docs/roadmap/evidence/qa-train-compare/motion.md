# Train's motion beside its boards, slices 1 to 3

Read at `852df9a49` (`claude/pl-train-tonight`), 28 December 2026. The 88 accepted screens of these slices come from 73 boards.
40 of the 73 have motion rules in their files, though some never play them. The iPad's finish boards (`PadFinish`, `PadRush` and the like) are stills, and the app
gives them the iPhone's numbers.

**Nothing has moved.** The numbers in Hit, Pour, Plan, Road and Hold were compared with the same files at the commits the verdicts
name, wherever the file was there already, and the animation lines of the lift, finish, rest and hold screens with commits from
the same day. No number of an accepted screen was changed or lost since. The pill came later and has only its board to be held to.

**Two curves were never the board's** (rows 6 and 27). Both are small. They were mended after this reading, in ff3e55720, as written at the foot. Nothing has been built or run with them yet.

This is a reading of the code and the boards. Nothing was built, run or filmed for it.

- *same*: the same number, and the same curve to within 7 in 100 of the way (the code writes CSS's `ease-out` as `1 - (1 - x)²`).
- *near*: the same length, with another curve or moment that the contract's words allow.
- *decided*: not the board's number, because the contract or a plan says otherwise.
- *not*: differs, with no decision behind it.

Files: **Hit** `Apps/Shared/Orchestration/LiveWorkoutPresentation.swift` · **Pill** `Apps/Shared/Orchestration/RecordPopUpTimeline.swift` ·
**Workout** `Apps/iOS/Train/LiveWorkoutScreen.swift` · **Rest** `Apps/iOS/Train/RestRoadScreen.swift` ·
**Road** `Sources/IronroadCore/Train/RestRoad.swift` · **Plan** `Sources/IronroadCore/Train/WorkoutPourPlan.swift` ·
**Pour** `Apps/iOS/Train/WorkoutPourPieces.swift` · **PourPage** `Apps/iOS/Train/WorkoutPourScreen.swift` ·
**Hold** `Sources/IronroadCore/Train/HoldClock.swift`

## A set is logged: Main, Hit, Kind, Load, PadSet

| # | What moves | Board | Code | Where | Same? |
|---|---|---|---|---|---|
| 1 | The XP's plate, from tap to gone | 1.05 s | 1.05 s | Hit 321 | same |
| 2 | Its path: up 6 points and faded in by 10%, 34 points under the total at 78%, then in and out of sight | 6, 34, 10%, 78%, `cubic-bezier(.45,.05,.4,1)` between | the same five | Hit 335 to 339 | same; the first tenth is even, 1 point off at most |
| 3 | The total waits | 0.89 s | 0.89 s | Hit 323 | same |
| 4 | It counts up | 9 steps of 42 ms | 9 of 42 ms | Hit 324, 325 | same |
| 5 | It swells | 0.42 s, 1.13 at 35%, from 100% 60% | 0.42 s, 1.13 at 35%, from 1, 0.6 | Hit 330, 358, 359; `SessionRoad.swift` 103 | same |
| 6 | It settles again, the other 65% | ease-out: fast, then slow | slow, then fast: at 1.15 s 1.108 for 1.054 | Hit 358, 359 | **not** |
| 7 | The new row's green | 0.9 s ease-out, #3F9A58 to #1B3421 | 0.9 s, the same two | Hit 329, 364; `SetTableSizes.swift` 132, 133 | same |
| 8 | The bar under the total | 0.6 s, begun again at each step of the count, so about 1 s in all | 0.6 s, once | Hit 328; Workout 103 | near: the contract says "about 0.6 seconds" |
| 9 | The chest's ring turns green | as the count ends, 1.27 s | from 0.89 s, with the bar | Workout 102, 103 | near: the contract says "only after the plate has reached the total" |
| 10 | The rest road opens, after the tap | 2 s, or 4.7 s with a record | 2 s, or 1.06 + 3 + 0.64 = 4.7 s | Road 11; Pill 6, 8, 12 | same |
| 11 | START and the other gold buttons, pressed | 2 points down | 2 points | `TrainScreen.swift` 93 | same |

## The strip of counts: every board of a set

| # | What moves | Board | Code | Where | Same? |
|---|---|---|---|---|---|
| 12 | It slides in | 150 points, 0.52 s, `1 - (1 - k)³` | 150, 0.52 s, `(.22,.61,.36,1)` | `RepStrip.swift` 23, 29; Hit 375 | same |
| 13 | The very first one on a page | 0.75 s | 0.52 s | the same | decided: `numbers-roll-in` of Main says still at 520 ms |
| 14 | It settles after a swipe | 0.42 s | iOS's own scrolling, on to a whole cell | `RepStrip.swift` 94, 160 | decided: `strip-swipes` of Main asks only for the whole cell |

## The record's pill: drawn by the same boards, judged with slice 4

| # | What moves | Board | Code | Where | Same? |
|---|---|---|---|---|---|
| 15 | Starts after the tap, and stays | 1.06 s, 3 s | 1.06 s, 3 s | Pill 8, 6 | same |
| 16 | In, and out | 140 points, 0.32 s ease-out; from 2.74 s, 0.26 s ease-in | the same | Pill 16, 17; `RecordPopUp.swift` 70 | same |
| 17 | The light's lap | from 0.3 s, 1.35 s, `(.5,.05,.35,1)` | the same | Pill 22, 23 | same |
| 18 | The gold edge fades | from 2.15 s, 0.55 s ease-out | the same | Pill 28 | same |
| 19 | The glow | from 1.6 s, 0.75 s, 0.85 at 25% | the same | Pill 38; `RecordPopUp.swift` 80 | same |
| 20 | The spark: 0.1, 1.15, 0.9, 0.2 at 0, 30, 55, 100% | from 1.58 s, 0.6 s | the same | Pill 33, 34 | same |
| 21 | Its six squares | from 1.62 s, 0.62 s, `(.1,.7,.4,1)`, to six places | the same, the same six | Pill 44, 45; `RecordPopUp.swift` | same |
| 22 | The rosette's jump | from 1.6 s, 0.5 s, 1.22 and -7° at 35% | the same | Pill 40; `RecordPopUp.swift` | same |

## A panel from the foot: Kind, FinishDiscard, FinishTwice

| # | What moves | Board | Code | Where | Same? |
|---|---|---|---|---|---|
| 23 | It rises | 390 points, 0.26 s ease-out | 0.26 s ease-out, from out of sight (390 in a photograph) | Hit 382, 383; Workout 679, 684; `FinishWorkoutScreen.swift` 334, 342 | same |

The two boards of the finish are stills. Their 0.26 s is the contract's.

## The pour: Save, Finish, RushDone, RushNine

| # | What moves | Board | Code | Where | Same? |
|---|---|---|---|---|---|
| 24 | A skill fills, and a banner stays | 24 and 40 steps of 50 ms: 1.2 s, 2 s | 1.2 s, 2 s | Plan 39, 40 | same |
| 25 | Before the first skill | nothing | 0.3 s | Plan 38 | decided: plan 2, "Times" (line 253) |
| 26 | The banner slides | 0.3 s ease-out, from 140 points up | 0.3 s ease-out, from 200 | Pour 203, 210; PourPage 213 | time same; way decided: at 140 its foot still shows, and `banner-motion` wants it above the edge |
| 27 | Two rings from the skill's icon, 0.7 s each, 22 points out | ease-out: fast, then slow | even: up to 4 points behind | Pour 204, 205, 216, 217 | time and size same, curve **not** |
| 28 | Ten gold squares | 0.7 s even, 0.07 s apart, seen from 15% to 85% | the same, the same ten places | Pour 205, 222 to 226, 235, 236 | same |

More skills than fit in 7.7 s are shortened together (plan 2). Push A takes 7.6 s, as on its board, and is not.

## Rest: RestRoad and its variants, PadRest and its variants, PadSet

| # | What moves | Board | Code | Where | Same? |
|---|---|---|---|---|---|
| 29 | The road fades in | 0.7 s ease-out | 0.7 s ease-out | `TrainPlace.swift` 129, 131 | same |
| 30 | The words come | after 8 s; 0.9 s, `(.2,.8,.2,1)`, from a screen's width | the same | Road 12; Rest 129, 130 | same |
| 31 | They go | with 22 s left; 0.5 s, CSS `ease` | with 22 s left; 0.5 s, `easeOut` | Road 12; Rest 139 | near: at most 0.06 s apart |
| 32 | The light | nine steps, each faded in for 0.5 s | two paintings mixed by the clock, so it never stands still | Road, `blend`; `RestRoadScene.swift` | decided: plan 3 (line 204), accepted in `dawn-moves` |
| 33 | The light after -15 or +15 | 0.5 s even | 0.5 s ease-in-out | Rest 27; `PadTrainRest.swift` 24 | near |
| 34 | "Ready", then the sets (iPad) | 2 s | 2 s | Road 11 | same |

## Holds: Holding and its variants, Stretch

| # | What moves | Board | Code | Where | Same? |
|---|---|---|---|---|---|
| 35 | The ring fills | evenly, a tenth of a second at a time | evenly, at every frame | Hold, `phase`; `HoldRing.swift` 233 | same |
| 36 | "+130 XP" as the ring closes | 1.5 s | not there | | decided: `logs-itself` of Stretch, the set logs and its row flashes green |

## The two mends

Neither can change a figure or a length. The first makes Hit's `total-waits` truer, which wants the total "at normal size" at
1,270 ms: it was 1.035 there and is now 1.003. By hand, the tests of `swell` hold with it. The second has no test.

```diff
--- Apps/Shared/Orchestration/LiveWorkoutPresentation.swift, SetHitMotion.swell
-        let up = part < 0.35 ? part / 0.35 : 1 - (part - 0.35) / 0.65
-        return 1 + 0.13 * up * (2 - up)
+        // Both ways it begins fast and ends slowly, so it has settled as the count ends.
+        let left = part < 0.35 ? 1 - part / 0.35 : 1 - (part - 0.35) / 0.65
+        return 1 + 0.13 * (part < 0.35 ? 1 - left * left : left * left)

--- Apps/iOS/Train/WorkoutPourPieces.swift, PourMotion.ring
-        let part = elapsed.truncatingRemainder(dividingBy: ringTime) / ringTime
-        return (part, 1 - part)
+        // It bursts out and slows down, as the board's does.
+        let left = 1 - elapsed.truncatingRemainder(dividingBy: ringTime) / ringTime
+        return (1 - left * left, left * left)
```
