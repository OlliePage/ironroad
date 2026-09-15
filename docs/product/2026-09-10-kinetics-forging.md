# Kinetics forging — accepted conversion

**Date:** 2026-09-10. **Status:** accepted design; not implemented or deployed.
**Roadmap:** `pr-kinetics-conversion-contract`.

## Locked decision

**4,000 eligible workout XP forges one Kinetic.** The rate stays fixed across
levels, equipment and lifetime coins forged. Workout XP across all skills feeds
one shared forge. All XP remains in the skills: forging never deducts skill XP.
Equipment that increases eligible workout XP also increases forging.

Partial progress carries forward across workouts:

```text
forgeInput = previousRemainderXP + eligibleWorkoutXP
kineticsForged = floor(forgeInput / 4000)
nextRemainderXP = forgeInput - kineticsForged * 4000
```

For nonnegative eligible input, the remainder is at least zero and below 4,000.
Count the canonical workout sum once, not both that sum and its skill breakdown.

| Starting remainder | Workout XP | Coins forged | Remainder |
|---|---|---|---|
| 0 | 26,000 | 6 | 2,000 |
| 2,000 | 26,000 | 7 | 0 |
| 0 | 3,999 | 0 | 3,999 |
| 3,999 | 1 | 1 | 0 |

The pacing reference is **5–10 Kinetics for a typical hour-long workout with
starting equipment**: roughly 20,000–40,000 eligible XP at this conversion.
Duration is a calibration reference, not an hourly award, minimum or cap.
The user's reported 26,000-XP workout averages 6.5 coins when repeated; this is
an illustrative user-supplied input, not a new production readback.

## Progression and tighter loop

Earning, banking and the forging celebration belong in the existing workout-to-
level loop while the full world and its art are developed. The sequence is
workout → XP → forged Kinetics, banked for future play. Later equipment and
harder encounters can cost more Kinetics; exact world prices remain open.
The conversion itself does not become more expensive over time.

The [forge storyboard](../../design/concepts/kinetics/README.md) preserves the
count-up → pour → hammer → bank presentation. Its **100 XP per coin** and
**2,460 XP → 24 coins** examples are superseded by this 4,000-XP rule. Preserve
that historical image as an art reference, not a mechanics specification.

## Precedence and remaining work

This is the next-version forging conversion authority, replacing older Move
Points conversion proposals for this design. It does not alter live scoring,
balances or historical awards. No retrospective minting is authorised here.

The equipment-led progression amendment still requests lower starting XP.
Calibration must report coins per workout at the locked 4,000 rate for starting,
intermediate and advanced equipment. Disclose conflicts with the 5–10 target;
do not silently retune the conversion to compensate. A change to the rate needs
a new user decision.

Runtime work must still specify eligible canonical workout-award components
(including PB/bonus treatment), numeric precision, corrections/deletions,
idempotent minting, atomic balance/remainder storage, shared device receipts,
and the explicit cutover/legacy-balance policy. Existing skill totals and
non-workout grants must not become fresh workout input. These implementation
contracts remain open; **the 4,000 rate is settled**.
