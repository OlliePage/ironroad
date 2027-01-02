# Workout Kinetics review

31 December 2026 · Stacked on the [unified workout branch](https://github.com/OlliePage/ironroad/pull/853).

This replaces the provisional pricing in the [first service draft](2026-12-30-rook-stakes.md) and the visible running opponent in the [original rehearsal](2026-12-30-rook-offer.md). It covers saved lifting routines only. The release server registers the SQLite store with the lifting routes. The iPhone and iPad use the configured HTTPS service without a launch option. This supersedes the earlier local-only rehearsal instructions. No visitor, gear, season or racing probability enters this calculation.

## Finding a match after release

1. Activate your rival in Friends. The Season page explains workout wagers and shows the weekly meeting count. Leave room for a meeting this week. Start a saved weighted routine in Train with three recent comparable performances for every lift. Use a connected iPhone or iPad.
2. Before logging any set, including a warm-up, look for the offer. If the rival has joined and both balances and the workout qualify, the card gives the base win, loss, improvement targets and odds. Paid matches always use Normal dice, whatever your season difficulty.
3. Tap Stake to accept within five minutes. No wager leaves the free invitation available on a working set, including the separate gear choice where eligible. An ineligible match stays free. Visitor challenges cannot supply a paid invitation.
4. Log the agreed sets and send the workout within 24 hours. After forging, read the receipt. If the connection drops after consent, retry on the same account to recover the original decision.

The server requires an active private rival and an unstaked meeting for this account, routine and workout ID within five minutes at both offer and acceptance. Free practice turns never determine the paid result. Accepting coins replaces those turns and keeps the rival’s name. Gear and coins cannot both bind to a workout.

## Why the odds favour the player

**Ollie, 2 January 2027. Keep it so.** "We want the user to be incentivized to make the wager. [...] Otherwise, the best trade is to make no trade at all,
which is a stalemate, and that's not what we want. That wasn't meant to be a cotton wool. It was meant to be an incentive for the user to
gamble and take a chance on themselves." So a win pays more than the odds ask, at every size. Do not even the odds out in the name of
[no soft landings](../product/2026-12-28-no-soft-landings.md): what makes a loss hurt is how much was staked.

## How large a wager is

Since version 80 the stakes grow with both purses, and the odds stay as they are. The server offers the largest size from 1 to 10 that stakes no more
than a quarter of what the player holds and that the rival can pay in full, bonus included. Everything in the table below is multiplied by it, the
improvement bonuses too. Whoever can cover only the smallest still gets that one.

| At a 40% chance, a player holding | Stakes | Wins | With 10% more than last time |
| ---: | ---: | ---: | ---: |
| 4 | 4 | 7 | 9 |
| 32 | 8 | 14 | 18 |
| 100 | 24 | 42 | 54 |
| 160 or more | 40 | 70 | 90 |

`Terms.raised` does the sum. `v131-rook-larger-stakes` lets the ledger take it, and wagers made before keep their amounts. An app from before version 80
does not know a larger size and trains on without a wager.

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

[ASSUMPTION] Limit wagers to 2–24 slots with at least four distinct legal faces on each, support on either side of last time, bounded score distributions, fewer than 25% draws and a conservative chance from 20% to 70%. Risk rises by one for each ten percentage points and stops at four, for each size. Unsupported, unstable and unfunded matches stay free. The client requires consent before any logged set, so a routine already under way, including a logged warm-up, can only continue free.

[ASSUMPTION] One funded acceptance per player per rolling day, with fresh evidence for every lift after the previous acceptance. Changing the workout UUID, waiting out a draw or deleting a result cannot reset this limit. Declining makes no draw. An unanswered quote expires after five minutes. An abandoned acceptance releases both holds after 24 hours. A timely submission keeps both holds until the terminal writer runs. An interrupted decision resumes by the original ID, account, slots and terms.

The player reserves the downside. Rook reserves the base win plus two and has no other spending path. The unique open wager prevents a second reservation. Underfunding at acceptance or settlement voids the contract. A missing forge also voids it. One signed transfer moves equal and opposite thousandths once, after both personal forges. Corrections can move the underlying balance below zero. They cannot reverse or duplicate a settled transfer. Deletion blocks pending settlement and scrubs finished details while preserving the ledger key. The migration keeps old accepted terms and completed transfers, and voids outstanding unaccepted legacy offers.

## Where the stakes come from

The rival banks the server-scored first lifting practice once per account, then earns XP from completed active career days. Each London training date banks once, including when a late score causes a replay. Every 4,000 XP yields one whole Kinetic and unspent fractions carry forward. A fresh rival may need several weeks to fund a match. There is no guaranteed opening balance. Player and rival funds remain separate until settlement.

## Play-test questions

Validate the repeat model and rejection rate on held-out histories. Check Rook’s practice earnings and reserve depletion under the proposed invitation cap. At 40% he loses an expected 40 Kinetics per hundred decisive matches before bonuses and his own forging. Check time to first offer for a new rival. Agree a recovery path for a submission that never finalises, verify multi-device and physical-device behaviour, and rehearse migration and rollback with outstanding holds. A self-reported log cannot prove when the first set was physically performed.

## Review evidence

An independent run of the Swift pricing functions checked 51,000 price and baseline combinations, 204,000 threshold boundaries and a two-set distribution against 10,000 exhaustive outcomes at 18 targets. SQLite accepted or rejected 5,355 combinations of status and signed transfer as expected, preserving an older hold and transfer. The four changed iOS sources passed type-checking against the iPhone SDK. Art validation passed. This review used synthetic data and no simulator.

The focused Swift run passed 18 tests across four suites. The ten-set fixture quoted 31% of decisive matches. It produced 9,339 wins across 30,000 seeded trials including draws and passed the decisive-rate check. The HTTP fixture used an isolated database and exercised disabled routes, an underfunded opponent, consent, recovery and settlement after forging. The accounting tests also forced a known opponent score to check all three outcomes deterministically.

The production wiring pass ran 13 tests across four suites. They covered the active invitation, warm-up, consent, pause, single practice credit, calendar replay, isolation, gear exclusion, model, accounting and HTTP recovery. The HTTP test uses extra synthetic practice to fund the opponent. It does not measure time to first offer. The five changed app sources passed release-mode SDK type-checking. The workout store test file passed type-checking in Debug, where its existing fixture helper is available. No device test or live transaction ran.
