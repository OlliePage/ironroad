# Ironroad production runbook

This runbook is for the current **single-user** deployment: Fly app
`ironroad`, one always-on Machine in `lhr`, one encrypted volume mounted at
`/data`, and SQLite at `/data/ironroad.sqlite`. It does not describe a
multi-machine SQLite topology. Do not add a second serving Machine while this
file is canonical.

The current image starts the HTTP listener only after GRDB has opened the file,
applied migrations, and recovered interrupted ingest claims. Migrations run in
the application process; there is no Fly release command because release
Machines do not mount the production volume.

Commands are labelled as follows:

- **READ-ONLY** inspects local or Fly state.
- **LOCAL COPY** changes only an explicitly named disposable copy.
- **PRODUCTION MUTATION** changes Fly, Hevy, a client credential, or canonical
  data. It requires an authorised maintenance window and resolved literal IDs.

Never paste secret values into this document, a ticket, a terminal command
argument, a screenshot, or a log. `fly secrets list` displays names and digests
and is safe to retain; `env`, `printenv`, shell tracing and raw HTTP headers are
not.

## 0. OUTSTANDING: the Ironroad rename has not been deployed

**Read this before any `fly deploy`.** The repository was renamed from Fitness
XP / FitScape to Ironroad on 2026-09-02. The code, `fly.toml` and this runbook
all now say `ironroad`. **Production does not.** It is still Fly app
`fitness-xp` at `fitness-xp.fly.dev`, serving from `/data/fitnessxp.sqlite`.

Deploying the current tree without performing the migration below will not fail
loudly. It will start against `/data/ironroad.sqlite`, find nothing, run every
migration from scratch, and serve an empty account. Every XP award, workout
trace, rolling best, Energy debit and equipment roll would still be on the
volume under the old filename, unread. The app would show level 1 in every
skill.

Fly cannot rename an application. The migration is therefore a new app, a new
volume, and a copied database.

### Migration procedure

Do this in one sitting, and not immediately before or after training — Hevy
webhook deliveries during the cutover are the thing most likely to be lost.

1. **Take a verified backup of the live database.** Follow section 2 in full,
   including `scripts/verify-sqlite-backup.sh`. Do not proceed on an unverified
   copy. Capture `-wal` and `-shm` alongside the main file as section 2
   describes; a main file alone can be missing committed transactions.

2. **Record the current state**, so the new app can be proven equivalent:

   ```sh
   curl -H "Authorization: $READ_API_KEY" https://fitness-xp.fly.dev/skills \
     > ./cutover/skills-before.json
   curl -H "Authorization: $READ_API_KEY" https://fitness-xp.fly.dev/workouts \
     > ./cutover/workouts-before.json
   ```

3. **Disable the Hevy webhook** at `hevy.com/settings?developer`, so no
   delivery is accepted by either app mid-cutover. Note the exact time.

4. **Create the new app and volume**, matching the existing sizing exactly —
   one always-on `shared-cpu-1x` 256 MB Machine in `lhr`:

   ```sh
   fly apps create ironroad
   fly volumes create data --app ironroad --region lhr --size 1 --encrypted
   ```

5. **Copy every secret across.** `fly secrets list` on the old app names them;
   the values must come from your password manager, never from the old app.
   `HEVY_API_KEY`, `HEVY_WEBHOOK_SECRET`, `BODY_MASS_KG`, `READ_API_KEY` and
   `APP_WRITE_API_KEY` are all required, and the server refuses to boot without
   any one of them.

6. **Deploy, then immediately stop the Machine** so nothing writes to the fresh
   empty database before the real one is in place:

   ```sh
   fly deploy --app ironroad
   fly machine stop --app ironroad <machine-id>
   ```

7. **Upload the backup under the new filename.** The rename of the file is
   deliberate and is the whole reason this step is not a no-op:

   ```sh
   fly ssh sftp shell --app ironroad
   put ./backup/fitnessxp.sqlite /data/ironroad.sqlite
   put ./backup/fitnessxp.sqlite-wal /data/ironroad.sqlite-wal
   put ./backup/fitnessxp.sqlite-shm /data/ironroad.sqlite-shm
   ```

   Then confirm ownership and permissions match what section 5 expects; a file
   uploaded as root is unreadable by the service user and the app will fail to
   open it.

8. **Start the Machine and prove equivalence.** Re-run the two commands from
   step 2 against `https://ironroad.fly.dev` and diff them against the captured
   files. Every skill level and every workout must match exactly. If they do
   not, stop and do not proceed — the old app is still intact and is still the
   source of truth.

9. **Re-point the Hevy webhook** to `https://ironroad.fly.dev/webhooks/hevy`
   with the same authorization header value, then follow section 6 to prove a
   real delivery scores and is idempotent.

10. **Re-pair the iPhone.** The bundle identifier changed to
    `uk.co.ollie.ironroad`, so iOS installs Ironroad as a new application. The
    Keychain record holding the server origin and both API credentials is gone,
    and so is the on-device Energy ledger and its HealthKit anchor. Enter the
    new origin and both keys in Settings, re-grant HealthKit sleep permission,
    and expect Energy to restart from its initial value. Server-held XP, levels,
    workouts and equipment are unaffected — only local Energy history is lost.

11. **Re-pair the Apple Watch**, which receives the read key from the phone.

12. **Leave the old app running and untouched for at least a fortnight.** It
    costs almost nothing and it is the only rollback that does not depend on a
    backup being good. Destroy it only after a full backup drill has passed
    against the new app.

### Until this is done

`fly.toml`, the `DATABASE_PATH` default and every URL in this repository refer
to an app that does not exist yet. Treat the repository as ahead of production.
Delete this section once the migration is complete and verified.

## Recovery objectives and invariants

This personal service has no replica. Until measured otherwise, use these
operating targets:

- RPO: the most recent verified Fly snapshot or encrypted off-platform backup.
- RTO: 60 minutes for a schema-compatible forward code recovery; four hours
  for tested volume restoration. A pre-Energy image is not a valid code-only
  rollback once the canonical database has reached v8 or accepted an
  Energy-era score.
- One writer, one serving Machine, one mounted canonical volume.
- `xp_award`, `xp_event`, immutable set traces and audited equipment drops are
  never manually updated, deleted or recomputed.
- A missing Energy attestation becomes the server's neutral `1.00x` timeout. An
  operator never invents a balance or submits a fabricated claim.
- Hevy retry/idempotency and the ingest ledger, not manual SQL, recover normal
  delivery failures.

If those RPO/RTO values are unacceptable, the next development task is an
automated, encrypted off-platform backup and restore test—not a second Machine
sharing SQLite.

## 1. Release preflight

Do this from the repository root. Stop if any gate fails.

1. Confirm the release is a reviewed commit or tag. Never deploy a dirty tree.

   ```sh
   git status --short
   git rev-parse HEAD
   git log -1 --oneline
   ```

2. Run the clean-checkout gates used by this repository.

   ```sh
   ./scripts/test.sh
   swift build -c release --product ironroad-server
   xcodegen generate
   xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
     -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
   xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
     -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
   docker build -t ironroad-server:preflight .
   git diff --check
   ```

3. **READ-ONLY:** validate the local Fly configuration and inventory. Copy the
   Machine ID, volume ID, current release version/image, region and sizes into
   the maintenance record. Do not derive a target inside a mutating command.

   ```sh
   fly version
   fly config validate
   fly status -a ironroad
   fly machine list -a ironroad
   fly volumes list -a ironroad
   fly releases -a ironroad --image
   fly secrets list -a ironroad
   fly checks list -a ironroad
   ```

   Expected topology: exactly one serving Machine in `lhr`, one
   `fitness_xp_data` volume mounted at `/data`, `auto_stop_machines = "off"`,
   `min_machines_running = 1`, and a passing `/health` check. The pre-Energy
   service requires `HEVY_API_KEY`, `HEVY_WEBHOOK_SECRET`, `BODY_MASS_KG`, and
   `READ_API_KEY`. The Energy-capable image additionally requires
   `APP_WRITE_API_KEY`; it may be absent at this initial inventory, but section
   4 must show it staged before deploy. Values must not be displayed.

4. **READ-ONLY:** take a redacted baseline. Read keys are entered silently and
   sent through stdin so they do not appear in the process list.

   ```sh
   curl -fsS https://ironroad.fly.dev/health -o /dev/null

   read -rsp 'READ_API_KEY: ' ops_read_key; printf '\n'
   printf 'Authorization: %s\n' "$ops_read_key" \
     | curl -fsS --header @- https://ironroad.fly.dev/skills \
     | jq '{skillCount: (.skills | length), totalLevel}'
   printf 'Authorization: %s\n' "$ops_read_key" \
     | curl -fsS --header @- https://ironroad.fly.dev/workouts \
     | jq '{workoutCount: (.workouts | length), latest: (.workouts[0] // null | {id, totalXP})}'
   unset ops_read_key
   ```

   Store only the redacted counts, total level, latest workout ID and release
   ID. The list endpoint is bounded, so `workoutCount` is a comparison marker,
   not the lifetime database row count.

5. Check that no workout is being completed during the window. Inspect recent
   logs for active ingest, failures or a restart loop.

   ```sh
   fly logs -a ironroad --no-tail
   ```

   Stop for `Workout ingest failed`, `XP written but ledger not updated`,
   `Cannot open the database`, `Cannot recover interrupted workout ingests`, or
   repeated Machine restarts. Resolve the incident before deploying.

## 2. Snapshot before every production migration

Fly volume snapshots avoid copying an active SQLite main file without its WAL.
Do not use `cp /data/ironroad.sqlite` or download only the main file from the
running Machine.

1. **PRODUCTION MUTATION:** after copying the literal volume ID from the
   read-only inventory, create a snapshot.

   ```sh
   fly volumes snapshots create <literal-volume-id> -a ironroad --json
   ```

2. **READ-ONLY:** record the returned snapshot ID and timestamp, then prove it
   appears in the list.

   ```sh
   fly volumes snapshots list <literal-volume-id> -a ironroad
   ```

3. If the snapshot cannot be created or listed, do not deploy. A snapshot ID
   is not a tested backup until the rehearsal below succeeds.

Scheduled snapshot retention should be at least 14 days for this app. Changing
it is a **PRODUCTION MUTATION** performed once with a literal volume ID:

```sh
fly volumes update <literal-volume-id> -a ironroad \
  --scheduled-snapshots --snapshot-retention 14
```

Verify the resulting setting with `fly volumes show <literal-volume-id> -a
ironroad`; do not assume the update succeeded.

## 3. Rehearse v1 through v9 on a copy

### What v9 does, and the two things to check

`v9-user-scoping` gives every user-owned table a `user_id` and backfills it to
`owner`. Most tables take a plain `ALTER TABLE ADD COLUMN`, because they are
keyed on a Hevy workout identifier and those are globally unique.

**Two tables are rebuilt rather than altered**, and a rebuild is where rows go
missing. `rolling_best` is keyed on `exercise_id` and `equipment_drop` on
`item_id` — both catalogue identifiers, so their primary keys were wrong for
more than one user, and SQLite cannot widen a primary key in place.
`exercise_template` is deliberately untouched: it caches Hevy's global library
and is shared.

After rehearsing against a production copy, check both:

```sh
# 1. Nothing is unowned. Every count must be zero.
sqlite3 COPY.rehearsal.sqlite "
  SELECT 'ingest', COUNT(*) FROM ingest WHERE user_id <> 'owner'
  UNION ALL SELECT 'rolling_best', COUNT(*) FROM rolling_best WHERE user_id <> 'owner'
  UNION ALL SELECT 'xp_award', COUNT(*) FROM xp_award WHERE user_id <> 'owner'
  UNION ALL SELECT 'xp_event', COUNT(*) FROM xp_event WHERE user_id <> 'owner'
  UNION ALL SELECT 'equipment_drop', COUNT(*) FROM equipment_drop WHERE user_id <> 'owner';"

# 2. The two rebuilt tables kept every row. Compare against the counts you
#    took from the same copy BEFORE rehearsing.
sqlite3 COPY.rehearsal.sqlite "
  SELECT 'rolling_best', COUNT(*) FROM rolling_best
  UNION ALL SELECT 'equipment_drop', COUNT(*) FROM equipment_drop;"
```

A row-count drop on either rebuilt table means stop and investigate; nothing
else in this migration can lose data.


The migration ledger must end in this order:

1. `v1`
2. `v2-workout-history`
3. `v3-skill-ledger-index`
4. `v4-recovery-energy-workout-debits`
5. `v5-recovery-energy-xp`
6. `v6-recovery-energy-xp-deadline`
7. `v7-recovery-energy-xp-evidence-version`
8. `v8-equipment-drops`

`v6` intentionally removes only the obsolete prototype-shaped, lowercase
48-hex pending challenges identified in its migration test. It does not change
base XP. `v7` stamps retained outcome rows with evidence/rules version 1. `v8`
adds the equipment table and partial unique equipped-slot index. A direct
production upgrade from the currently deployed pre-Energy schema is expected
to have no v5 prototype outcomes to remove.

### Local fixture rehearsal

The focused database suite constructs old schemas and proves additive behaviour.
The helper then imports the package's production persistence module and asks its
exact GRDB migrator to open an explicit disposable copy. It does not start the
HTTP server, retry worker, Energy timeout service or a network client.

```sh
./scripts/verify-sqlite-backup.sh \
  /absolute/path/to/source.sqlite \
  /absolute/path/to/release-2026-09-02.rehearsal.sqlite

./scripts/rehearse-sqlite-migrations.sh \
  /absolute/path/to/release-2026-09-02.rehearsal.sqlite \
  --confirm-disposable-copy
```

The backup helper uses SQLite's online backup API, incorporates committed WAL
content, creates mode-`0600` output, and runs `integrity_check` and
`foreign_key_check`. It refuses an existing destination. The migration helper
refuses `/data`, symlinks, open files, the `DATABASE_PATH` value, and names
without `.rehearsal.sqlite`. It preserves append-only row counts and the XP sum
and never deletes its copy.

### Rehearsal using the Fly snapshot

A quarterly restore drill, and every high-risk migration, should use the real
snapshot rather than only a fixture:

1. **PRODUCTION MUTATION:** restore the snapshot into a *new*, explicitly named
   volume. Never overwrite or detach the canonical volume for a rehearsal.

   ```sh
   fly volumes create fitness_xp_rehearsal_20260902 \
     --snapshot-id <literal-snapshot-id> --region lhr -a ironroad
   ```

2. Copy the current image reference from `fly releases --image`. Create an
   isolated Machine with the restored volume, no public ports, no DNS
   registration, a `sleep infinity` command and restart policy `no`. This is a
   **PRODUCTION MUTATION** because it creates billable Fly resources; use only
   literal image and volume IDs resolved in the maintenance record.

   ```sh
   fly machine run <literal-current-image-reference> sleep infinity \
     -a ironroad -r lhr \
     --volume <literal-rehearsal-volume-id>:/data \
     --skip-dns-registration --restart no --detach
   ```

3. **READ-ONLY:** inspect the isolated volume contents without printing file
   bodies, then download the main database and every present `-wal`/`-shm`
   sidecar into a new local directory on an encrypted workstation.

   ```sh
   fly ssh sftp find /data -a ironroad --machine <literal-isolated-machine-id>
   fly ssh sftp get /data/ironroad.sqlite \
     ./restore-drill/ironroad.sqlite \
     -a ironroad --machine <literal-isolated-machine-id>
   fly ssh sftp get /data/ironroad.sqlite-wal \
     ./restore-drill/ironroad.sqlite-wal \
     -a ironroad --machine <literal-isolated-machine-id>
   fly ssh sftp get /data/ironroad.sqlite-shm \
     ./restore-drill/ironroad.sqlite-shm \
     -a ironroad --machine <literal-isolated-machine-id>
   ```

   A sidecar may legitimately be absent. Keep any sidecars that are present
   adjacent to the main file, then run `verify-sqlite-backup.sh` to consolidate
   the downloaded snapshot into a new `.rehearsal.sqlite` and run the migration
   helper against that output.

4. **PRODUCTION MUTATION:** stop the isolated Machine after the files are
   obtained. Stopping is reversible. Do not destroy the Machine or volume as
   part of this runbook; retain them until the drill is signed off and make
   cleanup a separate, explicitly reviewed action.

   ```sh
   fly machine stop <literal-isolated-machine-id> -a ironroad
   ```

5. Record snapshot ID, source release, final eight migration identifiers,
   integrity result, protected row-count result and duration. Never attach the
   rehearsal volume to the serving Machine.

Local database copies contain private workout history. Keep them only on
encrypted storage with mode `0600`; never upload a plaintext copy to a ticket,
chat, source control or generic cloud drive.

## 4. Energy and equipment deployment order

Use a short no-workout maintenance window. The correct mixed-version order is
server schema/read compatibility first, then the iPhone writer, then Watch.

1. Complete preflight, baseline, snapshot and snapshot-backed rehearsal.
2. Ensure `APP_WRITE_API_KEY` is staged before the new server boots. Generate a
   random value of at least 32 characters, distinct from the webhook and read
   keys. Enter it silently and stream it to Fly over stdin so it is absent from
   shell history and process arguments:

   ```sh
   set +x
   read -rsp 'New APP_WRITE_API_KEY: ' ops_new_write_key; printf '\n'
   printf 'APP_WRITE_API_KEY=%s\n' "$ops_new_write_key" \
     | fly secrets import --stage -a ironroad
   unset ops_new_write_key
   fly secrets list -a ironroad
   ```

   This is a **PRODUCTION MUTATION**. The list must show the name as staged;
   only the digest is retained. Do not re-enable shell tracing in a terminal
   that still contains secret variables.

3. **First non-root image only:** the new container runs as numeric UID/GID
   `10001:10001`, while an existing Fly mount keeps its old ownership instead
   of the image's `/data` ownership. During the maintenance window, while the
   existing root-running image still owns the only serving Machine, first
   inspect the dedicated volume without listing private filenames:

   ```sh
   fly ssh console -a ironroad --machine <literal-machine-id> \
     --command 'stat -c "%u:%g %a %n" /data /data/ironroad.sqlite /data/webhook-archive; find /data -xdev -printf "%U:%G\n" | sort | uniq -c'
   ```

   Confirm this is the literal `fitness_xp_data` mount from preflight, no ingest
   is active, and the pre-deploy snapshot is recorded. Then make the one-time
   ownership transition. `-xdev` prevents traversal outside that mounted
   filesystem and `chown -h` does not dereference symlinks:

   ```sh
   fly ssh console -a ironroad --machine <literal-machine-id> \
     --command 'find /data -xdev -exec chown -h 10001:10001 {} + && chmod 0700 /data'
   ```

   This is a **PRODUCTION MUTATION**. Do not substitute a variable, glob, or
   broader path. Before deploying, prove the database, archive and volume are
   usable under the exact future numeric identity:

   ```sh
   fly ssh console -a ironroad --machine <literal-machine-id> \
     --command 'setpriv --reuid=10001 --regid=10001 --clear-groups sh -c "test -r /data/ironroad.sqlite && test -w /data/ironroad.sqlite && test -r /data/webhook-archive && test -w /data/webhook-archive && test -x /data && test -w /data" && echo permissions-ok'
   ```

   Stop if `setpriv` is absent or `permissions-ok` is not printed; do not infer
   access from `stat` alone. Re-running the exact ownership transition is safe
   for this dedicated single-app volume, but it is not a normal per-deploy step.

4. **PRODUCTION MUTATION:** deploy the reviewed commit with one-Machine
   semantics. `immediate` accepts a brief outage and avoids trying to run two
   servers against one SQLite volume.

   ```sh
   fly deploy -a ironroad --ha=false --strategy immediate
   ```

   At startup the server atomically applies v4–v8 as needed. Do not add a
   separate migration command and do not scale to two.

5. Run all server checks in the next section. If any fail, execute the rollback
   decision tree before installing a new client.
6. On a normally signed physical iPhone, update the Keychain connection
   profile with the existing server URL/read key and the new write key. The
   write key stays on iPhone and must not be copied to Watch.
7. Open the app and allow its serialized refresh to drain workout debits before
   submitting pending Energy challenges. Verify no request loop or `409`/`412`
   error appears. Workouts created between server and phone rollout remain
   pending and eventually use neutral `1.00x`; they must never be manually
   forced to a tired tier.
8. Install the paired Watch build and verify the revisioned Energy snapshot,
   Skills and Adventure Log. The Watch receives neither write key nor HealthKit
   sleep data.
9. Complete one small real Hevy workout. Verify one debit, one pending-to-
   terminal Energy result, one append-only award, and either zero or one audited
   unique weapon drop. A missing Ironbound Barbell is normal: the roll is
   probabilistic and historical workouts are not rerolled.

## 5. Post-deploy health, authentication and data checks

### Public and negative checks

These are **READ-ONLY** and contain no credentials:

```sh
curl -sS -o /dev/null -w 'health %{http_code}\n' \
  https://ironroad.fly.dev/health
curl -sS -o /dev/null -w 'skills without key %{http_code}\n' \
  https://ironroad.fly.dev/skills
curl -sS -o /dev/null -w 'equipment without key %{http_code}\n' \
  https://ironroad.fly.dev/equipment
curl -sS -o /dev/null -w 'energy without key %{http_code}\n' \
  'https://ironroad.fly.dev/energy/workout-debits?after=0&limit=1'
```

Expected: `200`, then `401`, `401`, `401`. `/health` is liveness only and
deliberately does not call Hevy or inspect personal data.

### Authenticated read checks

Enter the key silently and emit only summaries:

```sh
read -rsp 'READ_API_KEY: ' ops_read_key; printf '\n'

printf 'Authorization: %s\n' "$ops_read_key" \
  | curl -fsS --header @- https://ironroad.fly.dev/skills \
  | jq '{skillCount: (.skills | length), totalLevel}'

printf 'Authorization: %s\n' "$ops_read_key" \
  | curl -fsS --header @- https://ironroad.fly.dev/equipment \
  | jq '{items: [.items[] | {id: .item.id, equipped: .isEquipped}]}'

printf 'Authorization: %s\n' "$ops_read_key" \
  | curl -fsS --header @- \
    'https://ironroad.fly.dev/energy/workout-debits?after=0&limit=1' \
  | jq '{schemaVersion, debitCount: (.debits | length), nextCursor, hasMore}'

printf 'Authorization: %s\n' "$ops_read_key" \
  | curl -fsS --header @- \
    'https://ironroad.fly.dev/energy/xp-challenges?limit=100' \
  | jq '{schemaVersion, pendingCount: (.challenges | length), oldestDeadline: ([.challenges[].deadlineAt] | min // null)}'

unset ops_read_key
```

Expected: fifteen skills; total level no lower than baseline; valid JSON for
equipment, debit feed and challenge feed. Inventory may be empty. A pending
challenge during phone rollout is not itself a failure.

### Non-mutating write-key proof

There is no write-health endpoint. An authenticated, intentionally malformed
equipment body is rejected with `400` before it reaches the store and therefore
proves routing/authentication without equipping anything:

```sh
read -rsp 'APP_WRITE_API_KEY: ' ops_write_key; printf '\n'
printf 'Authorization: %s\nContent-Type: application/json\n' "$ops_write_key" \
  | curl -sS --header @- -X PUT --data-binary '{' \
    -o /dev/null -w 'write auth %{http_code}\n' \
    https://ironroad.fly.dev/equipment/slots/weapon
unset ops_write_key
```

Expected: `400`. `401` means the client/Fly write keys differ; `404` means the
new route is not running; `503` means the equipment store was not wired.

Finally inspect:

```sh
fly status -a ironroad --deployment
fly checks list -a ironroad
fly machine list -a ironroad
fly releases -a ironroad --image
fly logs -a ironroad --no-tail
```

Record the new release/image, one healthy Machine and absence of the critical
patterns named in preflight.

## 6. Prove Hevy delivery and idempotency

Do not fabricate a production workout ID and do not use a historical workout to
fish for an equipment drop.

1. In Hevy, confirm the callback is exactly
   `https://ironroad.fly.dev/webhooks/hevy` and its Authorization value is the
   same `HEVY_WEBHOOK_SECRET` digest represented in Fly. Neither UI can reveal
   the other side; compare from the password manager, not screenshots.
2. Record the redacted `/skills` and `/workouts` baseline.
3. Log and finish one short, recognisable real workout in Hevy.
4. Hevy should receive a prompt 2xx acknowledgement. Within normal processing
   time, `fly logs --no-tail` should contain `Workout scored` followed by
   `Workout ingested` for the same workout ID. Do not retain full logs publicly.
5. The authenticated `/workouts` response should contain that ID once. Its
   detail route must reconcile set → exercise → workout XP. `/energy/workout-
   debits` must contain one debit and the phone must turn its pending challenge
   into one terminal outcome.
6. If Hevy permits a test redelivery, redeliver the same event once. Otherwise,
   wait for a natural retry only; do not create one through raw SQL. Expected
   log: `Duplicate webhook delivery ignored`, with no new award, debit, set
   trace or equipment roll.

An accepted webhook followed by `Workout ingest failed` is not lost. The
five-minute worker retries failed rows, and startup recovery handles interrupted
in-flight rows. Investigate the dependency/configuration failure instead of
manually appending XP.

## 7. Rollback decision tree

The Energy release is a **forward-only server compatibility boundary**. The
current server applies pending-as-zero and terminal rational multipliers when it
reads immutable base XP, and its lifecycle service finalises expired pending
rows at neutral `1.00x`. A pre-Energy image does neither. Although SQLite can
open the additive tables, that older code would expose pending base XP
immediately, ignore every Fresh/Low/Exhausted multiplier, and write new workouts
without an Energy outcome. “The old process starts” is therefore not evidence
that it is safe.

Once the canonical migration ledger contains `v8-equipment-drops`, or once any
workout has an Energy debit/outcome, **never attach a pre-Energy image to that
canonical volume**. The normal recovery is a forward-fix image that understands
v1 through v9. The only pre-Energy recovery is a maintenance restoration of the
tested pre-migration snapshot, with explicit acceptance that every canonical
change after that snapshot will be lost.

### Server is unhealthy before migration completes

GRDB applies each migration transactionally. Do not repair the canonical file
by hand.

1. Capture `fly status`, checks and logs.
2. Create another volume snapshot before any recovery experiment.
3. Inspect a copy or isolated restore, not the live file, to establish the
   migration ledger and whether any `recovery_energy_xp_outcome` rows exist.
4. If the ledger is still exactly the pre-Energy v1-v3 set and no Energy-era
   score exists, a code-only rollback to the recorded pre-Energy image may use
   the unchanged canonical volume. Record that evidence before the mutation.
5. If the ledger has advanced beyond v3, or any Energy debit/outcome exists, do
   not start the pre-Energy image. Build and deploy a reviewed forward fix from
   the Energy baseline using `--ha=false --strategy immediate`.
6. If no forward fix can boot, enter maintenance and follow the tested restore
   path below: preserve the current volume, restore the verified pre-migration
   snapshot onto a new volume, and run the matching pre-Energy image only
   against that restored copy. Record and explicitly accept loss of every
   workout, award, Energy result, equipment change, and ingest-state transition
   newer than the snapshot.
7. Repeat public, negative-auth and authenticated baseline checks. For a forward
   fix, also prove Energy timeout and projected totals before reopening ingest.

### Server is healthy but phone/Watch behaviour is wrong

Do not restore the database or roll the server back to a pre-Energy image.
Restoring would discard legitimate post-snapshot workouts, while old server
code would misread the v8 base-XP/outcome model.

1. Stop distributing the new client build.
2. Leave the Energy-capable server running so pending rows retain their
   pending-as-zero projection and can reach the neutral timeout.
3. If server behaviour is implicated, deploy a reviewed forward fix based on
   the Energy/v8 server; do not deploy the pre-Energy image.
4. Reinstall the last signed iPhone/Watch build and restore its matching
   Keychain profile.
5. Leave pending Energy rows alone. The Energy-capable server's neutral timeout
   is the safe old-client compatibility path; a pre-Energy server has no such
   service.

### Bad data or SQLite corruption is proven

Restoration is a last resort because it loses canonical changes after the
selected snapshot.

1. End ingest by scheduling a maintenance window and stopping the one serving
   Machine with its literal ID. This is a **PRODUCTION MUTATION** but reversible:

   ```sh
   fly machine stop <literal-serving-machine-id> -a ironroad \
     --signal SIGTERM --timeout 300
   ```

2. Snapshot the damaged volume for forensics. Never overwrite or destroy it.
3. Restore the candidate snapshot to a new volume and perform the isolated
   restore drill from section 3. Confirm integrity, migrations, baseline XP and
   the latest expected workout.
4. Select an image that is compatible with the restored snapshot's migration
   ledger. A v8 snapshot requires an Energy-capable v1-through-v8 image; never
   pair it with the pre-Energy image.
5. **PRODUCTION MUTATION:** clone the stopped source configuration while
   explicitly attaching the tested restored volume. Keep it out of service
   discovery during validation:

   ```sh
   fly machine clone <literal-stopped-source-machine-id> -a ironroad \
     --attach-volume <literal-tested-restored-volume-id>:/data \
     --name ironroad-recovery --skip-dns-registration --detach
   fly machine update <literal-recovery-machine-id> -a ironroad \
     --image <literal-known-good-image-reference> \
     --skip-dns-registration --yes
   ```

   Confirm from `fly machine status --display-config` that exactly the restored
   volume is mounted at `/data`; stop immediately if Fly also created or
   attached an empty volume.
6. Validate Machine status, logs and local health through Fly's private access.
   After sign-off, promote that same replacement by updating it with
   `--skip-dns-registration=false`; do not start the stopped old writer.
7. Verify all endpoints, Hevy delivery and the physical phone before declaring
   recovery. Keep the stopped old Machine/volume and forensic snapshot until
   the incident review closes.

Never delete the old volume as part of restoration. Cleanup is a separate
change after the recovery point and post-snapshot data loss have been signed
off.

## 8. Backup retention and disk monitoring

### Cadence

- Fly scheduled snapshots: daily, retained 14 days.
- Manual snapshot: immediately before every migration, credential incident or
  data-repair attempt.
- Snapshot-backed restore rehearsal: quarterly and before a schema change with
  destructive SQL.
- Encrypted off-platform backup: weekly once automation exists; until then,
  create one during the quarterly drill and keep it on access-controlled,
  encrypted storage.

Record snapshot/backup ID, creation time, source release, byte size, integrity
result and latest included workout ID. Never record keys or raw workout bodies.

### Capacity thresholds

**READ-ONLY**, weekly and before a deploy:

```sh
fly volumes show <literal-volume-id> -a ironroad
fly ssh console -a ironroad --machine <literal-machine-id> \
  --command 'df -h /data; du -sh /data/ironroad.sqlite* /data/webhook-archive 2>/dev/null || true'
```

- Warn at 70% filesystem use.
- Page/act at 85%.
- Do not deploy above 90%.
- Investigate unexpected WAL or archive growth before restarting.

Volume extension is one-way and is a **PRODUCTION MUTATION**. Snapshot first,
then use a literal larger size and verify `df` afterwards:

```sh
fly volumes extend <literal-volume-id> -a ironroad --size <literal-gigabytes>
```

The webhook archive contains only allowlisted `content-type`/`user-agent`
headers, never Authorization, but its body may identify a workout. Any new file
is an incident signal. Retain it until the payload shape is understood and the
workout is recovered, then retain for 30 more days. Reviewed archive deletion
is deliberately not automated here.

## 9. Monitoring and alert policy

Until automated observability is added, use these minimum checks:

- External `/health`: every minute; alert after two consecutive failures.
- Authenticated `/skills`: every five minutes from a secret-capable monitor;
  emit status/latency only, never response bodies.
- Fly Machine/check/volume state: every five minutes.
- Log alerts: immediately for `critical`, `Workout ingest failed`, `Could not
  schedule failed workout retries`, `Could not finalize expired Energy XP`,
  `Cannot open the database`, and restart loops.
- Energy challenge age/count: hourly. A challenge beyond its deadline should
  be finalized neutral by the server sweep; a growing overdue count is an
  incident.
- Volume use and archive count: daily; use the thresholds above.
- End-to-end real Hevy canary: after every deploy and at least monthly.

The current service has no durable log drain or metrics exporter. Adding those,
plus a backup job that exercises restore, remains a production-readiness task.

## 10. Credential rotation

All three auth values must remain distinct. The Watch receives only the read
credential; the iPhone holds read and write credentials in its device-only
Keychain; the Hevy API key and webhook secret remain server-side.

General rules:

1. Use a no-workout maintenance window and take a snapshot.
2. Disable shell tracing (`set +x`), generate/store the new value in the
   password manager, enter it silently, and use `fly secrets import --stage`
   over stdin. Never pass the value as `NAME=value` in an argument.
3. Record only the secret name and old/new Fly digests.
4. Deploy once, run negative and positive auth checks, then unset shell
   variables.
5. Revoke the old provider credential only after the new path is proven.

### `READ_API_KEY` or `APP_WRITE_API_KEY`

The server currently supports one value for each, so rotation has a brief
client cutover window:

1. Prepare a signed iPhone build/profile ready to receive both new values.
2. Stage the new Fly secret and deploy.
3. Immediately save the new profile in iPhone Settings. Copy only the new read
   profile to the paired Watch; never copy the write key.
4. Prove authenticated reads and the malformed-body `400` write check.
5. If the client cannot be updated, stage the old value again and redeploy.

Dual-key overlap is not implemented. If zero-downtime rotation becomes a
requirement, add bounded previous/current key support before the next rotation.

### `HEVY_API_KEY`

1. Create the replacement in Hevy without revoking the old key if the provider
   permits overlap.
2. Stage/deploy the new Fly value.
3. Complete the real Hevy delivery proof.
4. Revoke the old key. If overlap is unavailable, do the same steps back-to-
   back during a no-workout window and watch failed-ingest retries.

### `HEVY_WEBHOOK_SECRET`

Only one value is accepted, and Hevy and Fly must match exactly, including any
`Bearer ` prefix.

1. Choose a no-workout window and record the last accepted workout.
2. Stage the new Fly value.
3. Change the Hevy webhook Authorization value and immediately deploy the staged
   Fly secret. The mismatch window must be as short as possible.
4. Complete a real test workout and verify the expected two log messages.
5. On failure, restore the old value on both sides; do not weaken or disable
   webhook authentication.

## 11. Incident checks

### `/health` is down

1. Check Fly status, health checks, Machine state and recent releases.
2. Look for boot configuration, database-open, migration, memory or disk errors.
3. Confirm the volume is attached at `/data` and capacity is below 85%.
4. Snapshot before any restart or recovery deployment if the database opened at
   all.
5. Prefer a schema-compatible forward fix. Never deploy a pre-Energy image
   against a v8/Energy-era canonical volume; use the section 7 decision tree if
   restoration is being considered.

### Reads return `401`

1. Confirm the app URL and that the request sends the read key, not the webhook
   or write key.
2. Compare the Fly digest with the password-manager version through a staged
   re-import; never reveal either value.
3. Check whether a rotation deployed before the physical client was updated.
4. Do not reuse one credential to make the error disappear.

### Hevy accepted a webhook but XP does not appear

1. Search logs by workout ID for ingest, scoring and ledger messages.
2. `Workout ingest failed` should be retried every five minutes. Check Hevy API
   availability/key before restarting.
3. If the body was unparseable, preserve the archive file; inspect it only in a
   private environment and update the decoder before an authorised replay.
4. If `XP written but ledger not updated` appears, do not replay manually;
   startup recovery repairs the ledger against the award sentinel.
5. Never insert or update `xp_event` by hand.

### Workout exists but XP looks missing or reduced

1. Read `/workouts/{id}` and check its Energy outcome. Base XP is immutable;
   displayed effective XP may be pending or multiplied by the terminal tier.
2. Check `/energy/xp-challenges` and phone connectivity. Let the neutral timeout
   handle unavailable evidence.
3. Reconcile set attributions to exercise and workout totals. If they disagree,
   preserve the database and release ID and treat it as a code incident.
4. Do not manufacture correction events or Energy attestations.

### Ironbound Barbell does not appear

1. Confirm `/equipment` is authenticated and healthy.
2. The item is unique and probabilistic; no drop is the common valid result.
3. A successful drop stays hidden while its source workout's Energy outcome is
   pending. Finalize normally from iPhone or wait for neutral timeout.
4. Retries do not reroll, and historical workouts do not receive new rolls.
5. Do not add an `equipment_drop` row manually.

### Disk pressure or suspected corruption

1. Stop new releases, inspect `df`, main/WAL sizes and archive count.
2. At 85%+, snapshot and extend the volume before attempting maintenance.
3. For I/O errors or corruption, stop the serving Machine, snapshot the damaged
   volume and rehearse recovery on a new volume. Never run repair SQL against
   the only canonical copy.

## Maintenance record template

```text
Window (UTC):
Operator / authorisation:
Git commit or tag:
Previous Fly release + image:
New Fly release + image:
Serving Machine ID:
Canonical volume ID / size / use:
Volume ownership 10001:10001 / permissions-ok proof:
Pre-deploy snapshot ID / timestamp:
Rehearsal volume + isolated Machine IDs:
Migration ledger v1...v8 verified:
integrity_check / foreign_key_check:
Baseline total level / latest workout ID:
Post-deploy total level / latest workout ID:
Public 200 + negative 401 checks:
Authenticated skills/equipment/Energy checks:
Write-key malformed-body 400 check:
Physical iPhone + paired Watch proof:
Real Hevy workout + duplicate/idempotency proof:
Recovery image / compatible migration ledger / snapshot selected:
Post-snapshot loss explicitly accepted (if restoring):
Incidents / follow-up tasks:
```
