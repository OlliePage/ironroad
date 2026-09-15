# Prayer XP from mindful minutes: 60 full, 30 half, nothing beyond 90

Roadmap node `pr-flex-prayer` (progression, size M), the **Prayer half only**.
Flexibility's rate has never been set (decision 29 leaves it open) and is out
of scope. Depends on `pr-derived-awards` (merged). Decisions 8, 29 and 30 in
`docs/product/2026-09-06-grill-session-decisions.md` are binding. Written
2026-09-15 for a build by a smaller-model agent; every choice below is decided
here so the builder never has to choose.

## What happens today, and why it is not enough

The server already accepts a Prayer award: `DerivedAwardSources.all` lists
`healthkit.mindful-minutes` feeding `.prayer`, `POST /awards/derived` records
it as an `earned` XP event, and the projection applies the level multiplier
`P` to prayer under every version from v2 (`skillsTakingLevelMultiplier`).
Core has `CardioXP.prayerXP(mindfulMinutes:constants:)`, a flat
`min(minutes, prayerDailyMinuteCap) × prayerXPPerMinute` with the cap at 60
and the rate at 136 from v2.

Nothing on the phone reads mindful minutes from Health, so no Prayer award has
ever been submitted. Decision 8's credited-minute curve (60 at full rate, the
next 30 at half, nothing beyond 90, sleep-overlap minutes excluded) is not
implemented: the flat cap stops at 60.

## Decision

Prayer is earned on the phone from Health's **mindful sessions**
(`HKCategoryTypeIdentifier.mindfulSession`), one derived award per session,
sized so that a day's credited minutes follow decision 8's curve:

```
credited(m) = min(m, 60) + 0.5 × min(max(m − 60, 0), 30)     // m = day minutes so far
baseXP      = credited(m) × 136
sessionXP   = baseXP(dayMinutesBefore + sessionMinutes) − baseXP(dayMinutesBefore)
```

- **Per-session incremental awards**, not one award per day. Each session's
  award is the increase in the day's curve. Late-arriving sessions (Health
  syncs after the fact) get their own award; the day's total can never exceed
  75 credited minutes because the curve is applied to the running total.
- **A day is the phone's local calendar day** containing the session's end.
- **Minutes overlapping sleep are not credited.** Sleep intervals come from
  the phone's existing sleep reading. When sleep recovery is switched off in
  Settings there is no sleep data, and no exclusion is applied (Assumption A3
  in the roadmap node).
- **Awards are final.** A mindful sample later deleted from Health is not
  clawed back, exactly as cardio behaves.
- **Only sessions ending after the feature was enabled** are credited (the
  same `activationAt` gate cardio uses), so switching it on does not pay out a
  year of history at once.
- **Scoring version 5** carries the curve. v1 to v4 keep the flat 60-minute
  cap they were registered with (decision 5: a version's definition is frozen
  once it is on master). v5 is v4 with `prayerHalfRateMinutes: 30`;
  `ScoringVersion.current` becomes v5, so cardio awards stamp v5 too, with the
  same table as v4. The deploy order is the one already recorded for v4: the
  server must carry v5 before a phone submits under it.
- **The server refuses an oversized Prayer award.** Under the stamped version,
  `xp ≤ prayerXPPerMinute × (prayerDailyMinuteCap + prayerHalfRateMinutes / 2)`
  (10,200 base under v5). A single session cannot legitimately exceed a full
  day's ceiling.

## The numbers

Base XP, before `P`. The server applies `P` at the prayer level at ingest.

| Day so far | Session | Credited before → after | Award (base XP) |
|---|---|---|---|
| 0 min | 10 min | 0 → 10 | 1,360 |
| 0 min | 60 min | 0 → 60 | 8,160 |
| 0 min | 70 min | 0 → 65 | 8,840 |
| 50 min | 20 min | 50 → 65 | 2,040 |
| 60 min | 30 min | 60 → 75 | 2,040 |
| 90 min | 20 min | 75 → 75 | 0, no award submitted |
| 0 min | 20 min, 8 of them asleep | 0 → 12 | 1,632 |

Ten minutes a day is 1,360 base a day: level 83 in year one and 99 in about
3.3 years under `P` (decision 29). Decision 30's steep decay (grace 7 days,
half-life 21, floor 30 below peak) is already live and is what makes the skill
mean "I meditate", present tense; every Prayer award is an `earned` event and
so resets that grace.

## Rejected designs

- **One award per day, submitted the next morning.** Simple, but a session
  logged after the day's award is sent could never be paid, and a person who
  meditates at 23:50 waits a day to see anything.
- **Amending v4's constants instead of adding v5.** v4 has never scored an
  award in production, but it is on master and pinned by tests; decision 5
  says a registered version is frozen. v5 costs a registry entry and two
  `current` pins.
- **Server-side daily cap.** The server would have to sum a day's awards per
  local day, which it cannot know; the per-award ceiling is the honest guard
  the server can apply.
- **Reading mindful minutes on the Watch.** Health syncs to the phone; the
  phone already owns every derived award.

## Architecture

Every file below names an existing neighbour to mirror. The builder must read
the neighbour first and copy its conventions exactly.

### Core (`Sources/IronroadCore`)

`CardioXP.swift`:

- `Constants` gains `public var prayerHalfRateMinutes: Double` (default `0`),
  validated finite and `>= 0` in `validate`, listed wherever the other prayer
  constants are listed (the `init`, the equatable/hash inputs if any, and the
  fingerprint or description array around line 531 that already names
  `prayerXPPerMinute` and `prayerDailyMinuteCap`).
- `prayerXP(mindfulMinutes:constants:)` implements the curve:
  `credited = min(m, cap) + 0.5 × min(max(m − cap, 0), half)`, then
  `credited × prayerXPPerMinute`. With `half = 0` this is the old flat cap, so
  v1 to v4 are unchanged.

New `Sources/IronroadCore/PrayerCredit.swift`, pure and `Sendable`, tested in
isolation:

```swift
public enum PrayerCredit {
    public struct Session: Sendable, Equatable, Identifiable {
        public let id: String
        public let start: Date
        public let end: Date
    }
    /// Minutes of `session` not overlapping any `asleep` interval. Sleep
    /// intervals are unioned first so overlapping samples never subtract twice.
    public static func creditableMinutes(of session: Session, excludingSleep sleep: [DateInterval]) -> Double
    /// "yyyy-MM-dd" of `date` in `calendar` (the phone passes `Calendar.current`).
    public static func dayKey(for date: Date, calendar: Calendar) -> String
    /// The award for one session, given the day's credited-eligible minutes
    /// before it; never negative, exactly the curve difference.
    public static func awardXP(sessionMinutes: Double, dayMinutesBefore: Double, constants: CardioXP.Constants) throws -> Double
}
```

`ScoringVersion.swift`: add

```swift
public static let v5 = ScoringVersion(
    id: 5, lifting: v4.lifting, levelMultiplierCoefficient: v4.levelMultiplierCoefficient,
    strengthExponent: v4.strengthExponent, skillsTakingLevelMultiplier: v4.skillsTakingLevelMultiplier,
    muscleMemory: v4.muscleMemory, decay: v4.decay,
    cardio: <v4's cardio constants with prayerHalfRateMinutes: 30>
)
```

using whatever construction the file already uses for `v4` (copy it and add
the one field), register `5: v5` in `registry`, set `current` to `v5`, and
update the doc comment at the top of the file the way the v4 change did.

`DerivedAwards.swift`: `validate` gains, after the existing per-field checks
and only for `source.id == "healthkit.mindful-minutes"`: look up
`ScoringVersion.version(id: request.formulaVersion)` (the file already rejects
unknown versions with `invalidFormulaVersion`; reuse that lookup) and throw a
new `case xpAboveSourceMaximum` when
`request.xp > cardio.prayerXPPerMinute × (cardio.prayerDailyMinuteCap + cardio.prayerHalfRateMinutes / 2)`.
Add the case to whatever mapping turns validation errors into HTTP responses
(grep the router for `xpAboveMaximum` and mirror it: same status code, a
distinct error string `xp_above_source_maximum`).

### Phone (`Apps/iOS`, `Apps/Shared`)

- `Apps/iOS/HealthKitMindfulClient.swift`: `@MainActor final class
  HealthKitMindfulClient` plus `@MainActor protocol MindfulHealthReading:
  AnyObject` with `isHealthDataAvailable`, `changeHandler`,
  `requestReadAuthorization()`, `startObserving()`, `stopObserving()` and
  `changes(after anchorData: Data?, since activationAt: Date) async throws ->
  HealthKitMindfulChanges` (`added: [PrayerCredit.Session]`,
  `deletedSampleIDs: [String]`, `anchorData: Data?`). Mirror
  `HealthKitSleepClient.swift` line for line (anchored object query, observer
  query, anchor coding, `HKCategoryType(.mindfulSession)`), dropping the
  sleep-specific value mapping. Authorisation requests read access to
  `mindfulSession` only.
- `HealthKitSleepClient.swift` gains one method,
  `func asleepIntervals(overlapping interval: DateInterval) async throws -> [DateInterval]`,
  a plain (non-anchored) sample query returning the `start...end` of samples
  whose value maps to `.asleep`, using the same value mapping the file already
  has. It must not touch the anchored query or the Energy anchor.
- `Apps/iOS/PrayerAwardPersistence.swift`: mirror `CardioAwardPersistence.swift`.
  Document: `activationAt`, `enabled`, `anchorData`, `dayMinutes: [String:
  Double]` (day key → creditable minutes already counted), `creditedSessions:
  [String: String]` (session id → award id), `outbox: [CardioAwardOutboxRequest]`
  (reuse that type; it is the wire shape for every derived award), `lastAward:
  PrayerAwardRecordedSummary?` (`awardID`, `xp`, `occurredAt`, `recordedAt`,
  `duplicate`, `sessionMinutes`, `creditedMinutes`, `dayKey`). Same protected
  file storage and same validation discipline as cardio.
- `Apps/iOS/PrayerAwardStore.swift`: `@MainActor final class PrayerAwardStore:
  ObservableObject`, mirroring `CardioAwardStore.swift`'s shape (settings,
  persistence, health client, `submitAward: AwardSubmitter` reusing the cardio
  store's typealias if it is accessible, otherwise the same signature, `now`,
  operation lock, suspended flag, `enable()`/`disable()`, `refresh()`,
  outbox submission with `SkillsAPIClient.submitDerivedAward`). On each change:
  for every added session with `end > activationAt`, `end <= now`, and no entry
  in `creditedSessions`: `minutes = PrayerCredit.creditableMinutes(of:
  excludingSleep:)` where the sleep intervals are fetched from
  `HealthKitSleepClient.shared.asleepIntervals(overlapping:)` only when
  `HealthKitSleepClient.isRecoveryEnabledInPreferences` is true (else `[]`);
  `dayKey = PrayerCredit.dayKey(for: end, calendar: .current)`;
  `xp = PrayerCredit.awardXP(sessionMinutes: minutes, dayMinutesBefore:
  dayMinutes[dayKey] ?? 0, constants: ScoringVersion.current.cardio)`; then
  `dayMinutes[dayKey] += minutes` and record the session id whether or not
  `xp > 0`; when `xp > 0` build `DerivedAwardRequest(awardID: "derived-" +
  lowercase UUID, source: "healthkit.mindful-minutes", skill: .prayer, xp: xp,
  occurredAt: end, formulaVersion: ScoringVersion.current.id)`, wrap it in
  `CardioAwardOutboxRequest`, append to the outbox, save, then submit the
  outbox. Published state: `isEnabled`, `todayCreditedMinutes` (curve applied to
  today's `dayMinutes`), `lastAward`, `lastError`, `isHealthAvailable`.
- `Apps/iOS/SettingsPrayerSection.swift`: `struct SettingsPrayerSection: View`
  built like `SettingsCardioSection`: a toggle "Mindful minutes from Health"
  (`phone.settings.prayer.toggle`), a row "Today: 38 of 75 minutes credited"
  (`phone.settings.prayer.today`), a row for the last award "Prayer +1,360 base
  XP · 10 min" (`phone.settings.prayer.last`), a note row "Minutes asleep are
  not credited" shown only when sleep recovery is on, and a footer: "The first
  60 minutes a day count in full, the next 30 at half, nothing beyond 90. The
  server applies your Prayer level's multiplier."
- `Apps/iOS/SettingsScreen.swift`: add one `settingsLink` beside "Workouts from
  Health": title "Mindfulness from Health", detail "Apple Health & Prayer XP",
  icon `"sparkles"`, id `"prayer"`, opening a `PhoneSettingsPage(title:
  "Mindfulness from Health", identifier: "phone.settings.prayer.screen")` that
  hosts `SettingsPrayerSection`. Wire the store the same way the cardio store
  is created and injected (find where `CardioAwardStore` is instantiated and
  passed in, and do the same for `PrayerAwardStore`). Do not otherwise
  restructure the file.

### Server

No route changes. The validation ceiling lives in Core and the existing route
maps the new error (see the `DerivedAwards.swift` item above).

### Watch

Nothing.

## Testing

No Swift toolchain exists in the build environment, so the builder cannot
compile. Tests are still written in full, in the neighbouring file's framework
and style; Ollie runs `./scripts/test.sh` on the Mac.

- `Tests/IronroadCoreTests/PrayerCreditTests.swift` (Swift Testing): every row
  of *The numbers* pinned exactly; `creditableMinutes` with no sleep, full
  overlap, partial overlap, two overlapping sleep samples (no double
  subtraction); `dayKey` for 23:30 and 00:30 across a boundary in a fixed
  `TimeZone`; `awardXP` never negative, zero past 90.
- `CardioXPTests.swift`: `prayerXP` under v4 constants is unchanged (flat cap
  60), under v5 follows the curve at 0, 30, 60, 75, 90, 120 minutes.
- `ScoringVersionTests.swift`: v5 equals v4 except `prayerHalfRateMinutes`,
  `current == .v5`, registry contains 5; update the existing `current == .v4`
  pin. `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift`: move
  its `current` pin from `.v4` to `.v5`. Leave every test that names `.v4`
  explicitly as it is: v4 remains registered and its values are unchanged.
- `DerivedAwardsTests.swift`: a mindful award at 10,200 base under v5 passes,
  10,201 is refused with `xpAboveSourceMaximum`; an endurance award of 10,201
  is unaffected.
- `AppsTests/iOS/PrayerAwardStoreTests.swift` (mirror
  `CardioAwardStoreTests.swift`: scripted Health fake, recording submitter,
  fixed `now`): a 10-minute session pays 1,360; two sessions crossing 60 pay
  8,160 then 680; a session after 90 minutes creates no award and no outbox
  entry but is recorded as credited; sleep overlap reduces the award; with
  sleep recovery off there is no exclusion; a session ending before
  `activationAt` is ignored; re-running `refresh` never re-credits a session;
  disabling stops observing and enabling again keeps `dayMinutes`.

## Build constraints for the agent

- Read `CLAUDE.md`, `HANDOVER.md` (the top and the *Cardio from Apple Health*
  paragraph) and this spec before touching code.
- Mirror, do not invent. Where the neighbour uses `Testing`, use `Testing`;
  `CardioAwardStoreTests.swift` imports both `Testing` and `XCTest`; follow
  whichever it actually uses for its suites.
- No compiler is available. Re-read every changed file end to end for syntax,
  missing imports, access levels and `Sendable` conformance before finishing.
  Prefer small, obviously-correct code over clever code.
- Do not run any git command that writes (`add`, `commit`, `stash`,
  `checkout`, `rebase`, `push`). The integrator commits.
- Files this build owns: `CardioXP.swift`, new `PrayerCredit.swift`,
  `ScoringVersion.swift`, `DerivedAwards.swift`, the router's error mapping
  lines for derived-award validation only, new `HealthKitMindfulClient.swift`,
  `HealthKitSleepClient.swift` (one added method), new
  `PrayerAwardPersistence.swift`, new `PrayerAwardStore.swift`, new
  `SettingsPrayerSection.swift`, `SettingsScreen.swift` (the one link, the
  page and the store wiring only), and the test files named above. Nothing
  else; in particular not `SkillDecay.swift`, `Database.swift`, `Stores.swift`,
  `SQLiteSkillDecayStore.swift` or `ServerComposition.swift`, which another
  build owns concurrently. If the router needs the new error mapped, edit only
  the lines that map `DerivedAwardValidationError` cases.

## Out of scope

Flexibility (rate unset); a Watch surface; retroactive credit for sessions
before enabling; clawback on deleted samples; any change to the derived-award
route's shape or to `P`.

## Assumptions for Ollie to confirm or overturn

- **A1** Scoring version 5 rather than amending the undeployed v4.
- **A2** Per-session incremental awards rather than one award a day.
- **A3** Sleep exclusion only when sleep recovery is on; otherwise none.
- **A4** The day boundary is the phone's local calendar day.
- **A5** Deleted mindful samples are not clawed back.
- **A6** Only sessions ending after the feature is switched on are credited.
