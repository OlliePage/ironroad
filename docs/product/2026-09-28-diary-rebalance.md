# Achievement diaries: a coach's rebalance

**Date:** 2026-09-28. **Roadmap:** `it-diaries-rebalance`. **Replaces the task lists in:**
`docs/product/2026-09-22-diaries.md` (its judging rules, rewards and screens still stand). **Where the
tasks live:** `content/ironroad-content.sqlite`, edited as `docs/operations/content.md` describes.

Ollie asked for every diary task to be read as a strength and conditioning coach would read it: is each
one pitched at the tier it sits in, are the tiers in the right order, and is the whole set too narrowly
about the barbell. This record is the answer and the change that follows from it.

## The verdict

The first draft had the right shape and the wrong spacing. Easy was pitched well; Medium was mostly
sound; Hard and Elite were uneven, because several Elite tasks are things a committed amateur does in
their first year or two (a marathon, the Ben Nevis ascent, a 7:30 row over 2,000 m, a 1.5 × body mass
bench press), while some Hard tasks were easier than the Medium task beside them (a 55-minute 10 km is
a gentler run than the 25-minute 5 km it sat next to). Running totals were the worst offenders: 250,000
kg on the bar was billed as years of work and is about three months of three sessions a week.

The set also had two gaps a coach would notice first. Nothing trains or rewards the trunk, although Core
is one of the fifteen skills. Nothing at all exists for cycling, conditioning or Prayer, which are the
three ways most people who do not lift would earn anything in Ironroad.

The change below re-tiers the seven diaries, adds an eighth (Core), and specifies three more that need a
small amount of app work first. There are now 162 tasks against 125.

## The yardsticks

The tiers keep the calibration the first draft gave them, and every number was checked against it:

| Tier | Who reaches it | Rough time for a keen adult |
|---|---|---|
| Easy | anyone who starts | the first few weeks |
| Medium | a keen amateur | a few months to a year |
| Hard | steady, serious work | one to three years |
| Elite | the top few per cent of people who train | years, and some talent |

For lifting the reference points are the published bodyweight-ratio standards for an adult man
(estimated one-rep maximum as a multiple of body mass), roughly: intermediate bench 1.2, squat 1.6,
deadlift 1.95, overhead press 0.75; advanced 1.5, 2.0, 2.4, 0.95; elite 1.85, 2.45, 2.85, 1.15.
**[ASSUMPTION]** these are the widely used Symmetric Strength and Strength Level bands quoted from
memory, not re-read today. For running, times are compared with a standard equivalence formula (Riegel),
so a 25-minute 5 km is treated as roughly a 52-minute 10 km and a 1 hour 55 half. For rowing the Concept2
indoor rower's 2,000 m is the reference test.

## The bridge rule

Ollie's rule for the ladder: the hardest task in a tier should be about as hard as the easiest task in
the next one, so finishing a tier means you are already standing on the next tier's first rung, and the
jump never feels like a wall. Every tier in every diary now ends with such a bridge task, and it is
usually a task that used to sit one tier higher. Tasks within a tier are also ordered from easiest to
hardest, so the page reads as a climb.

## Diary by diary

### Barbell

Easy now ends on 5,000 kg moved in one sitting (it was Medium): a beginner reaches it within a month or
so of running a proper programme, and it prepares for Medium's first loaded tasks. Medium gains an
overhead press at half your body mass for five, which it lacked, 100,000 kg in all, and a bridge of a
4 × body mass total, the usual marker of a lifter leaving the novice stage. "Log ten different barbell
lifts" is gone, because variety of exercise names is not something a coach would reward.

Hard keeps its four lifts and its 5 × total. Its one-rep targets are not perfectly in proportion (the
1.25 × bench is the softest, the 2.25 × deadlift the stiffest), but each sits between the intermediate
and advanced bands, which is the tier's job. 1,000,000 kg in all moves down from Elite (about a year of
steady training), and the 1.5 × bench moves down as the bridge, since that is the advanced band, not the
elite one. Elite gains a 1.75 × bench and a 1.1 × overhead press, both genuinely top-few-per-cent lifts,
and a 2,500,000 kg lifetime total. The 6.5 × total stays, now slightly below the sum of the three lift
targets (6.75), so a lifter strong in two lifts can reach it first.

### Dumbbell

The ratios were close; the running totals and rows were off. The 0.2 × body mass shoulder press moves
into Easy as its bridge. Medium's row goes from 0.3 to 0.35 × body mass (0.3 was a first-month weight),
the loaded single-leg squat or lunge at 0.25 × body mass moves down from Hard to become Medium's bridge,
and 50,000 kg in all moves down from Hard. Hard's single-leg target becomes 0.35 and its bench bridge
becomes half your body mass in each hand. Elite's row goes to 0.75, its single-leg work to half your body
mass in each hand, and its lifetime volume to 1,000,000 kg. "Log ten different dumbbell lifts" goes for
the same reason as the barbell one.

### Calisthenics

Easy ends on 20 push-ups in one set, a clean step towards Medium's 30. Five dips with a quarter of your
body mass added moves from Hard to become Medium's bridge, since it is the easiest of the weighted tasks.
The first muscle-up moves from Elite to be Hard's bridge: plenty of dedicated trainees get one within a
couple of years, whereas a ten-second front lever or a 60-second freestanding handstand is truly rare.
Elite gains 5,000 pull-ups and chin-ups in all. The L-sit leaves for the new Core diary.

**[ASSUMPTION]** Hevy's "Handstand Hold" is logged freestanding. If people log wall handstands under
it, the handstand tasks are each a tier too generous and should become wall-free only by a rename.

### Core (new)

Core is one of the fifteen skills and had no diary. This one is built from nine exercises Hevy already
names in its own library, so it needed no app change: plank, side plank, hanging leg raise, toes-to-bar,
ab wheel, L-sit, dragon flag, and any exercise Hevy files under the abdominals for "five different core
exercises". It runs from a 60-second plank and five hanging leg raises, through a two-minute plank (the
last plank task on purpose: coaches stop timing planks beyond two minutes, because it stops building
anything), ten toes-to-bar and a 30-second L-sit, to ten dragon flags, 30 toes-to-bar and a 60-second
L-sit at Elite. It pays lamps like the others. It has no Elite cosmetic yet; one is owed to
`it-cosmetics`, with its art. Its icon uses the app's spare shield picture.

### Road

The pace ladder is now internally consistent. The 55-minute 10 km moves to Medium, where it belongs
beside the 30-minute 5 km; the half marathon becomes Medium's bridge, because a keen runner finishes
one within their first year. Hard gains a 50-minute 10 km (the partner of its 25-minute 5 km), takes
the 1 hour 45 half and the first marathon down from Elite, and its lifetime distance becomes 1,000 km.
Elite's times are brought into line with its 20-minute 5 km: 10 km in 42 minutes (45 was the equivalent
of a 21:40 5 km), a 1 hour 35 half, a 3 hour 30 marathon, and 2,500 km in all.

### Hills

Ben Nevis in one outing is a hard, proud day that thousands of ordinary walkers do each year, so it moves
from Elite to Hard's bridge; the height of Everest in all is about one keen season on the fells, so it
moves to Hard too. Easy ends on a 300 m climb, Medium gains a 500 m climb and ends on 750 m, and Hard
gains 1,000 m in one outing. Elite keeps the National Three Peaks inside 24 hours and gains a 40 km hike
(the length of the Welsh 3000s), 2,000 m in one outing, and the height of Everest three times in all.

### Water

The rowing ladder was compressed: 8:30 for 2,000 m is a first-attempt time for many men, and 7:30 is a
good club-level time rather than an elite one. It now reads 8:30 (Easy's bridge), 8:00 (Medium), 7:30
(Hard) and 7:00 (Elite). Swimming 1,500 m continuous moves to Medium's bridge, and 1,500 m in 25 minutes
(1:40 per 100 m, a strong masters swimmer, not an elite one) moves to Hard's bridge; Elite's swim becomes
1,500 m in 22:30. The rowing half marathon moves to Hard and Elite gains the rowing marathon. "Log a
swim, a row and a paddle" is gone from Easy, because the first tier should not need access to a kayak;
paddling still has its 5 km task at Medium.

### Mobility

A single long session was being used as the difficulty measure, and one class is not years of work: a
60-minute yoga class, which used to be Hard, is what most beginners book in their first week. The
one-sitting tasks now stop at 90 minutes in Hard, and the upper tiers are carried by consistency and
volume instead: six weeks in a row at Medium, twelve weeks as its bridge, 26 weeks at Hard, and at Elite
52 weeks in a row plus an hour in each of 26 consecutive weeks.

## What happens to the ticks already earned

Ticks follow the evidence, so the new lists re-judge everything Ollie has logged the moment they are
published. Nothing already claimed is taken back: a claimed tier stays claimed even if a new task
appears in it. A task that moved tier has a new name inside the file, so if it was already ticked it
will be announced once more ("Well done! You have completed an easy task…"); a burst of more than three
collapses into one line. Tasks raised in difficulty may untick, and will show their best so far.

The new lists ship in the app and server as the built-in copy, but the live server serves whatever was
last published. **Nothing changes on the phone until the content is published** with
`python3 tools/content/content.py publish`, which asks for the publishing key and a typed `PUBLISH`.

## Three diaries that need a small build first

> **22 December 2026:** Cycling and Prayer are built as written below. Players see them once the content is
> published (`docs/operations/content.md`, *The Cycling and Prayer diaries: rollout order*). An indoor ride
> ticks "Log a ride." and nothing else, and a ride averaging over 60 km/h does not count. Conditioning still
> waits.

Each of these needs a new activity kind, which the content file cannot add on its own (see
`docs/operations/content.md`, *What still needs code*). They are specified here so the build is only
plumbing. Every task below uses one of the existing 22 kinds of check.

### Cycling (Endurance)

Cycling is the most common cardio after walking and running, and the Endurance skill already earns XP
from it; it needs an outdoor and an indoor `cycling` activity kind read from Apple Health and from
Hevy's Cycling, Spinning and Recumbent Bike exercises. **[ASSUMPTION]** Health's workout duration
includes stops, so average-speed tasks are a little harsher than a cycling computer's moving average.

| Tier | Tasks |
|---|---|
| Easy | Log a ride · Ride 10 km · Cover 100 km by bike in all · Ride 20 km in one hour or less (bridge) |
| Medium | Ride 50 km · Climb 500 m on one ride · Cover 1,000 km in all · Ride 40 km in 1 hour 30 or less · Ride 100 km (bridge) |
| Hard | Ride 160 km (an imperial century) · Climb 1,500 m on one ride · Cover 5,000 km in all · Ride 40 km in 1 hour 20 or less (bridge) |
| Elite | Ride 200 km in one outing · Climb 3,000 m on one ride · Ride 40 km in 1 hour 5 or less · Cover 20,000 km in all |

### Conditioning

Conditioning is earned from short, hard efforts: intervals, circuits and racket and team sports. Two
parts are possible with today's checks once a `conditioning` activity kind groups those Health workout
types: time and consistency. The part a coach cares about most, time spent above 80 per cent of maximum
heart rate, needs a new check kind and a heart-rate summary on each outing, which widens what the phone
sends about a Health workout. That is Ollie's call, so it is listed separately.

| Tier | Tasks |
|---|---|
| Easy | Log a HIIT or circuit workout · Do 20 minutes of conditioning in one outing · Conditioning in two weeks in a row · Row 500 m in 1:50 or less (bridge) |
| Medium | Log three different sports · Do 45 minutes in one outing · Six weeks in a row · 20 hours in all · Row 500 m in 1:40 or less (bridge) |
| Hard | 90 minutes in one outing (a full match) · 26 weeks in a row · 100 hours in all · Row 500 m in 1:35 or less (bridge) |
| Elite | Row 500 m in 1:30 or less · 52 weeks in a row · 300 hours in all |

The 500 m row sprints read the existing rowing kind, so they could ship today in the Water diary if
Conditioning waits.

### Prayer

Prayer is earned from mindful minutes, and it decays fastest of all the skills, so its diary should
reward a practice kept up rather than one long sit. The phone already reads mindful sessions for Prayer
XP; the diary needs a `mindful` activity kind so those sessions reach the diary judge as outings, the
same summary (start, end, duration) a yoga workout sends today.

| Tier | Tasks |
|---|---|
| Easy | Log a mindful session · Ten minutes in one sitting · Two weeks in a row · One hour in all · Twenty minutes in one sitting (bridge) |
| Medium | Six weeks in a row · Ten hours in all · 30 minutes in one sitting · An hour in each of four weeks in a row (bridge) |
| Hard | 26 weeks in a row · 50 hours in all · 45 minutes in one sitting · An hour in each of twelve weeks in a row (bridge) |
| Elite | 52 weeks in a row · 200 hours in all · An hour in each of 26 weeks in a row |

## Further suggestions

These are coaching points the current rules cannot express, in rough order of value.

1. **Cap estimated maxima at ten repetitions for Hard and Elite.** Epley's formula overestimates from
   high-repetition sets, and a 1.75 × squat claimed from a set of twelve is a generous reading. A cap per
   task would need a small judge change.
2. **Carries for grip.** Forearms is a skill, and the farmer's walk is the standard grip test (body mass
   in each hand, or half each hand for a beginner). Hevy records it as weight and distance, which no
   check reads yet; one new kind ("carry a load for a distance") would unlock Grip tasks.
3. **Strength ratios for women.** Every ratio assumes an adult man's standards. If Ironroad is ever used
   by anyone else, the ratios should scale by sex (women's bands sit roughly 25 to 40 per cent lower on
   the upper body) and possibly by age for the running and rowing times.
4. **The overhead press standard.** The separate strength standards treat a 1.0 × body mass overhead
   press as equal to a 1.0 × bench press. By the same bands it is far harder (advanced to elite against
   the bench's intermediate); 0.75 would match the others.
5. **Pulling and hip-dominant lifts.** A barbell row at body mass for five (Back) and a barbell hip thrust
   at 1.5 × body mass for eight (Glutes) are good Hard tasks when the Barbell diary next grows.

## 2026-09-28 addendum: "different lifts" counts by lift, not by equipment template

PR #227's review (it-diaries-polish) found that a "log N different lifts" task was counting Hevy exercise
templates rather than lifts as the player knows them: two equipment versions of one lift (a barbell squat
and a dumbbell squat, say) counted as two different lifts, and an untrained equipment sibling of an
already-counted lift ("Bulgarian Split Squat (Barbell)" when only the dumbbell version had ever been
trained) still showed as "counting towards" the task on the Lifts list. Owner decision (Ollie, 28 Sep
2026): count distinct **lifts**, grouped the same way the Lifts list itself groups them (`LiftMovement`'s
key — the same one `LiftRecords`/`LiftAggregation` use to fold equipment variants into one row). Two
equipment versions of one lift now count once; a diary mark for that kind of task considers a lift already
counted (and so never marks it again) as soon as any one of its equipment variants has counted, not only
the specific template that did. Live judging honours this immediately: a history that only reached its
target through two versions of one lift now reads as open again, the same "nothing is locked in until it
is claimed" rule every other live standing already follows (a tier already claimed keeps its claim
regardless).
