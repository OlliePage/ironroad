# Immediate Energy scoring release — 5 October 2026

Server **v29** deployed at approximately 22:12 UTC to the existing serving
Machine `7811d23eb2e278`, volume `vol_re1edo289g9k26l4`, region `lhr`.
It runs the reviewed cached-scoring implementation from PR #341, source
`fdd931f22eff9daed1565da5a7cc535da3773c67`, merged at
`29ae4fe89e911909db6edf6dbddd634ddb34cd21`.
The policy remains `immediateNeutral`: this stage collects shadow estimates;
Energy XP bonuses are not enabled.

## Qualification and deployment

[Source qualification](2026-10-05-energy-immediate-scoring-validation.md)
records the independent reviews and 3,724 passing native tests. Rehearsal
`en1005s3` migrated a disposable production snapshot through v70, preserving
protected records, integrity, foreign keys and ledger accounting. The exact
Linux image passed two isolated boots under `immediateNeutral`, with zero
pending outcomes before and after. The production snapshot was created at
20:15:19 UTC; its owner had zero Energy snapshots at that time.

The physical phone was subsequently observed with TestFlight **3578** installed.
The single-user serving logs recorded an Energy snapshot stored at 21:48:10 UTC,
with evidence age 0.039 seconds and cursor gap zero. This cleared the snapshot
arrival gate; it does not qualify the later correction build or real shadow
workouts.

A fresh rollback snapshot `vs_3BqmoM2RADDBfaMQ1oDm`, created at 22:11:09 UTC,
was verified complete before deployment. The predeploy gate passed. Only the
serving Machine was selected, using the already-rehearsed image
`registry.fly.io/ironroad:rehearsed-fdd931f22eff`.
Post-deploy verification passed at 22:12:27 UTC: the serving digest is exactly
`sha256:7e61b0f16518f7211ed99a16cc34a139064c47dc6367fdf5d86369012fbd5e73`,
health is passing, and no other Machine image changed. Successful startup on
this binary qualifies migration `v70-energy-cached-scoring`, because migrations
finish before its listener starts.

Authenticated pre/post reads passed with unchanged 15 skills, total level 389,
18 bounded history rows and zero pending challenges. Equipment, debit and sync
reads passed; sync reports `immediateNeutral`. Unauthenticated protected reads
returned 401. These bounded API checks are distinct from the exact database
pending counts recorded by the rehearsal.

## Release notes and remaining gates

The merged changes since the preceding v28 receipt are the cached-scoring
slice, its tests and qualification documents. Its new player behaviour remains
behind the off policy, so no additional player note is due. Today's existing
entry is relabelled **Server v29**. The matching slice-3 TestFlight **3579** is now available to the existing
automatic Internal Testing group. It was built from merged source
`cfcc71f1e4d3a307a6f6753296708a0f2b68ed6e`; the clean release run passed
228 tooling tests and all 3,724 Swift tests, followed by signed archive and
six-bundle IPA audits. Apple build `9091d327-41aa-4022-9aac-b9a618ca5ad6` is
`VALID` and `IN_BETA_TESTING`; the uploader exited successfully. Its evidence
is in `Scratch/ironroad/testflight/runs/20261005T221831Z-52ddc9bf` under
MacOffload. Availability is not physical installation: the last observed
phone installation was build 3578, the preceding snapshot build.

Corrections, level protection, history and monitoring remain in draft PR #343.
Before that stage deploys, the plan requires five distinct real shadow workouts,
at least four with a snapshot under 24 hours old. No such completed gate is
claimed here. Full correction-cycle development acceptance, the final build on
the physical phone for at least a day, and final activation checks remain.

## Evidence and storage

Evidence root:
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on/continuation/release-slice3`.
It contains the rehearsal state, image evidence, `physical-snapshot-gate.json`,
redacted snapshot log, pre/post API readbacks and `postdeploy-check.log`.
The isolated rehearsal Machine `80e9d4dc150e28` remains stopped; its volume
`vol_r68lw5xnp7pl3yp4` and private downloaded snapshot are retained pending
release acceptance. No live database was copied or directly edited. Keep small
receipts for at least 90 days; preserve unresolved qualification evidence.
