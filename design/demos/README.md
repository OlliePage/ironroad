# Energy demo captures

These are Simulator captures from the locally built app, kept as presentation
evidence alongside the implementation:

- `energy-workout-to-sleep.gif` — workout spend followed by sleep restoration.
- `energy-100-fresh-legs-phone.png` — the current iPhone Home card at 100,
  exposing the next-workout `Fresh legs · 1.10× XP` reward.
- `energy-5-exhausted-phone.png` — the current iPhone Home card at 5 after a
  controlled local workout debit, exposing the red `Exhausted · 0.25× XP`
  state. The dedicated HealthKit proof Simulator document was restored after
  this capture.

The captures prove the presentation state, not server settlement by
themselves. Exact multipliers, persistence projections, retry idempotency,
rollback, and claim/debit races are covered by the automated Core and SQLite
tests. HealthKit read/anchor/deletion proof and the remaining physical-device
gates are recorded in `HANDOVER.md` and the implementation plan.
