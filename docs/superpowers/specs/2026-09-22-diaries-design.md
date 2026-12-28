# Achievement diaries — technical design

> **23 September 2026:** superseded in part by
> `docs/superpowers/specs/2026-09-23-content-pipeline-and-live-diaries-design.md`. The catalogue moves out of
> Swift into a content file Ollie edits in DataGrip and publishes, and ticks are no longer permanent: they
> follow the history and can be struck out with a swipe. Where the two disagree, the newer document wins.

**Date:** 2026-09-22. **Roadmap:** `it-diaries`. **Product record:**
`docs/product/2026-09-22-diaries.md` (the 125 tasks, the judging rules in
player terms, rewards and the screen). This document says how it is built.
Where the two disagree on behaviour the product record wins and this one is
corrected.

## Shape of the build

One pure judge in `IronroadCore`, run on the server, over two kinds of
evidence: the stored Hevy set trace and outing summaries (Health workouts the
phone submits, plus Hevy cardio exercises derived from the trace). The server
materialises completions into a permanent table when the diaries are read or
new outings arrive. The phone reads the result, submits outings, acknowledges
messages and claims rewards. Nothing runs inside the score commit, so the
work never touches `ScoringWorkoutProcessor` or the replay, both of which
other branches are changing.

```text
Hevy webhook ─► score commit (unchanged) ─► workout_log / workout_set / exercise_template
Phone: HealthKit ─► DiaryOutingPayload summaries ─► POST /diaries/outings ─► diary_outing
GET /diaries ─► evidence (sets + Hevy outings + Health outings + body mass + pauses)
            ─► DiaryJudge.evaluate ─► INSERT OR IGNORE diary_task_completion ─► DiariesPayload
POST /diaries/seen                ─► diary_task_completion.seen_at
POST /diaries/{diary}/{tier}/claim ─► diary_reward_claim + bagAdjust
```

Judging on read rather than in the score commit costs one query set per read
(a few thousand rows for a year of training) and gains isolation: the judge
can change without a scoring version, and the score commit stays owned by
the scoring work. A later push for tier completions (`nt-diary-notices`)
calls the same materialisation after each scored workout.

## Core (`Sources/IronroadCore/Diaries/`)

### Identifiers

- `DiaryID: String, CaseIterable, Codable` — `barbell`, `dumbbell`,
  `calisthenics`, `road`, `hills`, `water`, `mobility`, in that display order.
- `DiaryTier: String, CaseIterable, Codable, Comparable` — `easy`, `medium`,
  `hard`, `elite`.
- `DiaryOutingKind: String, CaseIterable, Codable` — `running`, `walking`,
  `hiking`, `swimming`, `rowing`, `paddling`, `yoga`, `pilates`,
  `stretching`, `mindAndBody`. Groups: `onFoot` (the first three), `water`
  (swimming, rowing, paddling), `mobility` (the last four). Each kind has a
  duplicate family: the three on-foot kinds share one, the others are their
  own, except the four mobility kinds, which share one.
- Task ids are stable strings `"<diary>.<tier>.<slug>"`, for example
  `"barbell.hard.bench-1.25"`. The slug encodes the threshold; changing a
  threshold means a new id, so a stored completion always means what it said.
  `DiaryCatalogue.version = 1`.

### Evidence

```swift
public struct DiarySetEvidence: Sendable, Equatable {
    workoutID: String; startedAt: Date?; occurredAt: Date   // workout end
    exerciseIndex: Int; setIndex: Int
    templateID: String?; title: String          // template title, else exercise title
    templateType: String?; primaryMuscleGroup: String?; isCustom: Bool
    setType: String                              // Hevy raw set type
    weightKilograms: Double?; repetitions: Double?
    durationSeconds: Double?; distanceMetres: Double?
}
public struct DiaryOutingEvidence: Sendable, Equatable {
    id: String; source: DiaryOutingSource        // .hevy or .health
    kind: DiaryOutingKind; startedAt: Date; endedAt: Date
    durationSeconds: Double; distanceMetres: Double?; ascentMetres: Double?
}
public struct DiaryEvidence: Sendable {
    sets: [DiarySetEvidence]; healthOutings: [DiaryOutingEvidence]
    bodyMass: @Sendable (Date) -> BodyMassReading?
    pauses: [DateInterval]                       // decay pauses; open pause ends at `now`
    now: Date
}
```

`DiaryOutings.fromHevy(sets:rules:)` derives Hevy outings from sound working
sets only (`rules.isSound`, the lift sets' own bound, so an absurd Hevy value
cannot permanently tick a distance, pace or total task): sets whose template
matches a `DiaryOutingTemplates` entry (Running, Treadmill, Walking, Hiking,
Rowing Machine, Swimming, Yoga, Stretching, Pilates) are grouped by workout
and kind into one outing each, with distance and duration summed and the span
the workout's start (or end minus duration) to its end. Treadmill is
`running` when its pace is at or under `rules.treadmillRunningSecondsPerKilometre`
(480) and `walking` otherwise.

Duplicates only matter when outings are added together (R1 ruling,
2026-09-23, replacing the original cross-source merge). A presence or
single-outing requirement (`logOuting`, `logEachOuting`, `outingDistance`,
`outingPace`, `outingDuration`, `outingAscent`) reads every outing raw —
Hevy plus every Health outing, no de-duplication at all: a second copy of
one activity cannot make "one outing reached X" truer than the best single
copy. An aggregate requirement (`totalDistance`, `totalDuration`,
`totalAscent`, `ascentWithin`, `weeksInARow`) reads
`DiaryOutings.groups(_:rules:)` instead. Health outings first collapse among
themselves exactly as before — two apps recording one activity: the
survivor is the larger distance, else the longer duration, else the smaller
id, with ascent the maximum. Each collapsed Health activity then links to
*every* Hevy outing of the same duplicate family it overlaps by at least
`rules.duplicateOverlapFraction` (0.5) of the shorter span, never to another
Hevy outing directly. A `DiaryOutingGroup` is a connected component of Hevy
outings and collapsed Health activities joined by those links (an unlinked
outing is a group of one); for a kind set, its distance, duration or ascent
is the larger of the summed Hevy-side members and the summed Health-side
members (a missing value counts as 0 within a side's sum; the result is nil
for distance/ascent only when every member counted towards that kind set has
none at all).

### Requirements and matchers

`DiaryLiftMatcher` is the strength standards' matcher shape with an exact
title list added: `anyOf`, `allOf`, `noneOf` (case-insensitive substrings),
`exactTitles`, `types` (Hevy exercise types) and optional
`primaryMuscleGroups`. Custom templates never match. `DiaryMovements` holds
the named matchers (bench, squat, deadlift, overheadPress, barbellAny,
dumbbellBench, dumbbellPress, dumbbellRow, dumbbellAny, unilateral,
singleLegLoaded, pullUpStrict, pullOrChinStrict, pushUp, dip,
weightedPullOrChin, weightedDip, pistol, muscleUp, handstandHold, lSit,
frontLever, deadHang, bodyweightAny). Each is pinned by a test against the
captured library `qa/fixtures/exercise-templates.json`, listing exactly which
real titles it accepts. That test exists because the strength standards'
deadlift matcher shipped expecting a lower-back primary muscle while Hevy
files the barbell deadlift under glutes, and nothing noticed.

```swift
public indirect enum DiaryRequirement: Sendable, Equatable {
    case logLift(DiaryLiftMatcher)
    case distinctLifts(DiaryLiftMatcher, count: Int)
    case repetitionsInSet(DiaryLiftMatcher, repetitions: Double)          // unloaded
    case loadForRepetitions(DiaryLiftMatcher, bodyMassRatio: Double, repetitions: Double)
    case addedLoadForRepetitions(DiaryLiftMatcher, bodyMassRatio: Double, repetitions: Double)
    case estimatedMax(DiaryLiftMatcher, bodyMassRatio: Double)
    case estimatedTotal([DiaryLiftMatcher], bodyMassRatio: Double)
    case holdSeconds(DiaryLiftMatcher, seconds: Double)
    case volumeInSitting(DiaryLiftMatcher, kilograms: Double)
    case lifetimeVolume(DiaryLiftMatcher, kilograms: Double)
    case lifetimeRepetitions(DiaryLiftMatcher, repetitions: Double)
    case logOuting(Set<DiaryOutingKind>)
    case logEachOuting([Set<DiaryOutingKind>])
    case outingDistance(Set<DiaryOutingKind>, metres: Double)
    case outingPace(Set<DiaryOutingKind>, metres: Double, seconds: Double)
    case outingDuration(Set<DiaryOutingKind>, seconds: Double)
    case outingAscent(Set<DiaryOutingKind>, metres: Double)
    case totalDistance(Set<DiaryOutingKind>, metres: Double)
    case totalDuration(Set<DiaryOutingKind>, seconds: Double)
    case totalAscent(Set<DiaryOutingKind>, metres: Double)
    case ascentWithin(Set<DiaryOutingKind>, metres: Double, windowSeconds: Double)
    case weeksInARow(Set<DiaryOutingKind>, weeks: Int, minimumSecondsPerWeek: Double)
}
```

Semantics, all over working sets (`rules.workingSetTypes`: normal, dropset,
failure) and chronological order (sets by occurredAt, workoutID,
exerciseIndex, setIndex; outings by endedAt, id):

| Case | Satisfied by | Completion time |
|---|---|---|
| `logLift` | any matching set with repetitions > 0 or duration > 0 | that set's workout |
| `distinctLifts` | count distinct matching template ids ≥ count | workout adding the last one |
| `repetitionsInSet` | one set, weight nil or 0, repetitions ≥ n | that workout |
| `loadForRepetitions` | one set, weight ≥ r × verified mass, repetitions ≥ n | that workout |
| `addedLoadForRepetitions` | same, on a weighted-bodyweight template, weight = added load | that workout |
| `estimatedMax` | e1RM (Epley, `LiftingXP.estimatedOneRepMax`) of a set of two to twelve repetitions ≥ r × verified mass | that workout |
| `estimatedTotal` | sum over matchers of best e1RM ÷ its own day's verified mass ≥ r | workout where the running sum crosses |
| `holdSeconds` | one set duration ≥ s | that workout |
| `volumeInSitting` | Σ weight × repetitions of matching sets in one workout ≥ kg | that workout |
| `lifetimeVolume` / `lifetimeRepetitions` | running Σ over all matching sets ≥ target | workout crossing |
| `logOuting` | any outing of a kind | that outing |
| `logEachOuting` | every group has at least one outing | outing completing the set |
| `outingDistance` | one outing distance ≥ m × `distanceTolerance` (0.99) | that outing |
| `outingPace` | one outing distance ≥ m × 0.99 and duration ÷ distance ≤ s ÷ m | that outing |
| `outingDuration` / `outingAscent` | one outing ≥ target | that outing |
| `totalDistance` / `totalDuration` / `totalAscent` | running Σ over `DiaryOutings.groups` ≥ target, each group's own amount being the larger of its summed Hevy-side and Health-side members (R1 ruling) | group crossing, dated to its own `endedAt`/`id` |
| `ascentWithin` | Σ ascent of groups wholly inside some window of `windowSeconds` starting at a group's start ≥ m | last group of the first such window, dated to its own `endedAt`/`id` |
| `weeksInARow` | n consecutive calendar weeks (Monday start, `rules.weekTimeZoneIdentifier` "Europe/London") each with Σ duration (over groups) ≥ minimum; weeks overlapping a pause are skipped, neither breaking nor counting | end of the last group of the nth week, dated to its own `endedAt`/`id` |

Every presence and single-outing case above (`logOuting` through `outingAscent`) instead
reads outings raw — no de-duplication — sorted by `endedAt`, then `id`, so each completes
on the earliest qualifying outing regardless of the order evidence arrived in (S1 ruling,
2026-09-23: the array order the store returns has no guarantee, and a completion date is
permanent).

A mass is verified exactly as `StrengthStandards.isVerified` decides (a
measured reading on or before the lift and no more than 14 days old, or a
configured mass). A task whose requirement needs a mass and has none shows
progress from verified lifts only and the detail line "Needs a recorded body
mass" when nothing is verified.

### Judge and catalogue

```swift
public struct DiaryTask: Sendable, Equatable, Identifiable {
    id: String; diary: DiaryID; tier: DiaryTier; text: String; detail: String?
    requirement: DiaryRequirement
}
public enum DiaryCatalogue { static let version = 1; static let tasks: [DiaryTask] }
public struct DiaryCompletion: Sendable, Equatable { occurredAt: Date; evidenceRef: String; summary: String }
public struct DiaryProgress: Sendable, Equatable { fraction: Double; text: String }
public struct DiaryStanding: Sendable, Equatable { taskID: String; completion: DiaryCompletion?; progress: DiaryProgress? }
public enum DiaryJudge {
    static func evaluate(_ evidence: DiaryEvidence, tasks: [DiaryTask] = DiaryCatalogue.tasks,
                         rules: DiaryRules = .default) -> [DiaryStanding]
}
```

`DiaryRules` holds every constant named above plus the outing validation
bounds used by the route (`maximumOutingsPerSubmission` 50, `maximumOutingSeconds`
172,800, `maximumOutingMetres` 1,000,000, `maximumAscentMetres` 20,000,
`maximumFutureSkewSeconds` 300). The judge is pure and total: bad numbers
(non-finite, negative, or beyond a plausible bound) are skipped, never
thrown. Evidence summaries and progress text are formatted in Core with
en-GB conventions and fixed decimals so server strings never depend on the
host locale.

Every set sound in isolation can still describe an outing no body could
produce, so the context checks the outing as a whole too (S2 ruling,
2026-09-23), skipping one everywhere — presence, single-outing checks and
grouping alike — when: a Hevy outing's summed duration exceeds its own
workout's span (end − start, when the start is known) by more than
`hevySpanToleranceSeconds` (60); its average speed (distance ÷ duration,
both present and positive) exceeds `maximumOnFootMetresPerSecond`
(30 km/h) for a `DiaryOutingKind.onFoot` kind or `maximumWaterMetresPerSecond`
(25 km/h) for a `DiaryOutingKind.water` kind; or a `DiaryOutingKind.mobility`
outing's duration exceeds `maximumMobilitySeconds` (14,400, four hours).
A malformed Health outing is still refused at the route; a well-formed but
implausible one is accepted and then ignored by the judge.

### Payloads (`DiaryPayloads.swift`)

- `DiariesPayload { catalogueVersion, evidenceSince: Date?, diaries: [DiaryPayload], notices: [DiaryNoticePayload] }`
- `DiaryPayload { id, name, motto, tiers: [DiaryTierPayload] }`
- `DiaryTierPayload { tier, name, tasks: [DiaryTaskPayload], completedCount, taskCount, reward: DiaryRewardPayload }`
- `DiaryTaskPayload { id, text, detail?, completedAt?, evidence?, progress: DiaryProgressPayload? }`
- `DiaryRewardPayload { items: [DiaryRewardItemPayload{itemID, name}], claimable: Bool, claimedAt: Date? }`
- `DiaryNoticePayload { taskID, diary, tier, completedAt, message, tierMessage? }`
- `DiaryOutingPayload { id, kind, startedAt, endedAt, durationSeconds, distanceMetres?, ascentMetres? }`
- `DiaryOutingSubmission { outings }`, `DiaryOutingReceipt { recorded, duplicates, conflicts: [String], newlyCompleted: [String] }`
- `DiaryAcknowledgement { taskIDs }`, `DiaryAcknowledgementReceipt { acknowledged }`,
  `DiaryRewardClaimReceipt { diary, tier, items, claimedAt, duplicate }`

All coded with `APIJSONCoding`. `DiaryOutingPayload.validate(now:rules:)`
returns a reason code or nil: lowercase UUID id, known kind, finite
non-negative numbers, start ≤ end, end ≤ now + skew, duration > 0 and ≤
end − start + 60 s and ≤ the maximum, distance and ascent within bounds.

### Copy and rewards

- `DiaryCopy`: diary names and mottoes, tier names, the notice templates
  ("Well done! You have completed an easy task in the Road Diary.",
  "Congratulations! You have completed all of the easy tasks in the Road
  Diary."), and `DiaryCopy.noticeLines(_:)`, which collapses more than three
  task notices into "You have completed 12 diary tasks." while keeping every
  tier message.
- Registered in `DisplayCopyRegistry.registerCoreTables()`: context `diaries`
  (task texts, details, sample summaries and progress texts) at the record
  tier, added to `DisplayCopyPolicy.Contexts.record` with its justification
  (a diary task is a retrospective record of a feat: it may name the movement
  and the threshold, never a schedule), and context `diaryNotices` (names,
  mottoes, notice templates, reward names) at the strict instruction tier
  because a notice may later travel as a push. Both join `requiredContexts`.
- `DiaryRewards.items(diary:tier:)`: easy `lamp_lesser`, medium
  `lamp_standard`, hard `lamp_greater`, elite `lamp_radiant` plus the diary's
  cosmetic. Seven cosmetics join `ItemCatalog`: `knurled_tabard` (body),
  `twinbell_bracers` (hands), `chalked_cape` (cape), `mile_eaters_leggings`
  (legs), `summit_hood` (head), `tidewater_amulet` (neck), `lotus_band`
  (ring).

## Server

### Store and schema

`Sources/IronroadServer/DiaryStore.swift`:

```swift
public enum DiaryStoreError: Error, Sendable, Equatable {
    case unavailable, notFound, invalid(String), tierIncomplete
}
public protocol DiaryStore: Sendable {
    func diaries(at date: Date, for user: UserID) async throws -> DiariesPayload
    func recordOutings(_ submission: DiaryOutingSubmission, at date: Date, for user: UserID) async throws -> DiaryOutingReceipt
    func acknowledge(_ request: DiaryAcknowledgement, at date: Date, for user: UserID) async throws
    func claimReward(diary: DiaryID, tier: DiaryTier, at date: Date, for user: UserID) async throws -> DiaryRewardClaimReceipt
}
```

`Sources/IronroadPersistence/SQLiteDiaryStore.swift` with `migrateDiaries(in:)`,
registered as `"v43-diaries"` (v42 is taken by `claude/source-neutral-outcomes`;
renumber at merge if needed, content independent of the number):

```sql
CREATE TABLE diary_outing (
    user_id TEXT NOT NULL, outing_id TEXT NOT NULL, kind TEXT NOT NULL,
    started_at REAL NOT NULL, ended_at REAL NOT NULL, duration_seconds REAL NOT NULL,
    distance_metres REAL, ascent_metres REAL,
    payload_json TEXT NOT NULL, recorded_at REAL NOT NULL,
    PRIMARY KEY (user_id, outing_id));
CREATE TABLE diary_task_completion (
    user_id TEXT NOT NULL, task_id TEXT NOT NULL, catalogue_version INTEGER NOT NULL,
    completed_at REAL NOT NULL, evidence_ref TEXT NOT NULL, evidence_summary TEXT NOT NULL,
    recorded_at REAL NOT NULL, seen_at REAL,
    PRIMARY KEY (user_id, task_id));
CREATE TABLE diary_reward_claim (
    user_id TEXT NOT NULL, diary_id TEXT NOT NULL, tier TEXT NOT NULL,
    claimed_at REAL NOT NULL, items_json TEXT NOT NULL,
    PRIMARY KEY (user_id, diary_id, tier));
```

Plain `CREATE TABLE`s with no `ALTER … ADD COLUMN … CHECK` (the jammy
production SQLite lesson). Value rules live in Swift.

- **Evidence.** One read of current sets: `workout_set ⋈ workout_exercise ⋈
  workout_log` for the user with `workout_log.deleted_at IS NULL`, left-joined
  to `exercise_template` (title, type, primary muscle, is_custom; a set whose
  template is missing from the cache matches nothing). All `diary_outing`
  rows. Body mass through `SQLiteBodyMassProvider.readingResolver` inside the
  transaction. Pauses from `decay_pause` (`ended_at` null means open, closed
  at `now`). `evidenceSince` is the earliest `workout_log.ended_at` for the
  user, nil when there is none.
- **Materialise.** Inside one `write` transaction: build evidence, judge,
  `INSERT OR IGNORE` a completion for every satisfied task not yet stored
  (catalogue version, evidence ref and summary frozen at that moment), then
  read completions and claims and build the payload. A completion is never
  deleted or rewritten, so a Hevy edit or deletion that removes the evidence
  leaves the tick standing (decision 4's world-state rule).
- **Outings.** Validate the whole batch first (any invalid outing rejects the
  batch with its reason); then per outing: absent → insert; present with the
  identical canonical payload → duplicate; present and different, or another
  player's (28 December 2026) → listed in `conflicts`, not an error. Then materialise and report newly completed ids.
- **Acknowledge.** `UPDATE … SET seen_at = ? WHERE seen_at IS NULL AND
  task_id IN (…)`; unknown ids are ignored.
- **Claim.** Materialise first, then require every task of the tier
  completed (`tierIncomplete` otherwise); an existing claim returns it with
  `duplicate: true`; otherwise insert the claim and `bagAdjust(+1)` each item
  in the same transaction.

### Routes (`WebhookRouter.build(…, diaries:)`)

| Route | Key | Body | Answers |
|---|---|---|---|
| `GET /diaries` | read | — | 200 payload |
| `POST /diaries/outings` | app-write | ≤ 16 KiB, exact keys | 200 receipt; 400 `diary_outing_invalid` with `reason` |
| `POST /diaries/seen` | app-write | ≤ 4 KiB, `{"taskIDs": […]}`, ≤ 200 ids | 200 `{"acknowledged": n}` |
| `POST /diaries/:diary/:tier/claim` | app-write | empty or `{}` | 200 receipt; 404 unknown diary or tier; 409 `diary_tier_incomplete` |

A nil store answers 503 `diaries_unavailable` on every route; the
write routes also answer 503 when no app-write key is configured, as the
derived-award route does. Unexpected store errors log and answer 503.

### Flag

`DIARIES_ENABLED` (`ServerConfiguration`, default false) passes
`diariesEnabled` to `SQLiteStoreSet`. The store is always built; every method
throws `.unavailable` while the flag is off, which the routes answer 503
`diaries_unavailable`. The QA server defaults it on. Production stays off
until Ollie has read the task lists, because completions are permanent.

## Phone

- **API.** `SkillsAPIClient.diaries()`, `submitDiaryOutings(_:)`,
  `acknowledgeDiaryNotices(_:)`, `claimDiaryReward(diary:tier:)`, following
  `bag()` and `submitDerivedAward` (read key for the GET, app-write for the
  POSTs). A 503 `diaries_unavailable` maps to a dedicated error so the screen
  can say the diaries are not switched on.
- **Health.** `Apps/iOS/HealthKitDiaryOutingClient.swift`, separate from the
  cardio client so the two can change independently: one bounded
  `HKSampleQuery` of workouts ending on or after `since` (ascending, limit
  1,000); `kind(for: HKWorkoutActivityType)` maps running and track and field,
  walking, hiking, swimming, rowing, paddle sports, yoga, Pilates,
  flexibility and cool-down (stretching), mind and body and tai chi (mind and
  body); duration from `workout.duration`, distance from `totalDistance`,
  ascent from `HKMetadataKeyElevationAscended`. No new read types: all three
  come with the workout sample the existing switch already authorises.
- **Store.** `PhoneDiaryStore` (`@MainActor`, `ObservableObject`), injected
  like `PhoneBagStore`: cached payload per connection scope through
  `ReadSnapshotCache<DiariesPayload>`; a small per-scope ledger of submitted
  outing ids (`PhoneDiaryOutingLedger`, protected file, bounded to 2,000
  ids). `refresh()` reads Health outings since `evidenceSince` (or 30 days
  when unknown) when Workouts from Health is on, submits unsent ones in
  batches of 50, marks accepted, duplicate and conflicting ids as sent, then
  fetches and caches the payload. `acknowledge()` posts the shown notices;
  `claim(diary:tier:)` posts and refreshes. A generation counter drops stale
  responses after a scope change.
- **Screens** (`Apps/iOS/PhoneDiaryViews.swift`):
  `PhoneQuestsPanel` wraps the existing board with a two-tab strip, Board and
  Achievements (last choice kept per device), and carries the accessibility
  identifier `phone.quests.screen` that two UI tests already wait for.
  `PhoneAchievementsView` shows the notice lines, then the seven diaries as
  stone rows with Easy/Medium/Hard/Elite marks (glyph, word and colour) and a
  task count, each pushing `PhoneDiaryJournalView` inside the panel's
  navigation stack: a parchment page with a section per tier, tasks as
  sentences, done ones struck through with date and evidence, others with a
  progress bar and its text, and the tier's reward with a Claim button.
  States: loading, not switched on, not connected, error over a cached copy.
  VoiceOver reads each task as done with its date or not yet with its
  progress; nothing depends on colour alone.
- **Review mode.** `--ironroad-diaries-review` makes the store serve a fixed
  sample payload (`DiarySamples.review` in Core), so a UI test can capture the
  list, a journal and the messages without a server; the captures go to
  `design/reviews/2026-09-22-diaries/`.
- **Settings.** One line under Workouts from Health: "Also ticks the Road,
  Hills, Water and Mobility diaries."
- **Project.** New files are picked up by XcodeGen's folder globs; run
  `scripts/regenerate-project.sh` (XcodeGen 2.46.0) and commit the project.

## Testing

- Core (`Tests/IronroadCoreTests/Diary*Tests.swift`, Swift Testing): each
  requirement case with a hand-built evidence set, including completion time
  on crossing, pause-neutral streaks across a week boundary in London time,
  pace with tolerance, the Three Peaks window, Treadmill classification,
  cross-source de-duplication; the catalogue's invariants (125 tasks, unique
  ids, every tier non-empty, the product record's counts per tier); every
  matcher pinned against the captured library; copy through the registry;
  payload round trips; notice collapsing; outing validation.
- Persistence (`Tests/IronroadPersistenceTests/SQLiteDiaryStoreTests.swift`):
  materialisation from committed workouts, permanence after deletion,
  idempotent and conflicting outings, acknowledgement, claim rules and bag
  credit, migration ledger entry.
- Routes (`Tests/IronroadServerTests/DiaryRouteTests.swift`): auth per key,
  503 when off, body limits, exact keys, 404 and 409 mappings.
- Phone (`AppsTests/iOS/PhoneDiaryStoreTests.swift`,
  `HealthKitDiaryOutingClientTests.swift`): refresh order, batching and the
  ledger, scope change, error over cache; the activity-type mapping.
- UI (`Tests/iOSUITests/IronroadDiariesReviewTests.swift`): the review tour
  with screenshots.
- End to end: the QA server with `DIARIES_ENABLED`, the captured
  `full-body-a` workout committed, and `GET /diaries` showing the Barbell and
  Calisthenics ticks it earns.

## Later

`nt-diary-notices` materialises after each scored workout and pushes a tier
completion through the outbox; `sh-watch-diaries` adds a Watch glance off the
same route. When activity scoring's Health stage stores activity summaries on
the server, the judge can read those instead of `diary_outing`; the kinds map
one to one onto its `ActivityType` where they overlap.
