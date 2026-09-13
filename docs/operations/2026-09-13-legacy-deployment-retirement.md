# Pre-cutover deployment retirement

**Checked:** 2026-09-13, approximately 21:30–21:42 UTC.
**Roadmap:** `pl-legacy-deployment-retirement`.
**Status:** reversibly deactivated; permanent resource removal remains pending.

The current production service uses Ironroad throughout. The separate
pre-cutover Fly app still exposes an obsolete deployment name. Its Machine,
storage, credentials and images can be retired independently of current
production. The initial audit changed no Fly, Hevy, device or database state; subsequent
reversible deactivation is recorded below. All
authenticated responses were reduced to counts/statuses in memory; no keys,
workout bodies or raw Machine configuration were retained.

## Observed inventory before deactivation

The exact obsolete identifiers below are retained only to identify the resources
an operator would retire. Remove these executable targets from the active
checklist after retirement has been verified.

| Item | Pre-cutover environment | Current production |
| --- | --- | --- |
| Fly app | `fitness-xp` | `ironroad` |
| Latest release | v4, 2026-09-02 10:05:25 UTC | v10, 2026-09-13 09:54:51 UTC |
| Serving Machine | `784ed544ae5558` | `7811d23eb2e278` |
| State / region | started / `lhr` | started / `lhr` |
| Machine last update | 2026-09-02 12:04:25 UTC | 2026-09-13 09:54:59 UTC |
| Encrypted 1 GB volume | `vol_v8edn3g1e7yxw2yv` | `vol_re1edo289g9k26l4` |
| Volume mount | `/data` | `/data` (`ironroad_data`) |
| Proxy autostart / autostop | true / false | true / false |
| Public health / Fly service check | 200 / passing | 200 / passing |

The pre-cutover app has one Machine and one volume. Its image digest is
`sha256:adec3b635f6111e4e0941f42ff2e31fde14d9a17a20a04be8128c8901319e718`.
It retains four deployed secret names: `BODY_MASS_KG`, `HEVY_API_KEY`,
`HEVY_WEBHOOK_SECRET`, and `READ_API_KEY`. Values were not compared, rotated or
copied. Its shared IPv4 address is `66.241.125.235`; its IPv6 allocation is
`2a09:8280:1::180:fb26:0`. No custom certificates were listed.

Automatic volume backup is enabled with five-day retention. Five snapshots were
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
no executable dependency on the pre-cutover app name. The residual app references
are operational history and the old rename helpers being removed by the wider
migration. Fly confirms physically separate mounted volumes. These checks prove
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
- [ ] R3 — Re-read the provider callback and identify any remaining external
  monitors/client profiles using the old origin. Explain or explicitly accept
  the bounded-history monitoring condition before declaring retirement ready.
- [x] R4 — Preserve a verified independent backup if old R&D data is to survive
  app removal, or record explicit acceptance that this old data will be discarded.
- [x] R5 — Disable proxy autostart and stop the exact pre-cutover Machine;
  verify current Ironroad reads and normal workout discovery remain intact.
- [ ] R6 — After an agreed observation interval and explicit approval of the
  deletion scope below, destroy the pre-cutover app and verify its removal.
- [ ] R7 — Replace obsolete executable targets in current documentation with
  the completed retirement receipt; move the roadmap node only on that evidence.

## Recommended next action: retain data, then remove the obsolete app

First resolve R3. A stop is reversible, but **stop alone is insufficient** because
the observed proxy autostart setting would restart the Machine on a later request.
Fly documents this [proxy behaviour](https://fly.io/docs/launch/autostop-autostart/).
The following proposal changes only the named old Machine. It was executed
later in this migration; see the deactivation receipt below.
Use an agreed no-workout window, fresh inventory, and record the original image,
mount and service settings before executing it. Replace the app placeholder with
the literal inventory value after revalidation; do not use the current checkout's
Fly app as the target.

```sh
fly machine update 784ed544ae5558 -a <verified-pre-cutover-app> \
  --autostart=false --skip-start --yes
fly machine stop 784ed544ae5558 -a <verified-pre-cutover-app> \
  --signal SIGTERM --timeout 300
```

Verify the image and mount are unchanged, every proxy service has autostart
disabled, and the Machine remains stopped after a request to the old origin.
Current Ironroad must still pass public health, authenticated skills and discovery
checks with unchanged progress. Preserve the existing monitoring caveat rather
than requiring an unrelated history replay. Observe at least one normal source
check and the next naturally logged workout before permanent removal; record any
old-client requests or failures. Do not manufacture a workout to force completion.

If a dependency emerges, restoration is:

```sh
fly machine update 784ed544ae5558 -a <verified-pre-cutover-app> \
  --autostart=true --skip-start --yes
fly machine start 784ed544ae5558 -a <verified-pre-cutover-app>
```

This restores the pre-cutover environment only. It does not revert Ironroad or
merge old data into the canonical database. No app data is deleted by the proposed
stop; the old name, volume, images, secrets and storage charges remain until R6.

## Permanent removal scope

The proposed final command is:

```sh
fly apps destroy <verified-pre-cutover-app> --yes
```

That operation removes the pre-cutover app, its Machine, volume **and volume
snapshots**, app secrets, images and IP allocations. Its stored R&D history
becomes inaccessible unless independently preserved. A snapshot inside that same
app is therefore insufficient protection. This is Fly's documented
[app-deletion behaviour](https://fly.io/docs/apps/delete/).

If preservation is selected, take a consistent SQLite backup with its committed
WAL content and any required archive files, store it outside the app on protected
storage, record its checksum, verify integrity/foreign keys, and rehearse opening
a disposable copy with the compatible old image. Do not download only a live
SQLite main file. The backup itself retains historical content; it is not a
literal historical erasure. Alternatively, explicit acceptance may waive retention
of this old R&D data. Neither choice authorises deleting current production data.

Approval must identify the obsolete app and accept removal of all its listed
resources. After approval, re-list the exact targets immediately before deletion
and stop if they differ. Verify the app is absent, its old origin no longer serves
the application, and current Ironroad remains on the same Machine/volume with
unchanged authenticated progress and working discovery. Record the time and
redacted result here. The present migration instruction has not been treated as
approval to discard cloud data, and no deletion has run.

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
and checks, alongside the preserved original service configuration. The restore
commands above re-enable autostart and start only this obsolete environment.
Permanent deletion remains pending approval and the recorded observation checks.

At 22:04:41 UTC, after more than one configured 300-second interval, the old
Machine was still stopped with the same image/volume and autostart disabled.
Current source contact and completed scan advanced to 22:04:12 UTC; queued,
processing and failed imports were zero, `scanPending=false` and
`failureCode=null`. Both current health/authenticated reads still returned 200
and the complete skill payload still matched the pre-stop hash. The private
receipt records this verified observation. A new natural workout and inspection
of the saved callback/client settings remain distinct, unclaimed evidence.
