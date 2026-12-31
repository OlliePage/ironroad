# Workout Kinetics review

31 December 2026 · Stacked on the [unified workout branch](https://github.com/OlliePage/ironroad/pull/853).

This replaces the provisional pricing in the [first service draft](2026-12-30-rook-stakes.md) and the visible running opponent in the [original rehearsal](2026-12-30-rook-offer.md). It covers saved lifting routines only. Production supplies no wager store. Only a Debug iOS client with the local wager option and a loopback service can ask for terms. No visitor, gear, season or racing probability enters this calculation.

## What a return means

At 40% decisive wins, four wins pay 28 and six defeats cost 24. That leaves 4 per ten decisive contests, or 0.4 per contest before bonuses. A draw costs neither player anything. With 10% draws the mean per accepted, completed contest would be 0.36. A single defeat can still cost the full stake.

| Conservative decisive chance | Player risks | Base net win | Rook reserves | Base mean per decisive match |
| --- | ---: | ---: | ---: | ---: |
| 20% | 2 | 9 | 11 | 0.20 |
| 30% | 3 | 8 | 10 | 0.30 |
| 40% | 4 | 7 | 9 | 0.40 |
| 50% | 4 | 5 | 7 | 0.50 |

For a whole percentage p and risk r, the net win is the greater of r + 1 and ceil(110r / p) − r. Thus p × win − (100 − p) × r is at least 10r. Only a win adds the larger qualifying bonus. The agreed last-time XP sets the thresholds, rounded up to a whole point. A baseline of 101 requires 107 for +1 and 112 for +2.

## How the server prices a routine

- Lock the planned working rows against the latest corresponding normal sets, with their exercise IDs, positions and scoring figures. Price each set separately with the same rounding, scoring engine, reference date and legal faces as RivalMatch.
- For each lift, reprice the corresponding rows from two earlier logged sessions on the frozen figures. Use the lowest of the three totals for that lift. Sum those minima to model a conservative repeat. The improvement target remains the most recent total across the agreed slots.
- On a Normal die with n faces, three of the four selectors take the first roll and one takes the larger of two. Zero-based face i has weight (3n + 2i + 1) / (4n²). Convolve the independent dice by score. Sum the mass below the conservative repeat and divide by the mass outside the tie. Round the win and tie masses down, the divisor up and the displayed percentage down. No random sample chooses the price.
- Keep the draw private. Only acceptance samples the frozen dice. The saved server snapshot holds the opponent total through retries. No future lifts or live lead leave the server. After personal forging the receipt shows match XP, any bonus and both wallet movements.

## Review assumptions and restrictions

[ASSUMPTION] A repeat is plausible when the latest lift is at most 28 days old, two earlier sessions fall within 42 days at least 12 hours apart and both reprice within 4% of the latest lift. Each last set must be near the recorded strength peak. These are provisional screens for missing history, outliers and deliberate reductions. Sustained under-reporting and fabricated repetitions cannot be excluded. The model measures the dice at a fixed effort. It cannot predict what someone will do today.

[ASSUMPTION] Limit the pilot to 2–24 slots with at least four distinct legal faces on each, support on either side of last time, bounded score distributions, fewer than 25% draws and a conservative chance from 20% to 70%. Risk rises by one for each ten percentage points and stops at four. Unsupported, unstable and unfunded matches stay free. The client requires consent before any logged set, so a routine already under way, including a logged warm-up, can only continue free.

[ASSUMPTION] One funded acceptance per player per rolling day, with fresh evidence for every lift after the previous acceptance. Changing the workout UUID, waiting out a draw or deleting a result cannot reset this limit. Declining makes no draw. An unanswered quote expires after five minutes. An abandoned acceptance releases both holds after 24 hours. A timely submission keeps both holds until the terminal writer runs. An interrupted decision resumes by the original ID, account, slots and terms.

The player reserves the downside. Rook reserves the base win plus two and has no other spending path. The unique open wager prevents a second reservation. Underfunding at acceptance or settlement voids the contract. A missing forge also voids it. One signed transfer moves equal and opposite thousandths once, after both personal forges. Corrections can move the underlying balance below zero. They cannot reverse or duplicate a settled transfer. Deletion blocks pending settlement and scrubs finished details while preserving the ledger key. The migration keeps old accepted terms and completed transfers, and voids outstanding unaccepted legacy offers.

## Before any activation

Validate the repeat model and rejection rate on held-out histories. Check Rook’s practice earnings and reserve depletion under the proposed invitation cap. At 40% he loses an expected 40 Kinetics per hundred decisive matches before bonuses and his own forging. There is no practice scheduler or top-up here. Agree a recovery path for a submission that never finalises, verify multi-device and physical-device behaviour, and rehearse migration and rollback with outstanding holds. A self-reported log cannot prove when the first set was physically performed.

## Review evidence

An independent run of the Swift pricing functions checked 51,000 price and baseline combinations, 204,000 threshold boundaries and a two-set distribution against 10,000 exhaustive outcomes at 18 targets. SQLite accepted or rejected 5,355 combinations of status and signed transfer as expected, preserving an older hold and transfer. The four changed iOS sources passed type-checking against the iPhone SDK. Art validation passed. This review used synthetic data and no simulator.

The focused Swift run passed 18 tests across four suites. The ten-set fixture quoted 31% of decisive matches. It produced 9,339 wins across 30,000 seeded trials including draws and passed the decisive-rate check. The HTTP fixture used an isolated database and exercised disabled routes, an underfunded opponent, consent, recovery and settlement after forging. The accounting tests also forced a known opponent score to check all three outcomes deterministically.
