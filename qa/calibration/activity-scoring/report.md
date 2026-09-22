# Activity scoring calibration report

This report calibrates the Phase 1 candidate scorer for source-agnostic activity XP, produced for Ollie's sign-off before any production scoring changes are made. It is offline calibration only: nothing here changes live XP, `ScoringVersion.current` stays v5, and nothing under `Sources/IronroadCore`, `Sources/IronroadServer`, `Sources/IronroadPersistence`, `Sources/HevyKit` or `Apps/` has moved.

The parent plan's two single-rate anchors — a flat rate per reference minute applied to every activity alike — were withdrawn on 22 September 2026, evening, after the report showed a single rate makes a 5 km brisk walk out-earn a 5 km run. Ollie's replacement rule weights each activity's reference minute by how hard that activity actually is: its Compendium MET at the reference pace, converted through the same MET → %heart-rate-reserve → v5 band → points path today's heart-rate scoring already uses, scaled by v5's `mepScale`. A reference minute now pays exactly what a minute of heart-rate cardio at that intensity already pays; decision 39's parity with lifting is demonstrated per activity below rather than chosen between two anchors, and there is one candidate constant set, `ActivityCandidate.Constants.candidate`.

Every figure below is base XP — the amount before the level multiplier `P` is applied — unless a figure is explicitly labelled "earned", in which case `P` has already been applied at the level stated beside it. The candidate is built exactly to the 22 September decisions recorded in the parent plan, and every constant it scores with is listed with its source in the proposed-constants table below.

## How a reference minute is priced

| Activity | Reference pace | MET | %HRR | v5 band | Points/min | XP per reference minute |
|---|---|---|---|---|---|---|
| Rowing machine | 2:30/500 m | 7.5 | 72.2% | 3 | 4.0 | 140.0 |
| Running | 6:00/km | 9.3 | 92.2% | 5 | 6.0 | 210.0 |
| Walking | 5.6 km/h | 4.8 | 42.2% | 1 | 2.0 | 70.0 |
| Hiking | 5.0 km/h flat-equivalent | 6.0 | 55.6% | 1 | 2.0 | 70.0 |
| Swimming | 2:00/100 m | 8.0 | 77.8% | 3 | 4.0 | 140.0 |
| Cycling (outdoor speed) | 25 km/h | 10.0 | 100.0% | 5 | 6.0 | 210.0 |
| Cycling (stationary power) | 150 W | 8.0 | 77.8% | 3 | 4.0 | 140.0 |

Each rate is exactly what today's heart-rate scoring already pays for a minute at that activity's typical intensity: the same MET → %HRR → v5 band → points conversion the duration-estimate method uses, scaled by `ScoringVersion.v5.cardio.mepScale` (35). Decision 39's balance between cardio and lifting therefore holds by construction rather than by choosing between two anchors — the "Parity with lifting" section below demonstrates it per activity.

## Every fixture

| Fixture | Method | Base XP (intensity-weighted) | Base XP (withdrawn 175) | Skill allocation |
|---|---|---|---|---|
| 1,000 m row, 6:00 | Performance (distance) | 583.3 | 729.2 | Conditioning 583.3; Back/Hamstrings/Core 192.5 each |
| 1,000 m row, 5:00 (the 19 September row) | Performance (distance) | 700.0 | 875.0 | Conditioning 700.0; Back/Hamstrings/Core 231.0 each |
| 1,000 m row, 4:00 | Performance (distance) | 875.0 | 1093.8 | Conditioning 875.0; Back/Hamstrings/Core 288.8 each |
| 1,000 m row, 3:20 | Performance (distance) | 1050.0 | 1312.5 | Conditioning 1050.0; Back/Hamstrings/Core 346.5 each |
| 1,000 m row, 2:30 (beyond the speed cap) | Performance (distance) | 1050.0 | 1312.5 | Conditioning 1050.0; Back/Hamstrings/Core 346.5 each |
| 2,000 m row, 10:00 | Performance (distance) | 1400.0 | 1750.0 | Conditioning 1400.0; Back/Hamstrings/Core 462.0 each |
| 5 km run, 30:00 | Performance (distance) | 6300.0 | 5250.0 | Endurance 6300.0; Quads/Hamstrings/Calves/Conditioning 2079.0 each |
| 5 km run, 25:00 | Performance (distance) | 7560.0 | 6300.0 | Endurance 7560.0; Quads/Hamstrings/Calves/Conditioning 2494.8 each |
| 1 km swim, 20:00 | Performance (distance) | 2800.0 | 3500.0 | Endurance 2800.0; Back/Shoulders/Core 924.0 each |
| 1 km swim, 16:40 | Performance (distance) | 3360.0 | 4200.0 | Endurance 3360.0; Back/Shoulders/Core 1108.8 each |
| 5 km level walk, 53:34 | Performance (distance) | 3750.3 | 9375.8 | Endurance 3750.3; Quads/Glutes/Calves 1237.6 each |
| 10 km hike, 2:00:00 | Performance (distance) | 8400.0 | 21000.0 | Endurance 8400.0; Quads/Glutes/Calves 2772.0 each |
| 40 min ride, 150 W | Performance (power) | 5600.0 | 7000.0 | Endurance 5600.0; Quads/Glutes 1848.0 each |
| 40 min ride, 225 W | Performance (power) | 7338.1 | 9172.6 | Endurance 7338.1; Quads/Glutes 2421.6 each |
| 60 min tennis, Watch-recorded heart rate (synthetic: 150 bpm throughout, max 190, resting 60) | Heart-rate fallback | 6300.0 | 6300.0 | Conditioning 6300.0 |
| 60 min tennis, duration only (elapsed time, no active split) | Duration estimate | 1176.0 | 1176.0 | Conditioning 1176.0 |
| 90 min badminton, elapsed only | Duration estimate | 976.5 | 976.5 | Conditioning 976.5 |
| 4 h golf, elapsed only | Duration estimate | 3528.0 | 3528.0 | Conditioning 3528.0 |
| 45 min elliptical, duration only | Duration estimate | 1575.0 | 1575.0 | Endurance 1575.0 |
| 30 min HIIT, duration only | Duration estimate | 1575.0 | 1575.0 | Conditioning 1575.0 |
| 45 min yoga | Flexibility minutes | 3060.0 | 3060.0 | Flexibility 3060.0 |
| 60 min Pilates | Flexibility minutes | 4080.0 | 4080.0 | Core/Flexibility 2040.0 each |
| Unknown activity: "paddleboarding" | Unsupported | 0.0 | 0.0 | — |
| Invalid record (negative distance) | Invalid | 0.0 | 0.0 | — |

"Withdrawn" is what each fixture would have scored under the single flat rate of 175 base XP a reference minute that every activity shared before 22 September 2026 — shown only for comparison, since it backs no live constant. It differs from the intensity-weighted figure only on the performance paths (distance and power), which are the only two paths that ever read a reference-minute rate; heart-rate fallback, duration-estimate and flexibility rows show the same figure in both columns because neither rate applies to them.

## Invariants

| Invariant | Result |
|---|---|
| Faster never loses XP | PASS |
| More distance at the same pace earns proportionally more | PASS |
| Heart rate never changes a performance score | PASS |
| Hevy and Health evidence score equally | PASS |
| An embedded row scores from its own active time, not the enclosing session | PASS |
| Invalid records never score | PASS |
| Duration-only evidence follows an explicit, never-silent policy | PASS |
| Walks and hikes always credit Endurance, whatever their length | PASS |
| The Conditioning/Endurance split falls exactly at the ten-minute boundary | PASS |

## Parity with lifting

Decision 39's working set (946.6 base XP: five reps at 85 per cent of a 100 kg bench by an 80 kg lifter, one normal working set, scored under the real `LiftingXP` formula) against ten minutes at each activity's own reference pace:

| Activity | Reference-minute rate | 10 reference minutes base XP | Ratio to one working set |
|---|---|---|---|
| Rowing machine | 140.0 | 1400.0 | 1.5 |
| Running | 210.0 | 2100.0 | 2.2 |
| Walking | 70.0 | 700.0 | 0.7 |
| Hiking | 70.0 | 700.0 | 0.7 |
| Swimming | 140.0 | 1400.0 | 1.5 |
| Cycling (outdoor speed) | 210.0 | 2100.0 | 2.2 |
| Cycling (stationary power) | 140.0 | 1400.0 | 1.5 |

Earned XP (`P` applied) at specific levels, for rowing and running — decision 39's own two skills:

| Level | Working-set earned XP | Rowing 10 reference minutes earned XP | Rowing ratio | Running 10 reference minutes earned XP | Running ratio |
|---|---|---|---|---|---|
| 1 | 947.5 | 1401.3 | 1.5 | 2101.9 | 2.2 |
| 20 | 1294.3 | 1914.2 | 1.5 | 2871.3 | 2.2 |
| 50 | 3119.8 | 4614.0 | 1.5 | 6920.9 | 2.2 |
| 80 | 6509.9 | 9627.7 | 1.5 | 14441.6 | 2.2 |

The ratio is constant across levels because the working set and the ten reference minutes are compared at equal levels, so both sides take the same level multiplier `P` and it cancels out of the ratio.

## Weekly progression

**S1 "Rower" — three 2,000 m rows at 8:00 a week**

| Skill | Weeks to 20 | Weeks to 50 | Weeks to 80 | Weeks to 99 |
|---|---|---|---|---|
| Back | 3 | 25 | 223 | > 520 |
| Hamstrings | 3 | 25 | 223 | > 520 |
| Core | 3 | 25 | 223 | > 520 |
| Conditioning | 1 | 9 | 74 | 317 |

**S2 "Runner" — three 5 km runs at 30:00 a week**

| Skill | Weeks to 20 | Weeks to 50 | Weeks to 80 | Weeks to 99 |
|---|---|---|---|---|
| Quads | 1 | 8 | 62 | 267 |
| Hamstrings | 1 | 8 | 62 | 267 |
| Calves | 1 | 8 | 62 | 267 |
| Endurance | 1 | 3 | 21 | 89 |
| Conditioning | 1 | 8 | 62 | 267 |

**S3 "Mixed" — two 5 km runs at 32:30, one 60-minute duration-only tennis, one 45-minute yoga a week**

| Skill | Weeks to 20 | Weeks to 50 | Weeks to 80 | Weeks to 99 |
|---|---|---|---|---|
| Quads | 2 | 12 | 101 | 433 |
| Hamstrings | 2 | 12 | 101 | 433 |
| Calves | 2 | 12 | 101 | 433 |
| Endurance | 1 | 4 | 34 | 144 |
| Conditioning | 1 | 9 | 78 | 332 |
| Flexibility | 2 | 15 | 127 | > 520 |

Decay, Energy, muscle memory and equipment are excluded from this simulation, as the plan requires: every week runs exactly the schedule's declared sessions, with no rest days, illness or missed weeks.

## Proposed constants

| Constant | Value | Source |
|---|---|---|
| Speed factor cap | 1.5× | Decision D1 |
| Speed factor floor | 0.4 | sources.md §2 — Assumption (no per-activity physiological evidence found; proposed uniformly) |
| Duration-estimate discount | 0.5 | Rule D2 |
| Assumed maximal MET | 10.0 | sources.md §6 — Assumption (Kaminsky et al. 2015 FRIEND registry brackets 8–14 across ages and sexes); also the divisor for every reference-minute rate below |
| Conditioning/Endurance boundary | 10:00 (600 s) | Decision D3 (22 September 2026) |
| Flexibility XP per minute | 68.0 | Decision D3 — half of Prayer's 136 a minute |
| Flexibility full-rate minutes | 60 | Decision 8 |
| Flexibility half-rate minutes | 30 | Decision 8 |
| Muscle-group / opposite-cardio share | 0.33 | Decision 17 |
| Rowing machine reference pace | 2:30 per 500 m | sources.md §1, plan D1 (already agreed) |
| Rowing machine reference power | 103.7 W | sources.md §3 (Concept2's published watts formula at the reference pace) |
| Rowing machine MET | 7.5 | sources.md §7 (Compendium code 02072, "Rowing, stationary, 100 to 149 watts, vigorous effort", verified against the primary PDF) |
| Running reference pace | 6:00 per 1000 m | sources.md §1, plan D1 (already agreed) |
| Running MET | 9.3 | sources.md §7 (Compendium code 12050, "Running, 6–6.3 mph (10 min/mile)", verified against the primary PDF) |
| Walking reference pace | 10:43 per 1000 m | sources.md §1 (Compendium's "brisk" band, above Bohannon & Andrews' comfortable pace) |
| Walking MET | 4.8 | sources.md §7 (Compendium code 17200, "Walking, 3.5 to 3.9 mph, level, brisk", verified against the primary PDF) |
| Hiking reference pace | 12:00 per 1000 m | sources.md §1 (Naismith's Rule, flat-equivalent) |
| Hiking MET | 6.0 | sources.md §7 (Compendium code 17080, "Hiking, cross country", verified against the primary PDF) |
| Swimming reference pace | 2:00 per 100 m | sources.md §1 (USMS pace chart, fast edge of "solid recreational") |
| Swimming MET | 8.0 | sources.md §7 (Compendium code 18290, "Swimming, crawl, medium speed", verified against the primary PDF) |
| Cycling reference speed | 25.0 km/h | sources.md §1 (Strava aggregate rider telemetry) |
| Cycling reference power | 150.0 W | sources.md §3 (≈2.1 W/kg for a 70 kg rider, lower-middle of the "beginner" power-to-weight band) |
| Cycling MET (outdoor speed) | 10.0 | sources.md §7 (Compendium code 01040, "Bicycling, 14–15.9 mph, racing or leisure, fast", verified against the primary PDF) |
| Cycling MET (stationary power) | 8.0 | sources.md §7 (Compendium code 01228, "Bicycling, stationary, 126–150 watts", verified against the primary PDF) |
| Elliptical MET | 5.0 | sources.md §4 (Compendium moderate band; vigorous unused, conservative default) |
| Stair climbing MET | 9.3 | sources.md §4 (Compendium stair treadmill ergometer) |
| HIIT / intervals MET | 7.0 | sources.md §4 (Compendium HIIT moderate band; vigorous unused, conservative default) |
| Cross training MET | 5.0 | sources.md §4 — Assumption (2024 edition unconfirmed; 2011 figure not carried forward) |
| Mixed cardio class MET | 5.0 | sources.md §4 — Assumption (2024 edition unconfirmed; 2011 figure not carried forward) |
| Jump rope MET | 11.0 | sources.md §4 (Compendium rope skipping, general) |
| Tennis MET | 8.0 | sources.md §4 (Compendium Taylor 420 singles code) |
| Tennis active-time share | 0.28 | sources.md §5 (Reilly & Palmer, club-standard measured effective playing time, 27.9%) |
| Badminton MET | 5.5 | sources.md §4 (Compendium social singles/doubles code) |
| Badminton active-time share | 0.31 | sources.md §5 (measured match-play figures, ~31%/32.3%) |
| Golf MET | 4.3 | sources.md §4 (Compendium walking, carrying clubs code) |
| Golf active-time share | 0.42 | sources.md §5 (measured walking-alone share of an 18-hole round, ≈42%; the swing/wait split was not recoverable) |

## Questions for sign-off

1. Are the reference paces proposed per activity — rowing 2:30/500 m, running 6:00/km, walking 10:43/km, hiking 12:00/km, swimming 2:00/100 m, cycling 25 km/h outdoor / 150 W stationary — acceptable as the "moderately hard" reference, or should any be revised?
2. Is a uniform speed-factor floor of 0.4 acceptable across every distance activity, or should floors be set per activity once more evidence is found?
3. Are tennis, badminton and golf's measured active-time shares (0.28, 0.31, 0.42) acceptable in preference to sources.md's separately-labelled gameplay proposals (0.20, 0.30, 0.45), and — separately — could the Compendium's MET figures for these sports already average the pauses into their intensity, which would make applying any active-time share on top of them double-count the rest periods?
4. The 4-hour golf fixture (elapsed only) scores 3528.0 base XP entirely from its duration — does that result look right at the scale it lands at against the other fixtures in this report?
5. Is the assumed maximal MET of 10.0 acceptable as a working figure for the duration-estimate path and for every reference-minute rate, given it saturates the top heart-rate-reserve band for every Compendium activity at or above 10 MET?
6. Are the assumption-marked constants in the proposed-constants table above — the cross-training and mixed-cardio MET figures, and the maximal-MET assumption — acceptable to build Phase 1 on, or does any of them need a primary source found first?
7. Are the verified reference-pace METs listed in "How a reference minute is priced" acceptable, given that bands make the rate step rather than slide — a rower half a MET point from a band edge earns the same as one at its centre, and cycling's two reference METs (8.0 stationary, band 3; 10.0 outdoor, band 5) land two bands apart despite both describing a "moderately hard" recreational effort?
