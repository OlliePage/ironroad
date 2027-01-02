# Gym hardware research

Where hardware findings for Train live, so they are not re-discovered each session. Add notes to this folder and keep the index below current.

## The question this answers: does Train "just work" on a new gym's machines?

Short answer: it works on any machine that **broadcasts** its data over the open **FTMS** standard, with no new code. It cannot work on a machine that only listens (for headphones and heart-rate straps) or keeps its data inside its own app or Apple GymKit.

- **There is a universal standard, so we do not need a schema per brand.** FTMS (Fitness Machine Service, Bluetooth SIG, service `0x1826`) defines one data layout per machine *type* — treadmill, indoor bike, rower, cross-trainer — a flags field followed by fixed-order values. One parser reads every brand's treadmill and every brand's bike. Train already has it: `FitnessMachineParser` in `IronroadCore`.
- **Two readers cover everything, not one per machine.** FTMS (universal) for most, plus Concept2's own open format (the `CE06...` service), because the PM5 predates and exceeds FTMS. That is the whole set.
- **The tolerance caveat.** Real machines bend the published FTMS spec (for example the resistance field is one byte on some, two on others; v1.0 vs the current list). The parser already copes with the known cases; a genuinely new deviation is a small fix to that one parser, not a new schema.
- **So the variable is not the data model, it is whether the machine broadcasts at all** — and that is per-model and per-console, not per-brand:
  - Broadcast (works): Matrix (T50 / XER-02+), Technogym MyRun, Life Fitness newer consoles, Woodway 4Front, Wahoo, Wattbike, Concept2, and the per-model Zwift list (Star Trac, TRUE, Spirit, Horizon, Bowflex, Assault, NoblePro).
  - Closed (cannot): Precor, Peloton, Echelon, iFit (NordicTrack / ProForm). Also the commercial touchscreen consoles that route data through their own app or GymKit, even from brands whose home models broadcast. Technogym's commercial Unity / Skill line is uncertain this way, so "Technogym is common here" is encouraging but not a guarantee.

## What to do at a new gym (about 30 seconds)

Open a free Bluetooth scanner (nRF Connect) next to the machine while it is moving. If it advertises service `0x1826` (FTMS) or a Concept2 `CE06` service, Train will read it. If it shows only `0x180D` (heart rate) or nothing, it will not — use belt speed or the finish photo instead.

## Findings so far

- `../2026-12-27-gym-machines.md` — which makes share live distance, make by make (Concept2, Life Fitness, Precor, Technogym, Matrix, Wattbike), and the locked-iPhone rest-alert research.
- `../2026-12-29-machines-that-broadcast-ftms.md` — brands that broadcast FTMS, and what is on the David Lloyd floor.
- `../../operations/2026-12-29-precor-machines-note.md` — why Precor cannot connect (session note and next steps).

## To try on real hardware

- A Technogym console in Ollie's usual gyms: scan it, note the badge and whether it advertises `0x1826`. The MyRun should; a commercial Unity touchscreen may not.
- A Woodway treadmill at David Lloyd (powered 4Front vs self-powered Curve): does it advertise FTMS.
- A Wattbike: confirm Train reads power and cadence; distance is a known gap.
