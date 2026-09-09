# XP formula retained; pacing calibration deferred

**Owner decision, 2026-09-09:** keep the current XP formula and defer pacing
calibration. The older milestone estimate must not block the workout slice.
This supersedes the unresolved retain-versus-rebalance decision in the earlier
release notes and S2 work order. It does not claim the old estimate was met.

The accepted v2 constants stay unchanged: lifting scale 250, intensity exponent
2.5, `P = 1 + 9 × (level/99)²`, and `S = (e1RM/bodyMass)^0.5`. Version identities,
dated body-mass rules, Energy, decay, muscle memory and replay behavior also stay
unchanged. Historical workouts retain their stamped formula; future tuning must
follow the existing versioning and deliberate-rescore contract.

The formulas remain defined by the [spec](../../ironroad-app-spec.md#level-scaled-set-xp)
and [grill decisions](../product/2026-09-06-grill-session-decisions.md#27-the-earn-rate-is-recalibrated-to-a-five-year-max).
Their older timing examples are historical estimates awaiting later calibration,
not slice acceptance targets. The [S2 work order](../superpowers/plans/2026-09-07-strength-term-and-body-mass.md#calibration-calculate-before-promising)
records the original discrepancy and the fixture assumptions.

## Regression evidence, not pacing promises

`StrengthCalibrationTests` continues to run both actual `Projection.replay`
fixtures. It now uses `ScoringVersion.registry` directly, removing the early
probe's private copy that forced the strength exponent. The fixture is unchanged:
80 kg body mass; e1RM/body mass rises geometrically from 0.4 to 1.5 over two years,
then stays flat; five working sets at intensity 0.84; reps `30 × (1/0.84 − 1)`;
neutral Energy; no equipment modifiers; full attribution to one skill. The
generalist trains that skill 1.4 times per week and the specialist three times.

The following exact outputs already agree in the macOS and pinned Linux logs
for backend checkpoint `0578e51`; no value is estimated or fitted for this change:

| Fixture | Level | Recorded years |
|---|---:|---:|
| Generalist | 80 | 1.4246575342465753 |
| Generalist | 90 | 2.5342465753424657 |
| Generalist | 95 | 3.4794520547945207 |
| Generalist | 99 | 4.561643835616438 |
| Specialist | 99 | 2.410045662100468 |

Provenance: `/tmp/ironroad-final-skill-macos-complete.log` and
`/tmp/ironroad-per-skill-linux-0578e51/full.log`; the Linux `result.json` retains
the same printed values. Those historical full runs still have their recorded
calibration failure: level 80 missed `1.1 ± 0.15` years. Their evidence is not
rewritten as a pass.

The revised tests assert these current-formula outputs exactly and report all
milestones. They remove the old balance-target assertions rather than widen their
tolerances, suppress a failure or skip execution. Existing registry, literal
strength arithmetic, ingestion/replay and historical P-only tests remain in the
gate. The new regression values are a change detector for the retained formula,
not a forecast of an individual's training or a newly calibrated target.

## Qualification and remaining work

Root owns the serial compiler lane. Run the focused tests on the final commit:

```sh
./scripts/test.sh --jobs 1 --filter 'StrengthCalibrationTests|ScoringVersionTests|StrengthTermTests|CalibrationTests|ScoringReplayAgreementTests'
```

Then run the unfiltered `./scripts/test.sh --jobs 1` on macOS and pinned Swift
6.2.4 Linux, with nonzero counts and no skips or unexplained failures. Preserve
the final commit/input manifest and before/after hashes. Include all package
sources, tests, scripts and QA fixtures, including `qa/push` and
`Apps/Fixtures/Notifications`, so missing fixtures cannot silently skip tests.
Final Release/image and runtime qualification remain in the
[release record](2026-09-09-workout-slice-release.md).

At `9fd66fa`, both unfiltered macOS and pinned Linux runs pass **2,080 tests /
238 suites**, zero failures or skips. Both registered-v2 fixtures execute and
match the exact outputs above. Evidence is `/tmp/ironroad-slice-final-macos.json`
and `/tmp/ironroad-slice-final-linux-9fd66fa/result.json`; their logs and input
manifests retain the source and commands. Later pacing calibration remains follow-up work; it is
not a blocker for this slice. Other engineering, deployment and physical-device
requirements retain their independently recorded status.
