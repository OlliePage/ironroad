# Which machines broadcast their data like the Concept2 — 29 December 2026

Research for Ollie, who asked which treadmill/bike brands *publish* their data over Bluetooth rather than only listen, so Iron Road can read them the way it reads the Concept2.

## The capability has a name: FTMS

The Concept2 works because it runs an open Bluetooth service and announces it. The equivalent standard for treadmills and bikes is **FTMS — the Fitness Machine Service** (Bluetooth SIG, service UUID `0x1826`). It is open: any app may read any machine that broadcasts it, whatever the make. Iron Road already parses the treadmill (`0x2ACD`), bike (`0x2AD2`) and rower (`0x2AD1`) characteristics in `FitnessMachineParser`. So a machine that broadcasts FTMS needs no new protocol work — it would appear in the list and join, like the Concept2.

The test for any machine: does it have an "FTMS" / "broadcast to Zwift / Kinomap" mode. If yes, Iron Road can read it. If it only pairs headphones and heart-rate straps (Precor, Peloton, Echelon, iFit/NordicTrack/ProForm), it cannot — those listen, they do not broadcast.

## Brands that broadcast FTMS (Iron Road could read)

- **Matrix** — the clearest commercial answer. T50 / TF50 and XER-02+ consoles broadcast FTMS to Zwift, Kinomap and Peloton. Treadmills and bikes.
- **Technogym** — the MyRun broadcasts speed and cadence over FTMS natively; newer commercial models increasingly do. Caveat: MyRun allows only one Bluetooth connection at a time.
- **Life Fitness** — newer models with the right console broadcast FTMS; cross-trainers were seen sending FTMS distance. Console-dependent; some older ones need a wired CSAFE bridge.
- **Woodway** — the 4Front broadcasts pace over Bluetooth to iOS. (Relevant: Woodway curved treadmills are common in David Lloyd, named at 86 of 110 clubs in the earlier gym survey. But many of those are the self-powered Curve, whose console may not broadcast — needs a scan to confirm per model.)
- **Wahoo Kickr Run** — native FTMS (premium home, not gym).
- **Star Trac, TRUE, Spirit, Horizon, Bowflex, Assault, NoblePro** — on Zwift's confirmed treadmill list, per model and year.

## Closed (same problem as Precor)

Precor, Peloton, Echelon, and anything on iFit (NordicTrack, ProForm) do not broadcast their data. No third-party app can read them live.

## What this means for Ollie's actual gym (David Lloyd)

He does not choose the gym's treadmills, so the brand list matters less than what is already on the floor. From the earlier survey of David Lloyd clubs:

- **Wattbike** (named at 108/110 clubs) broadcasts power and cadence over Bluetooth — Iron Road's bike parser can read it (power and cadence; distance is a known gap on Wattbike). **The strongest already-works win on the floor.**
- **Concept2** (25 clubs) — already working.
- **Woodway** treadmills (86 clubs) — model-dependent; worth scanning one idle and one moving with a free Bluetooth scanner before assuming.
- **Precor** (his treadmills and bikes) and **Life Fitness** (15 clubs) — closed or console-dependent.

Irony worth noting: **Matrix** is the brand that would "just work", and David Lloyd has none.

So the honest read: lean on the Wattbike and Concept2, which already broadcast; the belt-speed and finish-photo features cover the Precor and Woodway treadmills without any connection; and a brand recommendation only bites if Ollie is ever buying a machine (then: Technogym MyRun or a Matrix/Wahoo for home; a Matrix commercial line if he ever specced a gym).
