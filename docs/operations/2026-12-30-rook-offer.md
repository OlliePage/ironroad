# Checking a funded workout on iPhone

This opt-in rehearsal uses the [funded service](2026-12-30-rook-stakes.md) and the [post-forge result](../superpowers/specs/2026-12-30-rook-finish.md). It depends on both branches. Production registers no wager store. Only Debug iOS with a loopback client and the local wager option can request an offer. Never configure a player’s ordinary service for this exercise.

## Decisions

The phone requests an offer at a familiar saved workout’s invitation within the first five minutes. A long warm-up can take the player past that window. The phone checks again when the player taps, so an offer that arrives too late cannot strand the workout. If the service already accepted the decision, recovery still binds that same wager. A missing or expired offer leaves an ordinary free match. The two stakes and the chance of a decisive win come from the service. On iPhone a quiet offer shows the planned lifts. When Rook has something to say, his picture and words take their place. Both choices stay at the foot of the page. The back arrow, No wager and Just train all decline the paid contest. Only an explicit stake decision writes pending consent and sends acceptance. Until an ambiguous response is reconciled, the draft keeps the original ID. Changing accounts, losing a response or restoring a draft must never charge a different player.

If the reply is lost, Retry wager asks for the same decision and can send the original acceptance again while the offer is open. Train solo asks for confirmation. It keeps the logged warm-ups in a fresh workout with no wager and permanently leaves the original match. If the original acceptance reached the service, the unsubmitted stake stays reserved for up to 24 hours after acceptance. Discarding a confirmed session carries the same warning even before the first working set. Neither action settles a transfer.

Acceptance binds the ordered server sets to the original row IDs. During a match, estimates use the starting figures. Reordering, removing or adding rows cannot manufacture new slots. A repeated submission and the Keep both action carry the same slot map. Warm-ups and extras still count normally towards the player’s own training. A cleared load stays in the log and earns no match points. The following working set keeps its original slot.

## Result

Give personal XP and the normal forge their own turns. Query the same account for the canonical result. Check the workout and wager IDs, signed transfer and both balance movements. A failed read leaves retry and later available. Never present an estimated balance as settled. A declined or expired quote can never supply a paid win.

## Local checks

The Debug iPhone simulator replayed responses from an isolated SQLite rehearsal. The invitation, stake selection, running comparison and forge used normal controls. A second launch opened the saved result for that same fixture. No real accounts or live service were involved.

| Match | Player XP | Rook XP | Player after forging, then settlement | Rook before and after settlement |
|---|---:|---:|---:|---:|
| 15 sets, risk 4 to win 6 | 49,584 | 49,433 | 63 → 69 | 70 → 64 |
| 5 sets, risk 6 to win 4 | 16,384 | 17,261 | 100 → 94 | 34 → 40 |

These were selected scenarios. Neither demonstrates calibrated win chances. Separate checks covered late offers, uncertain acceptance, leaving for a solo workout, recovery of a damaged result archive and returning to a free rematch.

On a wide iPad the workout column keeps the agreement above Swap and Finish. Both amounts come from the accepted quote for this wager. When a restored draft has only the wager ID, display “Wager accepted” until the terms are available.

## Before release

- Decide how to abandon a bound match, resolve prolonged outages and surface the remaining commitment across devices.
- Calibrate odds and review Rook’s funding and practice cadence. Keep shop and repair reservations covered.
- Check a real device against the service, including an interrupted POST, retries, account changes, a draw and both possible balance changes. A captured response replay only verifies the client side.
- Recheck the landscape wager, narrow phone, archive, and free and solo sessions. The Watch cannot authorise spending.

### Results after the forge

A normal phone result keeps the workout title, a short panel and both balances.
On a quiet visit the panel gives the actual number of scored sets. It never invents
a quote. The two remembered conversations have room for their full dialogue and
reply choices. Both layouts use the same practice paintings. When a chest is due,
the next action still opens it. These local replays do not transfer live currency.

### Simulator check on 31 December

Local SQLite responses supplied the terms and outcomes. The iPhone showed
a 15-set offer at 60% excluding draws, with six at risk and four to win.
Both choices were available. The test left the offer open.

A separate 15-set loss earned 12 Kinetics in the forge, taking the balance
from 51 to 63. Only then did the receipt show four going to Rook, leaving
59 for the player and 75 for Rook. Done was available because there was no
chest. A separate loss with a chest retained the action to open it.

On a landscape iPad the test accepted four against six and logged five
squat sets and four bench sets. After nine pairs the estimated scores
were 33,253 and 34,228 XP. The two columns aligned. Rook’s subtotals
listed Squat first and Bench Press second. The timer stayed visible.

## Paired progress on iPad

The two columns use the same scale. When every logged set counts towards
the match and the displayed totals agree, the player can see last time’s
XP and the usual skill markers. If Rook passes the end of that line, both
scales extend to his score. The amounts beside each name still come from
the match. A wager shows an estimate until the server returns the result.

A warm-up or extra set belongs to the workout alone. In that case both
bars show the share of agreed sets complete. The same fallback applies
without a previous workout total, a usable forecast or agreement between
the two XP totals. Tap You for the paired set count and full workout XP.
