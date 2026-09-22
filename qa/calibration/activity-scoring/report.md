# Activity scoring calibration report

This report calibrates the Phase 1 candidate scorer for source-agnostic activity XP, produced for Ollie's sign-off before any production scoring changes are made. It is offline calibration only: nothing here changes live XP, `ScoringVersion.current` stays v5, and nothing under `Sources/IronroadCore`, `Sources/IronroadServer`, `Sources/IronroadPersistence`, `Sources/HevyKit` or `Apps/` has moved.

Every figure below is base XP — the amount before the level multiplier `P` is applied — unless a figure is explicitly labelled "earned", in which case `P` has already been applied at the level stated beside it. The candidate is built exactly to the 22 September decisions recorded in the parent plan, and every constant it scores with is listed with its source in the proposed-constants table below.

## The anchor choice

| Anchor | Rate per reference minute | What it means | 19 September row (1,000 m in 5:00) |
|---|---|---|---|
| A — hard minute | 175.0 | A reference minute pays like a v5 band-4 heart-rate minute | 875.0 |
| B — decision 39 parity | 113.6 | Ten reference minutes = 1.2 working sets, at equal levels (decision 39) | 568.0 |

Anchor B's rate is derived from the working set decision 39's parity refers to, computed here at 946.6 base XP: five reps at 85 per cent of a 100 kg bench by an 80 kg lifter, one normal working set, scored under the real `LiftingXP` formula rather than fitted to decision 39's illustrative figure.

## Every fixture

| Fixture | Method | Base XP (A) | Base XP (B) | Skill allocation (Anchor A) |
|---|---|---|---|---|
| 1,000 m row, 6:00 | Performance (distance) | 729.2 | 473.3 | Conditioning 729.2; Back/Hamstrings/Core 240.6 each |
| 1,000 m row, 5:00 (the 19 September row) | Performance (distance) | 875.0 | 568.0 | Conditioning 875.0; Back/Hamstrings/Core 288.8 each |
| 1,000 m row, 4:00 | Performance (distance) | 1093.8 | 710.0 | Conditioning 1093.8; Back/Hamstrings/Core 360.9 each |
| 1,000 m row, 3:20 | Performance (distance) | 1312.5 | 852.0 | Conditioning 1312.5; Back/Hamstrings/Core 433.1 each |
| 1,000 m row, 2:30 (beyond the speed cap) | Performance (distance) | 1312.5 | 852.0 | Conditioning 1312.5; Back/Hamstrings/Core 433.1 each |
| 2,000 m row, 10:00 | Performance (distance) | 1750.0 | 1136.0 | Conditioning 1750.0; Back/Hamstrings/Core 577.5 each |
| 5 km run, 30:00 | Performance (distance) | 5250.0 | 3407.9 | Endurance 5250.0; Quads/Hamstrings/Calves/Conditioning 1732.5 each |
| 5 km run, 25:00 | Performance (distance) | 6300.0 | 4089.4 | Endurance 6300.0; Quads/Hamstrings/Calves/Conditioning 2079.0 each |
| 1 km swim, 20:00 | Performance (distance) | 3500.0 | 2271.9 | Endurance 3500.0; Back/Shoulders/Core 1155.0 each |
| 1 km swim, 16:40 | Performance (distance) | 4200.0 | 2726.3 | Endurance 4200.0; Back/Shoulders/Core 1386.0 each |
| 5 km level walk, 53:34 | Performance (distance) | 9375.8 | 6086.0 | Endurance 9375.8; Quads/Glutes/Calves 3094.0 each |
| 10 km hike, 2:00:00 | Performance (distance) | 21000.0 | 13631.5 | Endurance 21000.0; Quads/Glutes/Calves 6930.0 each |
| 40 min ride, 150 W | Performance (power) | 7000.0 | 4543.8 | Endurance 7000.0; Quads/Glutes 2310.0 each |
| 40 min ride, 225 W | Performance (power) | 9172.6 | 5954.1 | Endurance 9172.6; Quads/Glutes 3027.0 each |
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

Base XP under Anchor B scales proportionally to Anchor A only on the two performance paths (distance and power), because `referenceMinuteBaseXP` is the sole constant the anchors disagree on and only those two paths read it. Heart-rate fallback, duration-estimate and flexibility rows do not depend on the anchor at all — their base XP is identical under A and B, which is why the table above shows the same figure in both columns for those methods.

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

| Level | Working-set earned XP | 10 reference minutes earned XP (A) | 10 reference minutes earned XP (B) | Ratio (A) | Ratio (B) |
|---|---|---|---|---|---|
| 1 | 947.5 | 1751.6 | 1137.0 | 1.8 | 1.2 |
| 20 | 1294.3 | 2392.8 | 1553.2 | 1.8 | 1.2 |
| 50 | 3119.8 | 5767.4 | 3743.8 | 1.8 | 1.2 |
| 80 | 6509.9 | 12034.7 | 7811.9 | 1.8 | 1.2 |

The ratio is constant across levels because the working set and the ten reference minutes are compared at equal levels, so both sides take the same level multiplier `P` and it cancels out of the ratio.

## Weekly progression

**S1 "Rower" — three 2,000 m rows at 8:00 a week**

| Anchor | Skill | Weeks to 20 | Weeks to 50 | Weeks to 80 | Weeks to 99 |
|---|---|---|---|---|---|
| A | Back | 2 | 20 | 178 | > 520 |
| A | Hamstrings | 2 | 20 | 178 | > 520 |
| A | Core | 2 | 20 | 178 | > 520 |
| A | Conditioning | 1 | 7 | 59 | 253 |
| B | Back | 3 | 31 | 275 | > 520 |
| B | Hamstrings | 3 | 31 | 275 | > 520 |
| B | Core | 3 | 31 | 275 | > 520 |
| B | Conditioning | 1 | 11 | 91 | 390 |

**S2 "Runner" — three 5 km runs at 30:00 a week**

| Anchor | Skill | Weeks to 20 | Weeks to 50 | Weeks to 80 | Weeks to 99 |
|---|---|---|---|---|---|
| A | Quads | 1 | 9 | 75 | 320 |
| A | Hamstrings | 1 | 9 | 75 | 320 |
| A | Calves | 1 | 9 | 75 | 320 |
| A | Endurance | 1 | 3 | 25 | 106 |
| A | Conditioning | 1 | 9 | 75 | 320 |
| B | Quads | 2 | 13 | 115 | 492 |
| B | Hamstrings | 2 | 13 | 115 | 492 |
| B | Calves | 2 | 13 | 115 | 492 |
| B | Endurance | 1 | 5 | 38 | 163 |
| B | Conditioning | 2 | 13 | 115 | 492 |

**S3 "Mixed" — two 5 km runs at 32:30, one 60-minute duration-only tennis, one 45-minute yoga a week**

| Anchor | Skill | Weeks to 20 | Weeks to 50 | Weeks to 80 | Weeks to 99 |
|---|---|---|---|---|---|
| A | Quads | 2 | 14 | 121 | 519 |
| A | Hamstrings | 2 | 14 | 121 | 519 |
| A | Calves | 2 | 14 | 121 | 519 |
| A | Endurance | 1 | 5 | 41 | 172 |
| A | Conditioning | 1 | 11 | 89 | 380 |
| A | Flexibility | 2 | 15 | 127 | > 520 |
| B | Quads | 2 | 21 | 186 | > 520 |
| B | Hamstrings | 2 | 21 | 186 | > 520 |
| B | Calves | 2 | 21 | 186 | > 520 |
| B | Endurance | 1 | 8 | 62 | 265 |
| B | Conditioning | 2 | 14 | 119 | 511 |
| B | Flexibility | 2 | 15 | 127 | > 520 |

Decay, Energy, muscle memory and equipment are excluded from this simulation, as the plan requires: every week runs exactly the schedule's declared sessions, with no rest days, illness or missed weeks.

## Proposed constants

| Constant | Value | Source |
|---|---|---|
| Reference minute base XP — Anchor A | 175.0 | One band-4 heart-rate minute under v5: `pointsPerMinuteByBand[3]` (5) × `mepScale` (35) |
| Reference minute base XP — Anchor B | 113.6 | Decision 39 parity: 1.2 × the working set ÷ 10 |
| Speed factor cap | 1.5× | Decision D1 |
| Speed factor floor | 0.4 | sources.md §2 — Assumption (no per-activity physiological evidence found; proposed uniformly) |
| Duration-estimate discount | 0.5 | Rule D2 |
| Assumed maximal MET | 10.0 | sources.md §6 — Assumption (Kaminsky et al. 2015 FRIEND registry brackets 8–14 across ages and sexes) |
| Conditioning/Endurance boundary | 10:00 (600 s) | Decision D3 (22 September 2026) |
| Flexibility XP per minute | 68.0 | Decision D3 — half of Prayer's 136 a minute |
| Flexibility full-rate minutes | 60 | Decision 8 |
| Flexibility half-rate minutes | 30 | Decision 8 |
| Muscle-group / opposite-cardio share | 0.33 | Decision 17 |
| Rowing machine reference pace | 2:30 per 500 m | sources.md §1, plan D1 (already agreed) |
| Rowing machine reference power | 103.7 W | sources.md §3 (Concept2's published watts formula at the reference pace) |
| Rowing machine MET | 5.0 | sources.md §4 — Assumption (aggregated bands internally inconsistent; unverified against the primary PDF) |
| Running reference pace | 6:00 per 1000 m | sources.md §1, plan D1 (already agreed) |
| Running MET | 9.3 | sources.md §4 (Compendium 6.0–6.3 mph band) |
| Walking reference pace | 10:43 per 1000 m | sources.md §1 (Compendium's "brisk" band, above Bohannon & Andrews' comfortable pace) |
| Walking MET | 4.8 | sources.md §4/§6 (Compendium 3.5–3.9 mph "brisk" band) |
| Hiking reference pace | 12:00 per 1000 m | sources.md §1 (Naismith's Rule, flat-equivalent) |
| Hiking MET | 6.0 | sources.md §4 (Compendium "hiking, cross country") |
| Swimming reference pace | 2:00 per 100 m | sources.md §1 (USMS pace chart, fast edge of "solid recreational") |
| Swimming MET | 8.0 | sources.md §4 (Compendium freestyle medium/fast band) |
| Cycling reference speed | 25.0 km/h | sources.md §1 (Strava aggregate rider telemetry) |
| Cycling reference power | 150.0 W | sources.md §3 (≈2.1 W/kg for a 70 kg rider, lower-middle of the "beginner" power-to-weight band) |
| Cycling MET | 10.3 | sources.md §4/§6 (Compendium stationary 126–150 W band) |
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

1. Should the candidate scorer use Anchor A (the hard-minute reference) or Anchor B (decision 39's ten-minutes-for-1.2-working-sets parity) for the reference-minute base XP?
2. Are the reference paces proposed per activity — rowing 2:30/500 m, running 6:00/km, walking 10:43/km, hiking 12:00/km, swimming 2:00/100 m, cycling 25 km/h — acceptable as the "moderately hard" reference, or should any be revised?
3. Is a uniform speed-factor floor of 0.4 acceptable across every distance activity, or should floors be set per activity once more evidence is found?
4. Are tennis, badminton and golf's measured active-time shares (0.28, 0.31, 0.42) acceptable in preference to sources.md's separately-labelled gameplay proposals (0.20, 0.30, 0.45), and — separately — could the Compendium's MET figures for these sports already average the pauses into their intensity, which would make applying any active-time share on top of them double-count the rest periods?
5. The 4-hour golf fixture (elapsed only) scores 3528.0 base XP under Anchor A entirely from its duration — does that result look right at the scale it lands at against the other fixtures in this report?
6. Is the assumed maximal MET of 10.0 acceptable as a working figure for the duration-estimate path, given it saturates the top heart-rate-reserve band for every Compendium activity at or above 10 MET?
7. Are the assumption-marked constants in the proposed-constants table above — the rowing, cross-training and mixed-cardio MET figures, and the maximal-MET assumption — acceptable to build Phase 1 on, or does any of them need a primary source found first?
