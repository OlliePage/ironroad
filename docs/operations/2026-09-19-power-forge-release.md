# Power and workout rewards release — 19 September 2026

Ollie explicitly authorised deployment and installation after PR #110 merged.
The release uses merged source `553cb80669cd8bc41a250f9b4e24336f646d2dee`.
It includes the weighted Power formula, three-strike molten forge, whole-number
display XP and skill reward cards. The original ungrouped phone and Watch Skills
layouts are retained. Primary/ancillary roles are internal to the formula;
combat keeps its legacy calculation.

## Production

Fly release **v11**, created **2026-09-19 18:10:25 UTC**, is deployed to the
existing serving Machine `7811d23eb2e278` and canonical volume
`vol_re1edo289g9k26l4`. The deployment used `--ha=false --strategy immediate`.
There remains one serving writer in `lhr`.

- Image: `registry.fly.io/ironroad:power-forge-553cb806`.
- Immutable digest: `sha256:5816f31660ddc18e0b7881ac7ef81a0c1ed14e6452b51f51ff18618a81fd0c00`.
- The image's source revision label matches the release commit. It was built
  from the clean managed checkout with the repository's production Dockerfile.
- Required scoped credentials and existing push enablement were retained.
- Public `/health` and the Fly check pass. Unauthenticated Skills, equipment
  and Energy reads return 401. Authenticated read checks return 200; malformed
  authenticated equipment input returns 400 before any write.
- Fifteen skills and total level **280** remain. The latest workout ID and
  exact stored XP **46208.02041101038** match the pre-deploy baseline. Source
  discovery completed with zero queued, processing or failed jobs.
- The existing detailed monitoring warning remains: `/health/report` returns
  503 for six historical `unscoredWorkouts`. All other signals pass, matching
  the pre-deploy baseline. This release does not claim that warning is fixed.

## Backup and migration proof

The pre-deploy canonical-volume snapshot is `vs_bX5ZMx3Ye11Xtq1PQeMA4`, created
**2026-09-19 17:58:31 UTC**, with 14-day retention. Its verified size is
19,356,354 bytes. It was restored into a separate volume and a non-serving
Machine running only `sleep infinity`, without public services or DNS
registration. The main database and both WAL/SHM sidecars were downloaded;
SQLite's backup API consolidated a consistent 843,776-byte copy.

The copied database upgraded from 31 to 34 registered migrations, appending
`v38-fitness-level-notices`, `v39-random-events` and `v40-decay-pause`. The native
migration-only check passed after explicitly supplying Xcode 27's generated
Clang module maps; the repository helper initially missed `CNIOAtomics` under
SwiftPM's Xcode build layout. Its 22 database tests passed.

The **exact amd64 production image** also booted twice against a separate copy,
with no network, push disabled, discovery disabled and disposable credentials.
Both boots listened and shut down cleanly. Integrity and foreign-key checks
passed; the migration ledger was unchanged on the second boot. All rows in
eleven protected tables, including workout records, earned XP, historical
notices and delivery receipts, remained byte-for-byte identical. The ordinary
decay evaluator ran separately; no manual rescore or workout replay was made.

Private backups, logs and machine-readable receipts are retained under the
repository's shared Git directory at `power-forge-feedback/deployment/`.
No credentials or private database contents are checked into Git.
The task's isolated Fly Machine and restored volume were removed after proof;
the canonical snapshot and verified local backup remain. The task's disposable
Docker container/volume and temporary registry login were also removed.

## Physical apps

The normal updater built **0.1.0 (1713)** from the same merged revision. Product
identities, source stamps, signatures, notification extensions, provisioning
expiry and membership of both physical hardware devices passed their audits.
The updater retained existing app containers, Keychain data and connection
settings; it did not launch either app.

- **iPhone:** installed and independently verified as 0.1.0 (1713).
- **Apple Watch: not verified.** The initial read failed because it was locked.
  Subsequent companion-delivery checks and the direct-install fallback failed
  with developer-tunnel timeouts. The extra post-fallback polling was stopped;
  the successful iPhone installation is retained. The embedded companion may
  still be delivered by iOS, but no matching Watch read has proved this.
- The iPhone update acknowledgement was accepted by Apple; this does not prove
  that the notification was seen.

The updater receipt for this run is
`.git/ironroad-updates/runs/20260919T181146Z-8b675c5a/receipt.json` in the primary
checkout. Simulator visual evidence and earlier test qualification remain in
[the review record](../../design/reviews/2026-09-19-power-forge-feedback/README.md).

To finish, unlock the Watch, keep it near the Mac and iPhone with Wi-Fi enabled,
then run `make update-check -- --watch`. If it is behind, run
`make update-watch`; retain any successfully delivered build and verify it
independently. The owner was asked to unlock it during this release session.
Later documentation/roadmap commits change the updater's numeric target even
when application source is unchanged; build 1713 identifies this release exactly.
