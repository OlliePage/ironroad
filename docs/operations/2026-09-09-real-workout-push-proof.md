# Live workout, physical push and deletion proof — 2026-09-09

The user submitted a disposable Hevy workout and confirmed Ironroad notifications
on **both physical devices**. Fly awarded it once, APNs accepted three separate
skill messages for each device, and Hevy deletion subsequently restored the
original XP and levels. This is actual provider/device evidence, not Simulator
delivery. No XP constants or scoring versions were changed.

## Recorded outcome

Production remains Fly `ironroad` release v8 on Machine `7811d23eb2e278`, the
existing `/data/ironroad.sqlite` volume and qualified `9fd66fa` server image.
The installed notification metadata repair remains `3450c2c` / PR #61.

- Hevy workout: `3bca9dbb-b2f0-4985-ae7d-6ba221f5a101`, **03 - BACK**.
- Hevy recorded start/end: `22:21:10` / `22:21:31 UTC`; created `22:21:33.397`.
- Terminal event: `evt_4fb7a6521b40430c9cd6a4b6ac84fa22`, finalised `22:23:22.783`.
- Total level **126 → 150**; awarded **12,533.342458229146 XP** once.
- Policy: `immediateNeutral`, Energy multiplier 1/1; no equipment boost.

| Skill | Before → after | Awarded XP | APNs acceptance |
|---|---|---:|---|
| Back | 22 → 31 | 10,129.883181055025 | iOS and watchOS, one attempt each |
| Biceps | 3 → 8 | 649.0118720321447 | iOS and watchOS, one attempt each |
| Forearms | 3 → 13 | 1,754.4474051419763 | iOS and watchOS, one attempt each |

The six `level_up_push_delivery` rows completed at `22:23:26 UTC`, state
`accepted`, with no failures. Accepted status is the production provider's
successful transport result; the nullable diagnostic `provider_status` column
is not recorded as a captured numeric HTTP response. There are three distinct
stored notice IDs, each naming only its skill and final level. The user answered
“both devices” when asked where the notifications appeared. This confirms
physical reception; it does not separately certify every card's art, dismissal,
tap navigation, VoiceOver, or phone-away Watch operation.

The workout arrived through **periodic Hevy discovery**. The canonical webhook
archive still contained zero files, and completion matched the scheduled import
pass. Do not call this proof of the saved Hevy webhook Authorization field.
The webhook subscription and the remaining physical interaction checks stay open.

## Investigation of the unexpected level jump

The user described entering no weight and questioned Back level 31. The captured
server history contains the following actual raw set values:

| Exercise | Stored sets | Treatment | Total XP across skills |
|---|---|---|---:|
| Pullover (Dumbbell) | 2 × 20 reps at **0 kg** | Both unscored: no positive external weight | 0 |
| Chest Supported Incline Row (Dumbbell) | 2 × 20 reps at **32 kg** | Weighted sets | 5,045.308745333069 |
| Scapular Pull Ups | 13 and 11 reps, both **failure**; no external weight | `reps_only`, configured bodyweight | 7,488.033712896077 |

These are saved source values, not guessed loads. Whether Hevy prefilled the
32 kg is unverified. The zero-weight pullovers correctly produced no award.
Back already had **6,229.527977552173 XP / level 22** before this test; it did not
jump from level 1 to 31.

An independent read-only review reproduced every scored set and all three skill
totals within floating-point precision. The load resolver rejects zero/missing
external weight. `reps_only` deliberately uses body mass, stored here as **109 kg**
with no dated readings. Failure adds 1.15×. Primary `upper_back` and secondary
`lats` both map to Back, producing a combined 1.33 share; its pre-workout level
multiplier was 1.444444. No movement-specific range-of-motion factor is present.
For these first-reference bodyweight sets, body mass cancels from the intensity
and strength ratios: lowering the configured mass is not a pacing fix.

Relevant implementation: `Sources/HevyKit/HevyExerciseType.swift`,
`Sources/HevyKit/WorkoutAdapter.swift`, `Sources/IronroadCore/LiftingXP.swift`,
`Sources/IronroadCore/WorkoutScoring.swift`, and
`Sources/IronroadPersistence/SQLiteProjectionStore.swift`. The generic full-body
mass rule for `reps_only` is existing behavior, not introduced by the rollout.

The finding is **no zero-weight ingestion/calculation defect in this workout**.
It supplies a concrete calibration case: review limited-range bodyweight credit,
muscle labels that converge on the same skill, and representative early-level
progression. Any later change must retain stamped scoring versions and the
explicit rescore contract. The investigation does not choose new constants or
silently alter historical training. `pr-xp-pacing-calibration` retains this work.

## Deletion and retained evidence

The user deleted the source in Hevy; its event feed reports deletion at
`22:25:34.247 UTC`. The ordinary reconciliation interval is six hours. A brief
restart of the existing Machine brought forward its normal startup pass without
changing configuration, image, volume or database manually.

At `22:30:38.290 UTC` the normal causal writer applied `hevy_delete` and created
correction `evt_460a85b64458474099482189bea2df2f`. Live reads returned **total 126**,
Back **22**, Biceps **3**, Forearms **3**, matching the pre-test state. The test
has no remaining XP rows. Six source sets, the frozen scoring input, original
outcome and three notices remain for audit; workout history retains the deleted
entry. The original six accepted deliveries were not duplicated. One correction
delivery per platform was accepted on its first attempt. The user has not
separately confirmed seeing those correction alerts.

Stable private copies before and after reconciliation passed backup validation,
integrity and foreign-key checks. The first post-restart copy attempt failed its
read safely; a subsequent stable copy passed. No raw database, credential,
device token, APNs key or Hevy response is committed.

Private evidence directory:
`/var/folders/jm/gwfwbf5n3nz53plfbmlgb7c80000gn/T/ironroad-real-push-cgr02nba/`:
`first-observation.json`, `delivery-proof.json`, `scoring-provenance.json`,
`hevy-source-after.json`, `after-deletion-http.json`, `deletion-proof.json`.
The verified database copies are under
`/tmp/ironroad-production-readiness-imcc4_z5/database-o7ygt7sk/` (before deletion)
and `database-umecxi6u/` (after deletion).
