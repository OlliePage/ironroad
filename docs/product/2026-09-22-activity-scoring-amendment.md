# Amendment: activity scoring across Hevy and Health — 22 September 2026

**Status:** decided by Ollie on 22 September 2026 (the D1–D6 decisions in the
[activity-scoring plan](../superpowers/plans/2026-09-19-source-agnostic-activity-scoring.md)
and his sign-off of the [calibration report](../../tools/qa/calibration/activity-scoring/report.md)).
Applied on 28 September 2026 with v6 (roadmap node `sh-activity-receipts`,
stage 5's switch-on commit): `ScoringVersion.current` is v6 and the spec and
decision passages below are edited. This is the code and spec state, not a
claim about the production deployment — see
`docs/operations/production-runbook.md` §12 for the operator's own rollout
steps.

## What changes, in one paragraph

Cardio stops being Apple Health–only and heart-rate–only. An activity is
scored the same whichever app recorded it. Where it has measured performance
(distance and time, or power), the XP comes from that performance: each
activity has a fixed reference pace, a minute at that pace pays what today's
heart-rate scoring pays at the activity's published intensity (rowing and
swimming 140 base XP, running and outdoor cycling 210, walking and hiking 70),
and going faster pays in proportion to speed up to 1.5 times the reference.
Heart rate scores only activities with no performance measure; sessions with
only a duration earn half of an activity-specific estimate. Endurance or
Conditioning follows the activity and its length. Yoga and Pilates feed
Flexibility at 68 a minute. One real activity earns one award, whichever
sources recorded it.

## Passages to amend when the version ships

| Where | Today it says | It will say |
|---|---|---|
| `ironroad-app-spec.md`, **Cardio (2)** (skill list) | Both cardio skills are fed from HealthKit heart-rate samples rather than distance; the split is the median heart-rate band. | Both are fed from any recorded activity, Hevy or Health, by measured performance first and heart rate only as a fallback; the split is by activity and length (10 active minutes or less, intervals and stop-start sports to Conditioning; longer continuous efforts to Endurance; walks and hikes always Endurance). Decision 17's muscle shares stand. |
| `ironroad-app-spec.md`, **Cardio XP (MyZone bands)** | Heart-rate bands and points are the only cardio method; kilocalories are the fallback. | Adds the performance method (reference paces, intensity-priced reference minute, speed factor 0.4–1.5, power by cube root), the duration estimate at 50 per cent, and the rule that the methods are never combined. The bands table stays as the heart-rate method and as the pricing scale. |
| Grill decision 16, *Cardio reads recorded workouts only* | Health workouts only. | Recorded activities from Hevy or Health, still never ambient samples; Health summaries (type, times, distance, active duration, power, method, source ID) may reach the server, raw samples never do. |
| Grill decision 17, *Cardio attributes to muscle groups* | The map applies to Health cardio. | The map applies to the activity whatever its source; running's 33 per cent to the other cardio skill follows the new split. |
| Grill decision 39, *Cardio takes the level multiplier at 35 a point* | Parity is ten hard minutes ≈ 1.2 working sets. | Unchanged in rate; adds that a reference minute is priced at 35 a point on the activity's intensity, so ten reference minutes are 1.5 working sets rowing or swimming, 2.2 running and 0.7 walking (working set 946.6 base XP by the lifting formula). |
| Flexibility (spec and `pr-flexibility-xp`) | Rate never set. | 68 base XP a credited minute on decision 8's daily curve; yoga to Flexibility, Pilates 50/50 Core and Flexibility; no duration discount. |

## Recorded but not spec text

- Duplicates: a sure match between sources links automatically and pays once;
  a doubtful one pays once and asks "Same activity?".
- Revisions: the final figure wins, up or down, with the reason on the receipt;
  one-off rewards already given stand.
- Backpay: only the 19 September row, as one previewed correction.
- Working assumptions, marked in code: speed floor 0.4, maximal MET 10, and
  5.0 MET for cross-training and mixed classes.
