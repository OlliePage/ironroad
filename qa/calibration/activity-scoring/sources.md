# Activity scoring calibration — research note (T1)

Primary sources where they exist; gameplay proposals labelled separately and never
invented from an unsourced number. British English throughout. This note does not
implement anything; it feeds `ActivityCandidate.Constants` in T3.

## 1. Reference paces — "moderately hard pace for a recreational adult"

| Activity | Physical evidence | Proposed reference (gameplay) |
|---|---|---|
| Rowing machine | Concept2 forum benchmarking and erg calculators place recreational 2 km splits around 2:00–2:15/500 m and typical recreational power at 100–200 W ([c2forum.com/viewtopic.php?t=200131](https://www.c2forum.com/viewtopic.php?t=200131); [crewlab.io erg calculator](https://crewlab.io/resources/erg-calculator/)). These are enthusiast aggregations, not a peer-reviewed population study — **no primary academic source found** for a "recreational" erg pace distribution. | 2:30/500 m (plan D1, already agreed). Deliberately a little slower than the 2:00–2:15 forum benchmark, treating that benchmark as trained-recreational rather than typical-recreational. |
| Running | Recreational 10 km finishing times cluster at roughly 55–65 minutes and 5 km at ~30–33 minutes across aggregator analyses of race-timing data (RunRepeat, PacePercentile) — **no single peer-reviewed primary source located**; these are secondary analyses of results databases, not lab studies. | 6:00/km (plan D1, already agreed) — sits at the fast end of that recreational 10 km band (10 km in exactly 60:00). |
| Walking | Bohannon & Andrews (2011), *Normal walking speed: a descriptive meta-analysis*, Physiotherapy — comfortable self-selected gait speed for healthy adults 1.2–1.4 m/s (4.3–5.0 km/h) ([ScienceDirect](https://www.sciencedirect.com/science/article/abs/pii/S0031940611000307)). The 2024 Compendium's own "brisk, 3.5–3.9 mph" band (5.6–6.3 km/h, 4.8 MET) sits just above comfortable pace. | 10:43/km (5.6 km/h) — the bottom of the Compendium's "brisk" band, one notch above Bohannon's comfortable-pace figure. |
| Hiking (flat-equivalent) | Naismith's Rule (W. W. Naismith, 1892, *Scottish Mountaineering Club Journal*) assumes 5 km/h on the flat plus climb time, still the standard planning convention ([Wikipedia summary](https://en.wikipedia.org/wiki/Naismith%27s_rule); [Advnture](https://www.advnture.com/features/average-hiking-speed)). | 12:00/km (5 km/h) flat-equivalent, taken directly from Naismith rather than re-derived — ascent is a separate, already-existing bonus in `CardioXP.Constants` and out of scope here. |
| Pool swimming (freestyle, per 100 m) | Secondary aggregation of U.S. Masters Swimming pace-chart discussion places a "solid recreational" freestyle pace at 2:00–2:30/100 m and "intermediate" at 1:40–2:00/100 m ([USMS pace chart](https://www.usms.org/fitness-and-training/fitness-pace-chart)). **No primary study of a general (non-Masters) recreational-adult pace distribution found.** | 2:00/100 m — the fast edge of the "solid recreational" bracket, matching the "moderately hard" framing used for the other activities. |
| Cycling (outdoor) | Strava's aggregate rider data reports a global average moving speed of ~21–22 km/h across all logged rides, mixing ability levels ([endurancesportswire.com](https://www.endurancesportswire.com/whats-a-good-cycling-speed-by-age-heres-what-the-data-shows/)); leisure-ride category averages ~22.7 km/h on paved surfaces. Not a designed study — it is platform telemetry, self-selected by device owners. | 25 km/h outdoor. Power reference below. |

## 2. Slow-pace floors

**No sport-specific primary evidence exists for where a "floor" should sit** — this is
a game-design choice, not a physiological one, and Phase 1 must present it as such.

One piece of physiology bears on it directly: the walk–run crossover. Below roughly
7–8 km/h (8:00–8:30/km), walking a given speed costs less energy than jogging it;
above that speed the ordering reverses (Hreljac, 1993, seminal work on the
energetically-optimal transition speed, discussed in the 2020 review *Does the
preferred walk–run transition speed on steep inclines minimize energetic cost, heart
rate or neither?*, *Journal of Experimental Biology*, [doi.org/10.1242/jeb.233056](https://doi.org/10.1242/jeb.233056)).
The 2024 Compendium's own tables show the same crossover indirectly: "walking,
4.5–4.9 mph, very very brisk" is listed at 7.0 MET, higher than "running, 4.0–4.2 mph"
at 6.5 MET — a slow jog can cost less than a fast walk at the same speed.

**Proposed gameplay floor:** a slow-pace floor of 0.4 on the speed factor (speed ÷
reference speed) for every distance activity, below which further slowness stops
reducing credit — proposed uniformly because no per-activity evidence was found to
differentiate rowing, swimming or cycling floors from running's. Separately,
**running recorded slower than 8:30/km (≈7 km/h)** is proposed to be treated as
walking rather than running, using the walk–run crossover above as the boundary,
so a slow shuffle is not scored on the running reference table at all.

## 3. Reference power

**Rowing.** Concept2 publishes watts = 2.80 ÷ (pace in seconds per metre)³ on every
PM5 monitor and at [concept2.com/training/watts-calculator](https://www.concept2.com/training/watts-calculator)
(archived at [archived.concept2.com/training/calculators/watts](https://archived.concept2.com/training/calculators/watts)).
This is a **published convention for Concept2's own ergometer** — its drag factor and
flywheel physics — not a claim about an unbranded "Rowing Machine" record, which is
exactly the caution the parent plan's D1 raises. At the 2:30/500 m reference
(150 s / 500 m = 0.300 s/m): watts = 2.80 ÷ 0.300³ = 2.80 ÷ 0.027 ≈ **103.7 W**. That
figure sits inside the 100–200 W "recreational" bracket found in §1, which is a useful
consistency check on the reference pace, not an independent derivation.

**Cycling.** Recreational-cyclist power-to-weight is commonly bracketed at 2.0–3.5 W/kg
functional threshold power (FTP), with untrained riders around 2.0–2.6 W/kg and
"intermediate recreational" around 3.0–3.9 W/kg in secondary coaching aggregations
built on Andrew Coggan's power-profiling framework (Coggan & Allen, *Training and
Racing with a Power Meter*; summarised at [roadmancycling.com](https://roadmancycling.com/blog/cycling-power-to-weight-ratio-guide)
and [trainingpeaks.com](https://www.trainingpeaks.com/blog/power-profiling/)).
**No single peer-reviewed primary source gives a population "moderately hard
recreational" figure directly** — these are coaching-industry aggregations of the
same underlying (unpublished) athlete-testing datasets. Proposed reference: **150 W**,
equivalent to about 2.1 W/kg for a 70 kg rider — the lower-middle of the "beginner"
band on the W/kg scale above, chosen because "moderately hard" should sit below FTP,
not at it.

## 4. Compendium MET values (2024 Adult Compendium, Herrmann et al.)

Herrmann, S. D., et al. (2024), *2024 Adult Compendium of Physical Activities: A third
update of the energy costs of human activities*, Journal of Sport and Health Science
([ScienceDirect](https://www.sciencedirect.com/science/article/pii/S2095254623001084);
[PMC10818145](https://pmc.ncbi.nlm.nih.gov/articles/PMC10818145/)). Individual codes
pulled from [pacompendium.com](https://pacompendium.com/) category pages.

| Activity | Code | MET |
|---|---|---|
| Tennis, singles (Taylor 420) | 15690 | 8.0 |
| Tennis, doubles (Taylor 430) | 15680 | 6.0 |
| Badminton, social singles/doubles | 15030 | 5.5 |
| Badminton, competitive match play | 15025 | 9.0 |
| Golf, walking, carrying clubs | 15265 | 4.3 |
| Golf, using power cart | 15290 | 3.5 |
| Pilates, general | 02105 | 2.8 |
| Elliptical, moderate / vigorous | 02048 / 02049 | 5.0 / 9.0 |
| Stair treadmill ergometer, general | 02065 | 9.3 |
| Circuit training, moderate / vigorous (kettlebells) | 02035 / 02040 | 5.0 / 7.5 |
| HIIT, moderate / vigorous (Tabata etc.) | 02210 / 02214 | 7.0 / 11.0 |
| Rope skipping, general | 02068 | 11.0 |
| Running, 4.0–4.2 mph / 6.0–6.3 mph / 8 mph | 12028 / 12050 / 12090 | 6.5 / 9.3 / 12.0 |
| Walking, 2.5 mph / 3.5–3.9 mph brisk / 4.5–4.9 mph | — / — / — | 3.0 / 4.8 / 7.0 |
| Hiking, cross country | — | 6.0 |
| Swimming, freestyle, slow / medium–fast | 18292 / 18290 | 5.8 / 8.0 |
| Cycling, stationary, 90–100 W / 126–150 W | 01224 / 01232 | 6.8 / 10.3 |

Three groups could not be verified to a confidence I am willing to state as fact,
and are flagged rather than guessed:

- **Rowing machine.** The codes returned for "vigorous" (5.0 MET) and "moderate,
  <100 W" (7.5 MET) are the wrong way round, and MET does not rise monotonically
  with the watt bands above them (150–199 W at 14.0, then ≥200 W at 11.0). This looks
  like an error introduced in secondary aggregation rather than the Compendium's own
  table. **No number from this group should be used until the primary PDF is opened
  directly** (candidate table PDF: [pacompendium.com/wp-content/uploads/2024/03/1_2024-adult-compendium_1_2024.pdf](https://pacompendium.com/wp-content/uploads/2024/03/1_2024-adult-compendium_1_2024.pdf)).
- **Yoga.** Aggregated results gave "Power yoga" at 2.0 MET below "Hatha, high
  intensity" at 3.0 MET and "Vinyasa" at 5.3 MET, which is internally inconsistent
  with how those styles are usually described. **No primary-verified figure for
  yoga is given here** — flagged rather than invented; direct PDF lookup needed.
- **General mixed aerobic class / "cross training".** Not confirmed in the 2024
  edition search. The 2011 Compendium (Ainsworth et al., 2011, *Medicine & Science
  in Sports & Exercise*) listed a comparable "aerobic dance, general" figure of
  around 7.3 MET, but carrying that forward eight years and one edition is an
  assumption, not a citation, and is marked `[ASSUMPTION]`.

## 5. Active time in stop-start sports

| Sport | Study | Effective/active playing time |
|---|---|---|
| Tennis (national-level men) | Smekal et al., cited in the review *Time-motion characteristics, notational analysis and physiological demands of tennis match play* ([ResearchGate](https://www.researchgate.net/publication/329885591)) | 16.3% (±6.6) |
| Tennis (international-level men, clay) | Fernandez et al., same review | 18.2% (±5.8) |
| Tennis (club-standard men) | Reilly & Palmer, same review | 27.9% (±3.9) |
| Badminton (match play) | Frontiers systematic review of match-play data by category ([frontiersin.org](https://www.frontiersin.org/journals/sports-and-active-living/articles/10.3389/fspor.2025.1466778/full)) and a junior-player notational study ([PMC9961854](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9961854/)) | ~31% (rally 7 s / rest 15 s), 32.3% (±8.4) in juniors |
| Golf (18-hole round) | Riccio, L., *Analyzing the Pace of Play in Golf: The Golf Course as a Factory* ([golfsciencejournal.org PDF](https://www.golfsciencejournal.org/article/4965-analyzing-the-pace-of-play-in-golf-the-golf-course-as-a-factory.pdf)); USGA pace-of-play reporting puts an average round at 4h30 ([usga.org](https://www.usga.org/content/usga/home-page/articles/2025/04/recognize-improve-pace-of-play-pain-points.html)) | Walking alone ≈ 100 of 240 minutes (~42%) at a 3 mph pace over ~5 miles; **the PDF's exact swing-time and wait-time split could not be extracted in this pass — no primary figure found for the wait/swing split**, only the walking share. |

**Proposed gameplay share of elapsed time counted as active**, used only when a
source does not report measured active time directly: tennis 20%, badminton 30%,
golf 45% (walking share rounded up slightly to fold in the swing itself, since a
golf swing is brief but real work). These sit inside or close to the measured
brackets above and are proposals, not the study figures themselves.

## 6. MET to heart-rate reserve

ACSM's exercise-intensity guidelines treat %heart-rate reserve as equivalent to
%VO2 reserve, correcting an earlier assumption that heart rate tracked %VO2max
instead (Swain & Leutholtz, 1997, *Heart rate reserve is equivalent to %VO2
reserve, not to %VO2max*, Medicine & Science in Sports & Exercise —
[PubMed 9139182](https://pubmed.ncbi.nlm.nih.gov/9139182/)). %VO2R is defined as
(MET − 1) ÷ (METmax − 1), and under that equivalence %HRR ≈ %VO2R.

**Assumed maximal MET.** Kaminsky et al. (2015), *Reference Standards for
Cardiorespiratory Fitness Measured With Cardiopulmonary Exercise Testing*, Mayo
Clinic Proceedings (FRIEND registry; [Mayo Clinic Proceedings PDF](https://www.mayoclinicproceedings.org/article/S0025-6196(15)00642-4/pdf))
gives 50th-percentile VO2max around 48.0 mL/kg/min (13.7 MET) for men aged 20–29,
falling with age and lower for women at every decade (37.6 mL/kg/min, 10.7 MET, for
women 20–29). A mid-life, mixed-sex recreational adult sits well below the
20-something figures used above. **Proposed working assumption: METmax = 10**
(range 8–14 across ages 20–59 and both sexes, per the FRIEND decade tables), i.e.
VO2max ≈ 35 mL/kg/min — `[ASSUMPTION]`, reviewable against the full FRIEND age/sex
table rather than the 20s figure alone.

With METmax = 10, %VO2R = (MET − 1) ÷ 9. Mapped onto v5's bands (30/60/70/80/90%
of reserve, paying 2/3/4/5/6 points a minute):

| Activity (MET, §4) | %HRR = (MET−1)/9 | v5 band | Points/min |
|---|---|---|---|
| Golf, power cart (3.5) | 27.8% | below floor | 0 |
| Walking 2.5 mph (3.0) | 22.2% | below floor | 0 |
| Golf, walking with clubs (4.3) | 36.7% | 1 | 2 |
| Walking 3.5–3.9 mph brisk (4.8) | 42.2% | 1 | 2 |
| Hiking, cross country (6.0) | 55.6% | 1 | 2 |
| Tennis, doubles (6.0) | 55.6% | 1 | 2 |
| Badminton, social (5.5) | 50.0% | 1 | 2 |
| Circuit training, moderate (5.0) | 44.4% | 1 | 2 |
| Elliptical, moderate (5.0) | 44.4% | 1 | 2 |
| Walking 4.5–4.9 mph (7.0) | 66.7% | 2 | 3 |
| HIIT, moderate (7.0) | 66.7% | 2 | 3 |
| Cycling, stationary 90–100 W (6.8) | 64.4% | 2 | 3 |
| Circuit training, vigorous (7.5) | 72.2% | 3 | 4 |
| Swimming, medium/fast (8.0) | 77.8% | 3 | 4 |
| Elliptical, vigorous (9.0) | 88.9% | 4 | 5 |
| Rope skipping, general (11.0) | ≥100% | 5 (capped) | 6 |
| HIIT, vigorous (11.0) | ≥100% | 5 (capped) | 6 |
| Running 6.0–6.3 mph (9.3) | 92.2% | 5 | 6 |
| Stair treadmill ergometer (9.3) | 92.2% | 5 | 6 |
| Cycling, stationary 126–150 W (10.3) | ≥100% | 5 (capped) | 6 |

**Open finding, not a proposal:** with METmax = 10, every Compendium entry at or
above 10 MET saturates the top band (≥90% reserve), so the duration-estimate path
cannot distinguish a hard HIIT session from an extremely hard one — both pay band 5.
A higher assumed METmax would spread these out but would also push moderate
activities further down; this trade-off is Ollie's call, not a default to silently pick.

## 7. METs at the reference paces (verified)

**22 September 2026, evening — intensity weighting.** Ollie withdrew the two single-rate
anchors (§ open question 1 in the superseded numbering) after the calibration report
showed a single rate per reference minute makes a 5 km brisk walk out-earn a 5 km run.
The replacement rule prices each activity's reference minute by its own MET, converted
through the existing MET → %HRR mapping (§6) to a v5 band and points. That rule needs a
verified MET *at the reference pace* for every distance/power activity, so the primary
PDF this section's predecessor (§4) could only describe from secondary aggregation —
[pacompendium.com/wp-content/uploads/2024/03/1_2024-adult-compendium_1_2024.pdf](https://pacompendium.com/wp-content/uploads/2024/03/1_2024-adult-compendium_1_2024.pdf)
— was opened directly and read page by page. Every figure below is quoted verbatim from
that table (Herrmann et al. 2024, cited in full in §4); none is a secondary aggregation
and none needed a fallback to an assumption or a neighbouring band.

| Activity | Reference | Code | MET | Compendium description (verbatim) |
|---|---|---|---|---|
| Rowing machine | ~100–105 W (2:30/500 m ≈ 103.7 W) | 02072 | 7.5 | "Rowing, stationary, 100 to 149 watts, vigorous effort" |
| Running | 6:00/km (10 km/h ≈ 6.2 mph) | 12050 | 9.3 | "Running, 6-6.3 mph (10 min/mile)" |
| Walking | 5.6 km/h (3.5 mph) | 17200 | 4.8 | "Walking, 3.5 to 3.9 mph, level, brisk, firm surface, walking for exercise" |
| Hiking, cross country | flat-equivalent | 17080 | 6.0 | "Hiking, cross country (Taylor Code 040)" |
| Swimming, freestyle | 2:00/100 m (moderate/medium) | 18290 | 8.0 | "Swimming, crawl, medium speed, ~50 yards/minute, vigorous effort" |
| Cycling, outdoor | 25 km/h (≈15.5 mph) | 01040 | 10.0 | "Bicycling, 14-15.9 mph, racing or leisure, fast, vigorous effort" |
| Cycling, stationary | 150 W | 01228 | 8.0 | "Bicycling, stationary, 126-150 watts" |

Two corrections against §4's earlier, secondary-sourced attempt:

- **Rowing** was withheld in §4 because the aggregated bands were internally
  inconsistent (a "vigorous" figure lower than a "moderate" one, and MET not rising
  monotonically with watts). Reading the primary table directly resolves it: general
  moderate effort at under 100 W is code 02071 (5.0 MET), the 100–149 W band above it is
  02072 (7.5 MET), 150–199 W is 02073 (11.0 MET) and ≥200 W is 02074 (14.0 MET) — rising
  monotonically as expected, with 02071/02072 simply transposed in whatever secondary
  listing §4 drew from. 103.7 W (the reference pace's Concept2-equivalent wattage, §3)
  falls in the 100–149 W band, so 7.5 is the verified figure, not §4's withheld `5.0`.
- **Cycling, stationary** was previously carried as `10.3` (§4's "126–150 W band"), but
  that figure is actually the Compendium's 151–199 W band (code 01232). The primary
  table's 126–150 W band is code 01228 at 8.0 MET — the reference power (150 W) sits at
  the *top* of that band, not inside the next one up.

Outdoor cycling and stationary cycling are separate Compendium categories (mph-banded
vs watts-banded) describing different physical setups, not the same effort measured
twice, so cycling alone carries two verified reference METs where every other activity
needs one — see the Constants doc comment on `Constants.cycling` for how the candidate
uses both. Running, walking, hiking and swimming's figures match what §4 already
carried (verifying, not changing them); rowing and cycling's watts-banded figure are
corrections. The rowing-machine and cycling-watts entries §4 previously withheld or
mis-cited are now resolved; §4's *other* unverified groups — yoga, cross-training and
general mixed-cardio class — are untouched, since none of those participate in the
reference-minute pricing this section exists for (yoga scores on `flexibilityMinutes`,
never MET; cross-training and mixed cardio have no reference pace at all).

## 8. Open questions for Ollie

1. Should running slower than 8:30/km (≈7 km/h) score as walking outright, per the
   walk–run crossover in §2, rather than on the running reference table?
2. Is METmax = 10 an acceptable working assumption for the duration-estimate path and,
   since 22 September, for every reference-minute rate too, given it saturates the top
   band for every Compendium activity at 10 MET or above?
3. The yoga MET figures in §4 could not be verified and remain withheld — is it
   acceptable for the flexibility path to keep scoring yoga on credited minutes alone
   (never MET) indefinitely, or does a primary-PDF figure still need finding for some
   other reason?
4. For golf's active-time share, only the walking portion (≈42%) has a sourced
   figure — is the proposed 45% total (walking plus swings) acceptable as a
   labelled estimate, or does this need the swing/wait split confirmed first?
5. Is a uniform 0.4 speed-factor floor acceptable across rowing, running, swimming
   and cycling, or should each have its own floor once more evidence is found?
