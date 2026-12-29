# Progression planning — context handover

**Later accepted Kinetics decision:** [4,000 eligible workout XP per Kinetic](../product/2026-09-10-kinetics-forging.md),
fixed over progression, skill XP retained and remainder carried forward.
Calibration must report forging at this rate and flag conflicts with the
5–10 coins per typical starting hour-long workout target. The rate is settled;
this does not select the remaining XP/gear parameters or ship runtime changes.


**Date:** 2026-09-10. **Scope:** durable design, build/calibration work orders,
API feasibility and real-workout fixture preservation. This is a restart point
for a new session, not a new runtime release record.

## Read in this order

1. `HANDOVER.md`, `docs/lessons-learned.md` and the repository roadmap contract.
2. [Accepted mechanics amendment](../product/2026-09-10-equipment-led-progression-and-loot.md).
3. [Programme, ownership and punch cards](../superpowers/plans/2026-09-10-equipment-led-progression.md).
4. [E0: exact first calibration work order](../superpowers/plans/2026-09-10-progression-calibration.md).
5. [Personal-record API findings and proposed bonus](../product/2026-09-10-personal-record-xp-bonus.md).

## Restart instruction

> Read HANDOVER.md and the September 10 progression handover. Claim
> `pr-xp-pacing-calibration` and implement E0 from
> `docs/superpowers/plans/2026-09-10-progression-calibration.md`, using subagents
> for bounded independent work and review. Preserve current scoring and live
> progress. Produce the offline equipment/loot/PB-bonus calibration report,
> then review the results with me before choosing production numbers.

Do not reopen the high-level product decisions as if they were missing.
Do not begin by deploying, rescoring history, recreating the deleted test or
requesting credentials. Read the committed real-workout calibration inputs
before assuming a temporary database still exists.

## Settled and still open

Settled: lower starting XP; meaningful equipment progression; skill equip
requirements; workout effort/XP improves random opportunity; lucky gear can
improve later XP and loot; no pity, forced upgrades, guaranteed pets or forced
career convergence; uncapped multiplicative stacking remains. Workouts, regular
fights and bosses are loot sources, with workouts first. It remains the same
app, with native Watch utility, iPhone configuration, existing tabs/branding and
one native-dismissed congratulations message per skill at its final new level.
Personal-best XP bumps are requested.

Still open: actual starting scales/P/gear tiers/odds; chosen population/timing
reference; precise loot basis and modality normalisation; current/peak equip
requirements and behavior after decay; source-neutral ownership/compatibility
schemas; narrow Watch write capability; PB categories/history coverage/bonus
amount and stacking; fight/boss eligibility for future-training-XP gear.
The experimental grid in E0 is ready to measure these choices; it does not
approve them as runtime defaults.

Three read-only agent audits checked existing systems, numerical examples and
policy consistency. The main implementation traps are two separate equipment
authorities, unversioned session loot draw interpretation, read-only Watch item
access, and a PB history baseline that must not change scoring intensity bests.
E0's incremental scorer snapshots must evaluate report-time decay on a copy,
so requesting a report cannot alter a later workout's result.

The two real September 4/9 calibration fixtures are preserved with provenance
and hashes in [qa/calibration](../../tools/qa/calibration/README.md). They contain the
raw set/effective-load inputs and canonical before/after baselines needed for
the next task; it no longer depends on private temporary database copies.

## Preserved live state

- Canonical Fly: `https://ironroad.fly.dev`, release v8,
  `/data/ironroad.sqlite`; no server migration or new image in this archive.
- Last real training recovered: September 4, once, total level 126.
- September 9 disposable test: original award 12,533.342458229146 XP and total
  126→150; three per-skill notices, six accepted deliveries; Ollie saw them on
  **both physical devices**. Deletion reconciled to total 126 again.
- Zero-weight pullovers were correctly unscored. Recorded 32 kg rows and
  reps-only bodyweight failure sets explain the high award. Back was already
  level 22 before reaching 31. No zero-weight scoring defect was found.
- Direct Hevy webhook delivery remains unproved: that test used periodic
  discovery. Detailed physical notification interactions and phone-away Watch
  proof remain separate outstanding acceptance items.
- [PR #63](https://github.com/OlliePage/ironroad/pull/63), merge `833d07e8`, saved
  the [physical proof and deletion investigation](2026-09-09-real-workout-push-proof.md).
  Read the current [release record](2026-09-09-workout-slice-release.md) before
  any later production action. Watch visual/device work is recorded separately
  in the [physical Watch acceptance record](2026-09-09-watch-visual-device-acceptance.md);
  preserve that newer device evidence when resuming this mechanics task.

No secrets belong in these plans or fixtures. Existing keys/configuration are
already installed; their locations in older private operator notes are not a
reason to read or copy them during calibration.

## Completion record

The archive is [PR #65](https://github.com/OlliePage/ironroad/pull/65), branch
`codex/equipment-xp-plan`, created in the workout-slice integration checkout.
The branch and PR identify this historical work independently of its local path.
Its completion evidence is also linked from roadmap node `pr-equipment-xp-plan`.
Only E0 is ready for implementation; the later cards explicitly require its
reviewed findings and locked contracts. The new mechanics and PB bonus have not
been built or enabled. There is no automatic Foundry builder queue for this
archive.

The roadmap's GitHub Pages mirror is published by the repository helper.
The separate Claude Artifact publishing tool is unavailable in this session;
do not claim that artifact preview was updated. Master/PR documents and the
Pages mirror are the durable records available here.

Completed: product/implementation/calibration review; archived fixtures and
hashes; independent arithmetic/source checks; local link checks; current
generated roadmap pages; reconciliation with the concurrent Watch release.
There were no runtime changes requiring a new Swift/device test run. All
subagent tasks in this session have finished. The coordinator verifies PR #65
is merged and releases the plan claim before the final context-clear message.
Runtime development resumes in the next session with E0.
