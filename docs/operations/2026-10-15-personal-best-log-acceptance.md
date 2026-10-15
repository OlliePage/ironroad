# Normal HTTPS Log acceptance fixture — 15 October 2026

**Executed and passed.** `fullshell002` on signed source `2eed0ff4` passed one test,
zero failures/skips. The real app connected through Settings → Connection using
its own loopback HTTPS setup code, saved Keychain credentials, then read the
actual Log list/detail and cold re-entry through normal models. The exact
approved rosette and source-derived 80 → 90 kg estimate are visible in the
[committed runtime package](captures/2026-10-15-personal-best/manifest.json).
Canonical before/after XP remained 436.40997035402467; explicit original history
remained frozen with no best evidence. Native regressions passed 28 tests and
final host verification passed 4,169 tests in 492 suites. See the
[final qualification receipt](2026-10-15-personal-best-presentation.md).

The recipe below retains the historical source-preparation boundary and its
private-input constraints. Earlier OFF/unrun/hold statements are historical;
the approved flag is ON, qualified locally, with root owning merge and shipping.

## Private runner inputs

The future isolated runner supplies `IRONROAD_BEST_ACCEPTANCE_URL`, `IRONROAD_BEST_ACCEPTANCE_SETUP_CODE` and `IRONROAD_BEST_ACCEPTANCE_WORKOUT_ID` in its private xctestrun environment, never Git, launch arguments, shell output or screenshots. The test accepts an explicit-port HTTPS origin whose host is localhost, 127.0.0.1 or IPv6 loopback. It decodes the setup code and requires version 1, exactly the same URL and full read/app/notification credentials. Its direct reads use the raw read key in Authorization and refuse redirects. The code is not a secret-hiding envelope; treat the runner configuration, typing logs and result bundle as private. Redact typing events before sharing logs, and never capture Connection or dump its hierarchy.

The app build must omit bundled `Secrets/worlds.json` / `BundledWorlds.json`, verified from its actual built bundle before normal relaunch. This prevents an unconfigured normal launch from contacting a bundled world if the save failed. Use only the controller-assigned disposable simulator. Sign the simulator build with supported ad-hoc signing (`CODE_SIGNING_ALLOWED=YES`, `CODE_SIGN_IDENTITY=-`); an unsigned simulator build cannot reliably save this normal Keychain profile. Trust only this run's own localhost certificate on that simulator using the supported simctl keychain command. Neither signing, certificate trust nor simulator runtime is performed by this source checkpoint.

## Reproducible seed recipe

Use the existing `ironroad-qa-server` executable and production `ServerComposition`, with a fresh task-owned `QA_DATA_DIR`, random local keys/port, scoped TLS certificate and explicit external scratch/cache/tmp paths. Read-only recipe sources inspected in place were `Scratch/ironroad/sh-skill-page-history/run_local_qa.py` and `prepare_local_ui_configuration.py`; no private configuration, keys, database or build outputs were copied. Our own scoped `run_local_qa.py` follows that launch pattern, but it is stopped under the capacity hold. Generate this run's certificate with repository `scripts/make-qa-certificate.sh`; do not reuse another task's private key or trust bypass.

Seed synthetic data only through the existing QA fixture and normal ingest boundaries:

1. PUT a small Hevy-format template array to `/dev/hevy/exercise-templates`, authenticated with the own webhook secret. Use one known built-in weighted/repetition bench template (for example `79D0BB3A`, `Bench Press (Barbell)`, `weight_reps`, primary chest). The actual JSON shape is in `Tests/IronroadQATests/QADevFixtureRouteTests.swift` and `HevyExerciseTemplate` CodingKeys; no personal captures are required.
2. POST two uniquely identified Hevy workout fixtures to `/dev/hevy/workouts`. Give both one matching normal working set, strictly increasing ended timestamps, and weights/repetitions such as an earlier 80 kg single and a later 90 kg single. Keep the later workout within the normal recent-workout page. Use the actual snake-case Hevy codec fields, including exercise_template_id, weight_kg, reps and explicit set indices. No warm-up-only, assisted, bodyweight or timed metric substitutes.
3. Submit each ID to the normal `/webhooks/hevy` route using the own webhook secret and `workoutId` body. Wait for `/dev/ingest/:id` completion. `/dev/sync` can discover stashed workouts through the real WorkoutImportService, but **does not run the counting-only LiftHistoryImportService**. Do not use its 200 response as complete-history evidence.
4. Complete normal counting-only import after all fixtures are available and a cutoff exists. A controlled stop/restart of this task's own QA service, retaining only its own disposable data/stash, lets the normal history service inspect the complete stash on startup; no direct importer-table or XP SQL poke. The normal service may wait if started without a cutoff, so do not claim timing or completion from startup alone. Check actual `/workouts/:id` evidence and list flag before proceeding. Do not borrow another task's running server or mutate its database.
5. Resolve any pending Energy outcome using the QA clock/sweep or a supported QA attestation, according to the current deadline policy, then preserve the authoritative responses. Keep this fixture free of Memory bonus/activity credit and unrelated diaries/visitor/outcome interruptions. The test requires positive, finite, stable XP and equal list/detail totals; no arbitrary award amount is invented.

Before UI execution, verify the baseline has no best, the later row has `hasNewBest: true`, and its current detail has exactly one `newBests` item with `ruleVersion: 1` and `provenance: computedFromCompleteHistory`. The evidence must reference the actual scored non-warm-up exercise/set/template, with identical weight and repetitions, a positive earlier estimate and a strict improvement at 0.1 kg precision. Details must be available, current (not frozen/original or removed), and the template must be a supported lifting metric. The server derives the estimates; the test reads them rather than manufacturing a badge or copying an old response into the app.

## Intended proof and limits

The source reads canonical list/detail before launch, connects through the existing Home CONNECT and setup-code form under the isolated smoke profile, then terminates and launches normally with the existing Log destination argument. It requires the fixture-specific NavigationLink, its approved rosette and displayed XP, captures the real list, taps that row, checks the exact source-derived estimated-1RM sentence, and captures the real detail. A second normal cold launch checks re-entry and reads the authoritative detail again to ensure viewing did not change XP/evidence. Only test identifiers were added to the row, rosette images and evidence text; no accessibility labels, values, traits or behavior were introduced.

This is the planned full-shell HTTPS acceptance seam. It does not itself prove the transient sheen, its once-only timing or account reset; the eight hosted/model native tests separately target those conditions, with their own capture names and persistent store reconstruction. All nine definitions are currently uncompiled and unrun. Parser success is not native compilation, runtime, artwork selection or release acceptance. No server, type-check/build, native compilation, simulator start or database seed, deployment or physical-device action occurred for this addendum.
