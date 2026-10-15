# Plan: hit points from lifting and body mass

Spec: `docs/superpowers/specs/2026-10-14-fi-hit-points-design.md`. Built inline in one session, because every step edits the same few coupled files (rules, projection, fight store, router).

- [ ] **Rules v5.** Add `hitPointsFromLiftingAndMass` (default false) and the 80 / 40 / 160 kg constants to `CombatRules`. Add the frozen `v5` (v4 plus the flag), set `default = v5`, and list v5 in `supported`. Tests: `supported(5)`, `forClient(4) == v4`, `forClient(5) == v5`.
- [ ] **Projection.** Add `bodyMassKilograms: Double? = nil` to `CombatStatistics.project`. Under v5, hit points = base + floor(perLevel × mean(lifting) × √(clamp(mass) / 80)). Tests: the worked figures, the clamps, nil reading as 80 kg, v4 ignoring mass, cardio not moving hit points under v5, and uniform levels at 80 kg matching v4.
- [ ] **Fight store.** Add `bodyMassKilograms: Double?` to `FightStore.open` and `preview`, the SQLite store's `snapshotInput`, and the protocol extension defaults. Test: a fight opened at 120 kg snapshots 264 hit points for mean lifting 50.
- [ ] **Router.** Fight open, preview and `/watch/character` read `bodyMass?.state(at:for:).averageKilograms` and pass it through. Test: `/watch/character` maximum hit points follow a recorded weigh-in.
- [ ] **Release log.** Add the line to today's entry in `Apps/Shared/releases.json`.
- [ ] **Verify.** Run the focused suites, then `./scripts/test.sh`. Release the roadmap item to branch, open the PR, and merge after the release run's tests pass (the personal-app release gate).
