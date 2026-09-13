# Pre-cutover deployment retirement

**Initial audit:** 2026-09-13, approximately 21:30–21:42 UTC.
**Permanent removal verified:** 2026-09-13, 22:18:40 UTC.
**Roadmap:** `pl-legacy-deployment-retirement`.
**Status:** permanently removed with owner approval; independent database backup retained.

The current production service uses Ironroad throughout. The separate
pre-cutover Fly app was deleted on September 13 after explicit owner approval.
Its Machine, storage, credentials and images belonged to that isolated historical
environment. The initial audit changed no Fly, Hevy, device or database state;
subsequent reversible deactivation and permanent removal are recorded below. All
authenticated responses were reduced to counts/statuses in memory; no keys,
workout bodies or raw Machine configuration were retained.

## Observed inventory before deactivation

This is the historical pre-deactivation inventory. The exact obsolete app name
is retained in the private action receipt and Git history; maintained content
no longer needs an executable retirement target.

| Item | Pre-cutover environment | Current production |
| --- | --- | --- |
| Fly app | Pre-cutover environment; exact name in private receipt | `ironroad` |
| Latest release | v4, 2026-09-02 10:05:25 UTC | v10, 2026-09-13 09:54:51 UTC |
| Serving Machine | `784ed544ae5558` | `7811d23eb2e278` |
| State / region | started / `lhr` | started / `lhr` |
| Machine last update | 2026-09-02 12:04:25 UTC | 2026-09-13 09:54:59 UTC |
| Encrypted 1 GB volume | `vol_v8edn3g1e7yxw2yv` | `vol_re1edo289g9k26l4` |
| Volume mount | `/data` | `/data` (`ironroad_data`) |
| Proxy autostart / autostop | true / false | true / false |
| Public health / Fly service check | 200 / passing | 200 / passing |

The pre-cutover app had one Machine and one volume. Its image digest is
`sha256:adec3b635f6111e4e0941f42ff2e31fde14d9a17a20a04be8128c8901319e718`.
It retained four deployed secret names: `BODY_MASS_KG`, `HEVY_API_KEY`,
`HEVY_WEBHOOK_SECRET`, and `READ_API_KEY`. Values were not compared, rotated or
copied. Its shared IPv4 address was `66.241.125.235`; its IPv6 allocation was
`2a09:8280:1::180:fb26:0`. No custom certificates were listed.

Automatic volume backup was enabled with five-day retention. Five snapshots were
listed for September 9–13. The newest observed snapshot is
`vs_2M4q5RGeKk0FxwlpZkJx`, created at 2026-09-13 19:49:16 UTC. Existence is
not restore verification; incremental snapshot sizes do not prove inactivity.
The initial audit created no backup. The later independent backup below now
preserves its database; images and secrets are not archived.

Ironroad's image is
`registry.fly.io/ironroad@sha256:5fd07d3967299b56a560d07ab65805ce2a775f31db9ae50e6bd06d5308a03948`.
It also contains two stopped rehearsal Machines, each using its own separate
volume. Those are not targets of this retirement. There is exactly one serving
Machine on the canonical volume. See [the v10 release record](2026-09-13-phone-feedback-release.md).

## Current service and dependency proof

Authenticated `/skills` returns 200, fifteen skills and total level 196.
Unauthenticated `/skills` returns 401. `/sync` returns 200 with
`configured=true`, no queued/processing/failed imports, `scanPending=false`, and
no failure code. The observed source contact and completed scan are
2026-09-13 21:34:02 UTC; the most recent successful import is September 11
12:36:08 UTC. The serving Machine selects immediate-neutral XP, a 300-second
import interval and enabled push.

At **21:37:08 UTC**, `/health/report` returned **503 / critical** solely because
`unscoredWorkouts=6` exceeds its critical threshold of 3. The remaining eight
signals passed: failed ingests, stale in-flight work, overdue Energy, dead-letter
pushes and archive files were zero; filesystem use was 7.31%; reconciliation age
was 5.70 hours. Liveness alone must not be reported as all-clear.

The narrow reconciliation read returned eight historical revisions: one deleted
and seven distinct unscored records. All seven source update timestamps predate
the connection boundary of September 9 21:31:51 UTC; they range from August 14
to September 4. At least one historical unscored record now carries standing XP.
The monitoring query counts only revisions still lacking an `xp_award`, which
explains why its count can be lower than the historical revision list.

**Inference:** these records are consistent with the deliberate one-workout
bootstrap leaving older history unimported. Bootstrap completed September 9 at
21:42:00 UTC. The read did not re-fetch individual source end times, so it does
not independently prove eligibility for each of the six. Keep the signal's
classification open; do not rescore old history or change its threshold as part
of a brand rename. This condition existed before any migration mutation.

Current `Sources`, `Tests`, deployment configuration and build configuration have
no executable dependency on the pre-cutover app name. The original residual app references were operational history and the obsolete
rename helpers removed by the migration; the temporary inventory exemption is
now removed too. Fly confirms physically separate mounted volumes. These checks prove
that the current configured service does not share the old storage; they do not
inventory every external client, monitor or subscription.

The saved Hevy callback was previously reported by Ollie as
`https://ironroad.fly.dev/webhooks/hevy`; this audit did not inspect the saved
developer-settings field. The supported Hevy API has no webhook-subscription
endpoint. Periodic discovery currently works, but it cannot establish which URL
Hevy sends webhooks to. The September 9 real-workout proof explicitly used
discovery. Re-read the saved callback without exposing its Authorization value,
or prove a provider-origin delivery under runbook §6 before calling that route
settled. Do not call undocumented provider APIs.

The pre-cutover buffered-log query did not complete within 25 seconds. No
traffic-free interval was proved. Its old Machine update time and a passing
health check also say nothing about recent client traffic. Current physical
client connection history is documented in the release records; the present
saved profiles were not independently re-read here.

## Punchcard

- [x] R1 — Identify both apps, releases, serving Machines, separate volumes,
  backup retention, network allocations and current liveness.
- [x] R2 — Check current authenticated reads, discovery and monitoring; record
  the existing six-unscored alert separately from migration effects.
- [x] R3 — Record owner acceptance of the unresolved saved callback/client
  dependencies and unverified full-service restore. The existing historical
  monitoring condition remains documented; no routing or workout proof is invented.
- [x] R4 — Preserve a verified independent backup if old R&D data is to survive
  app removal, or record explicit acceptance that this old data will be discarded.
- [x] R5 — Disable proxy autostart and stop the exact pre-cutover Machine;
  verify current Ironroad reads and normal workout discovery remain intact.
- [x] R6 — After the completed discovery observation and explicit approval of
  the deletion scope below, destroy the pre-cutover app and verify its removal.
- [x] R7 — Replace obsolete executable targets with the completed retirement
  receipt and remove the temporary brand-guard exception. Roadmap release follows
  the verified operation and merged documentation/guard cleanup.

## Approved permanent removal

Ollie explicitly approved permanent removal after reviewing the exact obsolete
app and the scope: its Machine, volume and volume snapshots, app secrets,
images and IP allocations. The verified local database backup must remain.
The approval disclosed that full-service restoration and saved webhook/client
dependencies were still unverified. Retirement therefore proceeds with those
accepted limitations and the completed normal-discovery observation; it does
not claim a naturally logged post-stop workout or provider-origin webhook.

The operation uses Fly's supported app-destruction command against the freshly
verified obsolete app name, never the current checkout's default Fly app.
Deleting the app also removes its associated resources, including snapshots;
see Fly's [documented deletion scope](https://fly.io/docs/apps/delete/).
Exact targets, command, timestamp and provider readback belong in the private
`legacy-backup/legacy-permanent-retirement-receipt.json`. The published completion
below must follow that evidence. No current production mutation is authorized.

## Independent backup — completed later on September 13

A stable SFTP export of the three regular volume files matched each source
SHA-256 before and after transfer and the corresponding local file. No remote
backup file or database mutation was needed. The local SQLite backup API folded
committed WAL state into a standalone DELETE-journal database. It is 163,840 bytes,
SHA-256 `2e3e86bfeaa4eba58def056126aabcda082660f414cf0f0b5d316b7df97dff6e`.

Integrity returns OK and foreign-key violations are zero. The original three
migrations remain; the backup has one ingest, one award, nine XP events, five
rolling-best rows and 464 templates. A fresh independent read copy agrees with
the running original API for all fifteen skill XP totals (total level 96), and
its one returned workout agrees with the backed-up award. Detailed history tables
are empty in this old schema/data. No archive directory was present.

Private FileVault-protected evidence is at
`~/Library/Application Support/Ironroad/migrations/2026-09-13/legacy-backup/20260913T215205Z/`:
`legacy.sqlite`, its `backup-receipt.json` and retained raw database triplet.
Files are mode 0600 and the directory is 0700. The parent README explains restore
limits. Image and secrets have not been archived, and a full original-container
restore has not run: the local Docker credential helper is unavailable. This is
verified SQLite recovery and compatible live-read comparison, not full service
restoration proof. Current production was untouched.

## Reversible deactivation — 21:59 UTC

At 21:59:37–38 UTC, after a fresh exact-resource inventory and the independent
backup, proxy autostart was disabled and the pre-cutover Machine was stopped
with SIGTERM. The controlled stop is reversible and leaves its app, volume,
snapshots, images, secrets and IP allocations intact. The saved callback/client
inventory is still unproved; current Ironroad's working periodic discovery is
the available source-recovery path. No naturally logged post-stop workout is
claimed by this operation.

At 22:01:36 UTC, the Machine remained stopped after a 20-second request to its
old origin timed out. Every proxy service had autostart disabled. Its image,
mount and other service settings were unchanged. Current Ironroad's liveness
and authenticated skills both returned 200; its complete skill payload matched
the immediately pre-stop SHA-256
`3213b720ff5de7c5a193fd0eb3c4f3c0bfec28795a237cdae11bf950b139d224`
(fifteen skills, total level 196). Its canonical Machine, image and volume were
unchanged. The earlier historical monitoring caveat remains separate.

The private `legacy-backup/legacy-deactivation-receipt.json` records this action
and checks, alongside the preserved original service configuration. It preserves the original configuration of the reversible stop. After permanent
removal, the old start commands cannot restore the deleted service; database
recovery uses the independently retained SQLite backup.

At 22:04:41 UTC, after more than one configured 300-second interval, the old
Machine was still stopped with the same image/volume and autostart disabled.
Current source contact and completed scan advanced to 22:04:12 UTC; queued,
processing and failed imports were zero, `scanPending=false` and
`failureCode=null`. Both current health/authenticated reads still returned 200
and the complete skill payload still matched the pre-stop hash. The private
receipt records this verified observation. A new natural workout and inspection
of the saved callback/client settings remain distinct, unclaimed evidence.

## Permanent removal — verified 22:18 UTC

Fresh preflight matched the approved app, stopped Machine, encrypted volume,
image, disabled autostart, five snapshots, four secret names and two IP
allocations. The independent SQLite backup again passed its recorded checksum,
integrity and foreign-key checks. No target had changed.

The supported app-destruction command exited zero at **22:18:21 UTC**. By
**22:18:40 UTC**, the app was absent from the authenticated app inventory;
all other app names were unchanged. Machine, volume, snapshot, secret and IP
queries returned not-found under the deleted app. Image removal follows Fly's
documented app-destruction semantics; no independent registry pull was attempted.
The former origin did not serve the application (request unavailable).

Ironroad remained on the same canonical Machine, encrypted volume and image.
Public health and authenticated skills returned 200. Its complete skills payload
was byte-for-byte unchanged: fifteen skills, total level 196, SHA-256
`3213b720ff5de7c5a193fd0eb3c4f3c0bfec28795a237cdae11bf950b139d224`.
Discovery was configured, the latest completed source check was 22:14:16 UTC
(264 seconds old), and queued/processing/failed imports were zero with no pending
scan or failure code. This immediate postcheck did not itself observe a new
post-deletion cycle. The pre-existing monitoring response remained 503 solely
for six historical unscored workouts; no unrelated scoring repair was made.

The private `legacy-backup/legacy-permanent-retirement-receipt.json` records
approval, exact preflight targets, command result, absence checks and production
comparison. The independent database backup remains at its original protected
path with the same hash. No workout, device, credential or current deployment
mutation occurred. The temporary retirement-inventory exception is removed;
only five exact detection definitions remain exempt in the brand guard.

A bounded final read at **22:20:37 UTC** observed a successful new source contact
at **22:19:18 UTC**, after deletion. The whole-scan completion timestamp remained
22:14:16 and `scanPending=true`; no completed post-deletion whole scan is claimed.
Queued, processing and failed imports were zero with no failure code. Health and
authenticated skills still returned 200 and the complete payload still matched
the pre-deletion hash. This read is recorded as `independentFinalRead` in the same
private receipt; the earlier completed post-stop cycle remains separate evidence.
