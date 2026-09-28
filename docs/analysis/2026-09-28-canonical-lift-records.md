# Canonical lift records

## Scope and data

451 captured built-in Hevy template IDs map to 323 stable movement IDs. The source is `qa/fixtures/exercise-templates.json`; 13 custom templates are deliberately absent from the authored table. The table lives in `Sources/IronroadCore/CanonicalLiftMovements.swift` and ships as compiled Core data; it does not read the fixture or a live API.

The count is above the original approximate 200: grips, stance, incline/decline, posture, unilateral work, partial ranges and ballistic lifts remain separate. Horizontal machine/band chest presses join Bench Press; incline chest press joins Incline Bench Press; Standing Military Press joins Overhead Press. Trap-bar deadlift and machine back extension remain distinct patterns. New uncatalogued IDs retain the existing title fallback.

## Compatibility and invariants

- Later 27 September records-plan D4 retains custom lift records. Custom rows bypass ID lookup and keep their title fallback; where that old title uniquely identifies a current built-in group, they keep counting beside it. Custom exercises never qualify for strength standards.
- Fresh records use canonical keys; saved title-key history links resolve through aliases and echo the requested key because installed clients validate it. Captured aliases spanning split groups reconstruct the old title projection, so saved `deadlift` retains trap-bar history. Its fresh conventional record uses `movement:deadlift`, leaving the underlying movement ID unchanged for standards. Other ambiguous aliases refuse rather than opening an arbitrary lift.
- The existing aggregation still deduplicates sessions by workout ID, sums working sets/repetitions/volume, selects the greatest eligible e1RM, and retains variant marks. Scored traces take precedence over imported history. No workout, XP, reward or history row is rewritten.
- Standards use the same captured movement identity and captured variant description, retaining existing strict barbell and unassisted-pull-up acceptance. Type and primary-muscle guards remain.
- Historical observations without a cached, skill-attributed template retain the existing omission boundary; this work does not invent an attribution.

## Verification

- Behavioral RED confirmed by coordinator: `CanonicalLiftRecordsTests.stableIdentityAndDistinctSessions` failed because canonical `bench-press` was absent, after the package built successfully (`swift-records-CanonicalLiftRecordsTests-red2.log`).
- A pre-existing Xcode 27 compile blocker in `SQLiteActivityAwardTests.rescoreNeverBackpaysOrRepricesActivities` was repaired at coordinator request: return the two asserted Int values rather than a non-Sendable GRDB Row across an asynchronous read; all original assertions remain.
- Static check: 451 unique mapped IDs exactly equal captured built-ins, no captured custom IDs, all keys well-formed, one display name per movement key, every row has an equipment mark.
- Initial independent review found a saved-key collision: the canonical conventional `deadlift` shadowed the old combined barbell/trap-bar history. Its regression produced four expected failures (missing session, missing sets/mark, and shadowing key), with the other six Core tests passing. The fix uses a collision-safe public key and reuses the prior aggregation for split legacy keys; a real SQLite/router test covers both URLQueryItem transport and an encoded colon. The original saved-key collision is resolved; focused GREEN and final scoped independent re-review passed as recorded below.

## Scoped review fix: custom identity collision

The second review found that an ambiguous custom `Deadlift (Dumbbell)` reused the canonical internal `glutes|deadlift` key. A parameterised regression confirmed 40 failed assertions across early/late custom IDs and both template orders; the seven earlier Core tests passed. Canonical and fallback internal IDs now have separate namespaces. Public-key allocation is independent of template order, keeps pre-existing fallback title links where possible, and disambiguates reserved split-legacy keys. A custom title that exactly equals a canonical slug keeps its own link while the canonical row uses its explicit movement namespace. Prefix-shaped custom titles are also reserved so generated fallback keys stay unique.

The tests cover each fresh row opening precisely its own counted history, the combined legacy link, custom titles equal to canonical slugs, prefix collisions, and deterministic ordering when canonical/custom rows have equal display names and counts. Tried and never-tried rows use the public key as the final tie-break; count lines also have a key tie-break. Legitimate unambiguous custom same-title aggregation remains unchanged. No native UI edits were made; merged PR #246's removed equipment badges are not reintroduced. The release note describes stable grouping only.

## Focused acceptance: PASS

The coordinator ran the complete focused filter at two jobs: **98 tests in 7 suites passed**, command exit 0. The implementer subsequently inspected the retained log tail and result JSON. The filter covers `CanonicalLiftRecordsTests`, `LiftRecordsTests`, `LiftMovementTests`, `SQLiteLiftRecordsStoreTests`, `StrengthStandardsTests`, `SQLiteStrengthStandardsStoreTests` and `SQLiteActivityAwardTests`. This includes both the original built-in saved-key collision and the later custom-identity/public-key collisions. The coordinator reports the final scoped independent re-review clean.

Evidence root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/tech-tree-continuation-20260928`. The log is `swift-records-CanonicalLiftRecordsTests|LiftRecordsTests|LiftMovementTests|SQLiteLiftRecordsStoreTests|StrengthStandardsTests|SQLiteStrengthStandardsStoreTests|SQLiteActivityAwardTests-green.log`; its matching `-green-result.json` records the exact command, external cache/output paths, working tree and exit code. Run finished at 2026-09-28 19:33:50 UTC.

## Full-suite and integration receipts

- **Full package suite PASS:** 3,351 tests in 380 suites, exit 0, on source `294fb8c81dbe3a8187c2ed9cd9eac08062608857` with a clean working diff. Retained evidence: `swift-records-ALL-green.log` and `swift-records-ALL-green-result.json` in the evidence root above. Run finished at 2026-09-28 19:49:53 UTC.
- **Prior integration PASS:** 29 tests in 3 suites, exit 0, on source `4ab3769ef859765fd8c67114e9ce88744ee0dc23`. Filter: `SkillLiftsPresentationTests|CanonicalLiftRecordsTests|SQLiteLiftRecordsStoreTests`. Retained evidence: `swift-records-SkillLiftsPresentationTests|CanonicalLiftRecordsTests|SQLiteLiftRecordsStoreTests-integrated.log` and matching `-integrated-result.json`. Run finished at 2026-09-28 20:26:42 UTC. The implementer inspected both receipts and log summaries directly.
- **Latest integration PASS:** after merging latest master `c680cc7e` and retaining incoming master's `SQLiteActivityAwardTests` Snapshot fix in full, 44 tests in 4 suites passed in 0.294 seconds, exit 0. Filter: `SkillLiftsPresentationTests|CanonicalLiftRecordsTests|SQLiteLiftRecordsStoreTests|SQLiteActivityAwardTests`. Retained evidence: `swift-records-SkillLiftsPresentationTests|CanonicalLiftRecordsTests|SQLiteLiftRecordsStoreTests|SQLiteActivityAwardTests-integrated2.log` and matching `-integrated2-result.json`. The implementer inspected this log and receipt directly; the complete package suite receipt above remains tied to its earlier source revision.

The coordinator owns roadmap status, PR and merge. Source is frozen after this report-only update. These receipts do not establish deployment or device acceptance.

## Storage

Worktree: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/it-collection-log`. Verified volume UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, writable, 215 GiB available before edits. No diagnostic copies or new environments; the coordinator owns external compiler scratch/cache and receipts.

## Multi-template groups

- **Back Extension** (`back-extension`): Back Extension (Hyperextension) [BW, 4F5866F8]; Back Extension (Weighted Hyperextension) [WT, 091737FA]
- **Bench Press** (`bench-press`): Bench Press (Barbell) [BB, 79D0BB3A]; Bench Press (Cable) [CB, 99C1F2AD]; Bench Press (Dumbbell) [DB, 3601968B]; Bench Press (Smith Machine) [SM, 0FBF7195]; Chest Press (Band) [BD, EAC7D9C5]; Chest Press (Machine) [MC, 7EB3F7C3]
- **Bent Over Row** (`bent-over-row`): Bent Over Row (Band) [BD, EA820646]; Bent Over Row (Barbell) [BB, 55E6546F]; Bent Over Row (Dumbbell) [DB, 23E92538]; Bent Over Row (Smith Machine) [SM, EB813C91]
- **Bicep Curl** (`bicep-curl`): Bicep Curl (Barbell) [BB, A5AC6449]; Bicep Curl (Cable) [CB, ADA8623C]; Bicep Curl (Dumbbell) [DB, 37FCC2BB]; Bicep Curl (Machine) [MC, AF328E3D]; Bicep Curl (Suspension) [SU, 0B4C1902]; EZ Bar Biceps Curl [EZ, 01A35BF9]; Kettlebell Curl [KB, 4E239ED8]
- **Bulgarian Split Squat** (`bulgarian-split-squat`): Bulgarian Split Squat (Barbell) [BB, 0F24286A]; Bulgarian Split Squat (Dumbbell) [DB, B5D3A742]
- **Chest Dip** (`chest-dip`): Chest Dip [BW, 6FCD7755]; Chest Dip (Assisted) [AS, E9E4089F]; Chest Dip (Weighted) [WT, 29472BE1]
- **Chest Fly** (`chest-fly`): Butterfly (Pec Deck) [MC, 9DCE2D64]; Chest Fly (Band) [BD, DDB7C19F]; Chest Fly (Dumbbell) [DB, 12017185]; Chest Fly (Machine) [MC, 78683336]; Chest Fly (Suspension) [SU, 720B0D70]
- **Chin Up** (`chin-up`): Chin Up [BW, 29083183]; Chin Up (Assisted) [AS, D23C609B]; Chin Up (Weighted) [WT, 023943F1]
- **Crunch** (`crunch`): Crunch [BW, DCF3B31B]; Crunch (Machine) [MC, EB43ADD4]; Crunch (Weighted) [WT, D928C232]
- **Deadlift** (`deadlift`): Deadlift (Band) [BD, 99507114]; Deadlift (Barbell) [BB, C6272009]; Deadlift (Dumbbell) [DB, 5F4E6DD3]; Deadlift (Smith Machine) [SM, 20870ED5]
- **Decline Bench Press** (`decline-bench-press`): Decline Bench Press (Barbell) [BB, DA0F0470]; Decline Bench Press (Dumbbell) [DB, 18487FA7]; Decline Bench Press (Machine) [MC, FAF31231]; Decline Bench Press (Smith Machine) [SM, FFC106CB]
- **Decline Crunch** (`decline-crunch`): Decline Crunch [BW, BC10A922]; Decline Crunch (Weighted) [WT, B2398CD1]
- **Floor Press** (`floor-press`): Floor Press (Barbell) [BB, D53F2886]; Floor Press (Dumbbell) [DB, 756EE329]
- **Front Raise** (`front-raise`): Front Raise (Band) [BD, 47B036EF]; Front Raise (Barbell) [BB, BD86EFD5]; Front Raise (Cable) [CB, DBB91A3C]; Front Raise (Dumbbell) [DB, 8293E554]; Front Raise (Suspension) [SU, 796E8E2C]; Plate Front Raise [PL, DBF9273A]
- **Glute Bridge** (`glute-bridge`): Glute Bridge [BW, CDA23948]; Glute Bridge (Barbell) [BB, 49C922A1]
- **Goblet Squat** (`goblet-squat`): Goblet Squat [DB, 3D0C7C75]; Kettlebell Goblet Squat [KB, A127DA73]
- **Hack Squat** (`hack-squat`): Hack Squat [WT, AC5A4C58]; Hack Squat (Machine) [MC, 1E42FD5F]
- **Hammer Curl** (`hammer-curl`): Hammer Curl (Band) [BD, 1D4B3D6B]; Hammer Curl (Cable) [CB, 36E8F14E]; Hammer Curl (Dumbbell) [DB, 7E3BC8B6]
- **Hex Press** (`hex-press`): Dumbbell Squeeze Press [DB, F72FA239]; Hex Press (Dumbbell) [DB, BE89C631]
- **Hip Abduction** (`hip-abduction`): Hip Abduction (Cable) [CB, C469EA70]; Hip Abduction (Machine) [MC, F4B4C6EE]
- **Hip Adduction** (`hip-adduction`): Hip Adduction (Cable) [CB, 22578A94]; Hip Adduction (Machine) [MC, 8BEBFED6]
- **Hip Thrust** (`hip-thrust`): Hip Thrust [BW, 92B8C7E1]; Hip Thrust (Barbell) [BB, D57C2EC7]; Hip Thrust (Dumbbell) [DB, DA5430FC]; Hip Thrust (Machine) [MC, 68CE0B9B]; Hip Thrust (Smith Machine) [SM, 291ABA92]
- **Incline Bench Press** (`incline-bench-press`): Incline Bench Press (Barbell) [BB, 50DFDFAB]; Incline Bench Press (Dumbbell) [DB, 07B38369]; Incline Bench Press (Smith Machine) [SM, 3A6FA3D1]; Incline Chest Press (Machine) [MC, FBF92739]
- **Lat Pulldown** (`lat-pulldown`): Lat Pulldown (Band) [BD, D2FE7B2E]; Lat Pulldown (Cable) [CB, 6A6C31A5]; Lat Pulldown (Machine) [MC, 473CF5B8]
- **Lateral Raise** (`lateral-raise`): Lateral Raise (Band) [BD, DF200976]; Lateral Raise (Cable) [CB, BE289E45]; Lateral Raise (Dumbbell) [DB, 422B08F1]; Lateral Raise (Machine) [MC, D5D0354D]
- **Lunge** (`lunge`): Lunge [BW, 5E1A7777]; Lunge (Barbell) [BB, 6E6EE645]; Lunge (Dumbbell) [DB, B537D09F]
- **Lying Neck Curls** (`lying-neck-curls`): Lying Neck Curls [BW, 22FEDCA4]; Lying Neck Curls (Weighted) [WT, 31B8DA0F]
- **Lying Neck Extension** (`lying-neck-extension`): Lying Neck Extension [BW, 0910BD28]; Lying Neck Extension (Weighted) [WT, D6A73CF2]
- **Overhead Press** (`overhead-press`): Overhead Press (Barbell) [BB, 7B8D84E8]; Overhead Press (Dumbbell) [DB, 6AC96645]; Overhead Press (Smith Machine) [SM, B09A1304]; Standing Military Press (Barbell) [BB, 073032BB]
- **Pistol Squat** (`pistol-squat`): Assisted Pistol Squats [AS, 5BFF35BA]; Pistol Squat [BW, 3FF6A22E]
- **Preacher Curl** (`preacher-curl`): Preacher Curl (Barbell) [BB, 4F942934]; Preacher Curl (Dumbbell) [DB, FAB6EB2F]; Preacher Curl (Machine) [MC, 1E9A6B8E]
- **Pull Up** (`pull-up`): Pull Up [BW, 1B2B1E7C]; Pull Up (Assisted) [AS, 2C37EC5E]; Pull Up (Band) [BD, 56808FD2]; Pull Up (Weighted) [WT, 729237D1]
- **Pullover** (`pullover`): Pullover (Dumbbell) [DB, 67280085]; Pullover (Machine) [MC, B123DD01]
- **Push Up** (`push-up`): Push Up [BW, 392887AA]; Push Up (Weighted) [WT, 19372ABC]
- **Rear Delt Reverse Fly** (`rear-delt-reverse-fly`): Rear Delt Reverse Fly (Cable) [CB, C315DC2A]; Rear Delt Reverse Fly (Dumbbell) [DB, E5988A0A]; Rear Delt Reverse Fly (Machine) [MC, D8281C62]
- **Reverse Curl** (`reverse-curl`): Reverse Curl (Barbell) [BB, 112FC6B7]; Reverse Curl (Cable) [CB, 9F48F858]; Reverse Curl (Dumbbell) [DB, B567DD46]
- **Reverse Lunge** (`reverse-lunge`): Reverse Lunge [BW, C284D923]; Reverse Lunge (Barbell) [BB, 818BA121]; Reverse Lunge (Dumbbell) [DB, FFDA283B]
- **Romanian Deadlift** (`romanian-deadlift`): Romanian Deadlift (Barbell) [BB, 2B4B7310]; Romanian Deadlift (Dumbbell) [DB, 72CFFAD5]; Romanian Deadlift (Smith Machine) [SM, 0B9B92BA]
- **Russian Twist** (`russian-twist`): Russian Twist (Bodyweight) [BW, BB83BDDE]; Russian Twist (Weighted) [WT, 2982AA23]
- **Seal Row** (`seal-row`): Seal Row (Barbell) [BB, DF3BDB9C]; Seal Row (Dumbbell) [DB, 7E93E23F]
- **Seated Overhead Press** (`seated-overhead-press`): Seated Overhead Press (Barbell) [BB, 91AF29E0]; Seated Overhead Press (Dumbbell) [DB, 9930DF71]
- **Shoulder Press** (`shoulder-press`): Shoulder Press (Dumbbell) [DB, 878CD1D0]; Shoulder Press (Machine Plates) [MC, 059E835D]
- **Shrug** (`shrug`): Shrug (Barbell) [BB, 0B841777]; Shrug (Cable) [CB, FFABC123]; Shrug (Dumbbell) [DB, ABEC557F]; Shrug (Machine) [MC, 19A38071]; Shrug (Smith Machine) [SM, 742E5BD5]
- **Side Bend** (`side-bend`): Side Bend [BW, 37F9EDA7]; Side Bend (Dumbbell) [DB, 026FD047]
- **Single Leg Hip Thrust** (`single-leg-hip-thrust`): Single Leg Hip Thrust [BW, 487B3755]; Single Leg Hip Thrust (Dumbbell) [DB, D1CD146F]
- **Single Leg Romanian Deadlift** (`single-leg-romanian-deadlift`): Single Leg Romanian Deadlift (Barbell) [BB, 93472AC1]; Single Leg Romanian Deadlift (Dumbbell) [DB, 937292AB]
- **Single Leg Standing Calf Raise** (`single-leg-standing-calf-raise`): Single Leg Standing Calf Raise [BW, 238BA231]; Single Leg Standing Calf Raise (Barbell) [BB, E51CCBE5]; Single Leg Standing Calf Raise (Dumbbell) [DB, 5DA40761]; Single Leg Standing Calf Raise (Machine) [MC, B05C2C29]
- **Sit Up** (`sit-up`): Sit Up [BW, 022DF610]; Sit Up (Weighted) [WT, 9237BA12]
- **Skullcrusher** (`skullcrusher`): Skullcrusher (Barbell) [BB, 875F585F]; Skullcrusher (Dumbbell) [DB, 68F8A292]
- **Spider Curl** (`spider-curl`): Spider Curl (Barbell) [BB, 2348AB72]; Spider Curl (Dumbbell) [DB, 90427D4A]
- **Squat** (`squat`): Squat (Band) [BD, F1258206]; Squat (Barbell) [BB, D04AC939]; Squat (Bodyweight) [BW, 9694DA61]; Squat (Dumbbell) [DB, DCFF3E9F]; Squat (Machine) [MC, CC35A01F]; Squat (Smith Machine) [SM, DDCC3821]; Squat (Suspension) [SU, B82D6418]
- **Standing Calf Raise** (`standing-calf-raise`): Standing Calf Raise [BW, 06745E58]; Standing Calf Raise (Barbell) [BB, E53CCBE5]; Standing Calf Raise (Dumbbell) [DB, 6DA40660]; Standing Calf Raise (Machine) [MC, E05C2C38]; Standing Calf Raise (Smith) [SM, AA52E8D2]
- **Step Up** (`step-up`): Dumbbell Step Up [DB, BF6ECE89]; Step Up [BW, 128A2381]
- **Straight Arm Lat Pulldown** (`straight-arm-lat-pulldown`): Rope Straight Arm Pulldown [CB, 9273BA17]; Straight Arm Lat Pulldown (Cable) [CB, D2387AB1]
- **Sumo Squat** (`sumo-squat`): Sumo Squat [BW, 3F5F8D40]; Sumo Squat (Barbell) [BB, 6622E5A0]; Sumo Squat (Dumbbell) [DB, 05293BCA]; Sumo Squat (Kettlebell) [KB, 5E10D0E6]
- **Thruster** (`thruster`): Thruster (Barbell) [BB, 90E506D5]; Thruster (Kettlebell) [KB, 10313AFD]
- **Triceps Dip** (`triceps-dip`): Triceps Dip [BW, 28BB4A95]; Triceps Dip (Assisted) [AS, 4B4BF8C2]; Triceps Dip (Weighted) [WT, 10347BAC]
- **Triceps Extension** (`triceps-extension`): Triceps Extension (Barbell) [BB, 2F8D3067]; Triceps Extension (Cable) [CB, 21310F5F]; Triceps Extension (Dumbbell) [DB, 3765684D]; Triceps Extension (Machine) [MC, 3092FADD]; Triceps Extension (Suspension) [SU, 6182EE83]
- **Triceps Kickback** (`triceps-kickback`): Triceps Kickback (Cable) [CB, EC3B69A3]; Triceps Kickback (Dumbbell) [DB, 6127A3AD]
- **Triceps Pushdown** (`triceps-pushdown`): Triceps Pressdown [CB, CDC472B1]; Triceps Pushdown [CB, 93A552C6]; Triceps Rope Pushdown [CB, 94B7239B]
- **Upright Row** (`upright-row`): Upright Row (Barbell) [BB, 7AB9A362]; Upright Row (Cable) [CB, 286C1D0B]; Upright Row (Dumbbell) [DB, 797F0782]
- **Walking Lunge** (`walking-lunge`): Walking Lunge [BW, 32HKJ34K]; Walking Lunge (Dumbbell) [DB, A733CC5B]; Walking Lunge (Sandbag) [SB, F30A4F01]
