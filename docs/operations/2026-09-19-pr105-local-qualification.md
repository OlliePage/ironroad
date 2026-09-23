# Qualifying the uncompiled merge on a Swift machine — 19 September 2026

Roadmap node `qa-pr105-qualification`. Covers the decay pause (`pr-pause`) and
Prayer XP from mindful minutes (`pr-flex-prayer`), both merged to master in
[PR #105](https://github.com/OlliePage/ironroad/pull/105) on 15 September.

## Outcome — 22 September

The qualification this runbook asked for has happened, mostly on Ollie's
laptop as a by-product of other work, and both features compile, pass their
tests and are deployed. The rest of this document is kept as the record of
what was predicted; read this section for what is true.

**The first compile failure was item 3, the one the second static pass
demoted.** As merged, `PrayerAwardStore`'s default `readSleepIntervals`
closure read `HealthKitSleepClient.isRecoveryEnabledInPreferences`, a static on
a `@MainActor` class, without `await`. Commit `6aba63bb`, a Watch inventory
change built with Xcode on the laptop, added the `await` on 16 September and
reached master the same day in PR #107. The static pass on 21 September read
master after that fix, which is why it found "both reads are awaited" and
concluded the closure would compile; it was describing the corrected code
without knowing it had been corrected. No other file from PR #105 has changed
since the merge, so nothing else failed to build.

**The native iPhone tests have run on merged source containing both
features.** The Power and workout-rewards qualification on 19 September
([record](../../design/reviews/2026-09-19-power-forge-feedback/README.md), commit
`180c015d`, Xcode 27.0, iPhone 17 Pro simulator on iOS 26.5) ran the full
iOS test target: 87 XCTest and 340 Swift Testing cases, and both simulator
Release builds passed. The 87 XCTest cases match the count in `AppsTests/iOS`
at that commit exactly, so the run covered the whole target, including the
nine `PrayerAwardStoreTests` and four `PhoneDecayPauseStoreTests` (Swift
Testing). The failures that run reported were all in the weighted-Power
geometry and stale formula expectations it was built to change, and were
corrected there; none was in the Prayer or pause stores. This is read from
the recorded summary, since the `.xcresult` bundles stay on the laptop; a
per-test listing would need `xcrun xcresulttool` there.

**The shared suite passes on current master.** On 22 September, on the Mac
mini (Command Line Tools, Apple Swift 6.2.3; no full Xcode), `./scripts/test.sh`
ran against master `335519bf` plus this document: 2,348 tests in 278 suites
passed, exit 0, the same totals the laptop recorded on 19 September. The
suites PR #105 added or extended all passed by name: Prayer credit, Skill
decay pause, SQLite decay pause store, Decay pause routes and Migration
ledger, so `v40-decay-pause` still holds its place in the migration list
(item 4). The log is kept outside the repository at
`MacOffload/Development/Scratch/ironroad/pr105-qualification-2026-09-22/swift-test.log`
on the external SSD.

**Both features are deployed.** Fly v11 runs merged revision `553cb806`,
which contains PR #105; its snapshot-backed upgrade applied `v40-decay-pause`
([release receipt](2026-09-19-power-forge-release.md)). The iPhone carries
0.1.0 (1713) from the same revision. The Watch has no code from PR #105.

**What remains is acceptance on the phone,** which only Ollie can do and
which moves `pr-pause` and `pr-flex-prayer` from `merged` to `live`: a real
mindful session should appear as a Prayer award, and Settings › Atrophy
should report the pause allowance for 2026 (28 days, less any taken). Item 7
below, the mindful-session read permission, is the one prediction that only
this check can confirm or rule out.

**Prayer accepted on the phone, 22 September.** Ollie recorded a three-minute
Breathe session on his Apple Watch (Health sample 19:05:15 to 19:08:15,
source "Ollie's Apple Watch"). By 20:17 the iPhone's Prayer page showed it as
one earned award dated 19:08: +408.37 Prayer XP, level 1 to 5. The figure is
the spec's: three credited minutes at 136 base XP is 408, and the level
multiplier P at level 1 (1 + 9 × (1/99)², about 1.0009) adds the 0.37. The
read permission worked, so item 7 did not happen. `pr-flex-prayer` moves to
`live`. `pr-pause` stays `merged` until the Settings check is reported.

The same check found two follow-ups, filed as their own work. No level-up
notification arrived for the five levels, because the server creates level-up
notices only when it finishes a Hevy workout and never for XP the phone sends
in from Apple Health. The history row also called the session "Workout XP",
with a "?" marker and "Exercise detail wasn't recorded": wording and a marker
meant for a Hevy workout whose exercises were not traced.

## Why this exists

The remote session that wrote both features has no Swift toolchain. Every line
was written by mirroring a named neighbouring file, then reviewed by reading;
none of it has ever been compiled, and none of the tests has ever been run.
That is recorded honestly in PR #105 and in both design specs. Ollie has Swift
locally, so the compile-and-report loop runs there and the fixes come back
here.

Until the runs below pass, treat the two features as written rather than
working, and do not deploy or install them.

## What to run, in order

Everything is on master; nothing is waiting on a branch.

```sh
git checkout master && git pull
./scripts/test.sh 2>&1 | tee /tmp/ironroad-pr105-swift.log
```

That is the gate for Core, persistence and the server. It is a thin
passthrough to `swift test` when full Xcode is installed. Expect the first run
to fail to **compile** rather than to fail assertions; compile errors stop the
whole suite, so fix-and-rerun is one error class at a time.

Once it is green:

```sh
scripts/regenerate-project.sh --check
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -configuration Release -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

and then the native iPhone tests on a real simulator destination, which is
what actually exercises `PrayerAwardStore`, `PhoneDecayPauseStore` and the two
new Settings pages.

## What is most likely to break, in the order I would bet on it

Each entry names the file, what I expect the compiler to say, and the fix I
would apply. Send back the real message; do not take these as diagnoses. The
order below was re-checked against the source on 21 September; the
concurrency entry that used to lead the list has moved down it, for the
reason given at item 3.

Both halves of the build enforce Swift 6 concurrency as errors rather than
warnings — `Package.swift` declares tools version 6.1 and `project.yml` sets
`SWIFT_VERSION: 6.0` for the app target — so there is no warnings-only grace
period to lean on.

1. **HealthKit call shapes in `Apps/iOS/HealthKitMindfulClient.swift` and the
   new `asleepIntervals(overlapping:)` in `HealthKitSleepClient.swift`.**
   Written by copying the sleep client's anchored-query and observer-query
   shapes, with `HKCategoryTypeIdentifier.mindfulSession` substituted. Neither
   the identifier nor `HKSampleQuery`'s initialiser labels have been checked
   against the SDK here, and there is no way to check them without one. This
   is the one place where the code leans on an API surface nothing in the
   repository already proves. Fix is mechanical once the compiler names it.

2. **SwiftUI type-checking in `SettingsPrayerSection.swift` and
   `SettingsDecayPauseSection.swift`.** Both are plain `Section` bodies copied
   from `SettingsCardioSection`, but "unable to type-check this expression in
   reasonable time" is the classic first failure in a new SwiftUI view. Fix by
   splitting the body into smaller computed views.

3. **`Apps/iOS/PrayerAwardStore.swift`, the default `readSleepIntervals`
   closure — re-checked on 21 September, and I now expect it to compile.**
   This led the list on the strength of a claim that turns out not to describe
   the code: I said a non-isolated `@Sendable` closure cannot reach
   `HealthKitSleepClient`'s main-actor statics. It cannot reach them
   *synchronously*, but the closure is `async` and both reads are awaited,
   which is a legal cross-actor hop — `Bool` and `[DateInterval]` are
   `Sendable`, and a `@MainActor final class` is implicitly `Sendable`, so
   nothing non-sendable crosses. The protocol underneath it,
   `MindfulHealthReading`, is also a field-for-field copy of the shipped
   `CardioHealthReading`, down to the class-bound `AnyObject` constraint and
   the `(() async -> Void)?` change handler. If it does fail, it will be on
   how the compiler infers the closure literal's isolation rather than on the
   awaits, and the fix is unchanged: declare the typealias `@MainActor`
   instead of `@Sendable`, or wrap the two reads in `await MainActor.run { … }`.

4. **`Tests/IronroadPersistenceTests/MigrationLedgerTests.swift`.** Pins the
   migration list; `v40-decay-pause` was appended. If another branch has since
   taken v40, this fails loudly and the migration must be renumbered, never
   reused. This is a test failure rather than a compile error, so it will only
   show up once the suite builds.

5. **`Sources/IronroadCore/Projection.swift`, `Accumulator.decayPauses`.** A
   public computed property forwarding to the file-private `Fold`. Legal as
   written, but it is the one place the pause reaches the path every account
   with real workout history decays along, so if it misbehaves the pause looks
   inert on your account while
   `ProjectionTests.decayPauseShiftsTheProjectedRows` still passes. Worth
   reading the failure carefully rather than deleting the test.

6. **`Apps/Shared/DecayPauseClient.swift`, optional fields on the wire.**
   `DecayPauseStatePayload` uses synthesised `Codable`, so a nil `active`
   encodes as an omitted key or as `null` depending on the encoder.
   `BodyMassClient` hand-writes `encode(to:)` precisely to force `null`, and
   its client checks an exact key set; the pause client deliberately does not,
   so it should tolerate either. If a route test fails on decoding, this is
   why.

7. **Mindful-session read permission — a runtime failure, not a build one.**
   `Ironroad.entitlements` carries an empty, type-unrestricted HealthKit access
   array and no `NSHealthShareUsageDescription` literal appears in
   `Info.plist`, so the authorisation request for `mindfulSession` may fail on
   the phone rather than in the compiler. Symptom: the Settings toggle refuses
   to switch on with "Apple Health mindful minutes couldn't be enabled." Check
   the Info.plist build settings before assuming the code is wrong.

## What I have since discharged by reading — 21 September

A second static pass went after the two items at the top of the list above.
Neither now looks like the failure I would lead with, so if the first run
produces a wall of compile errors rather than a handful, something is wrong
with my reading rather than with the ranking.

The HealthKit call shapes in `HealthKitMindfulClient.swift` and the new
`asleepIntervals(overlapping:)` match the API as I know it, label for label:
`HKObjectType.categoryType(forIdentifier: .mindfulSession)`,
`HKObserverQuery(sampleType:predicate:updateHandler:)`,
`HKAnchoredObjectQuery(type:predicate:anchor:limit:resultsHandler:)`,
`HKSampleQuery(sampleType:predicate:limit:sortDescriptors:resultsHandler:)`
and `HKQuery.predicateForSamples(withStart:end:options:)`. The isolation
around them is handled the way the sleep client already handles it and has
compiled: `HealthKitMindfulChanges` is declared `Sendable`, `makeSession` is
`nonisolated static`, and the observer's completion block is boxed in an
`@unchecked Sendable` wrapper. This is checked against knowledge of the SDK
rather than against the SDK itself, which is why it is still on the list at
all — but it is no longer where I would look first.

The Xcode project is not the problem either, which was worth confirming
because it would have looked like a compiler failure and been nothing of the
kind. `Ironroad.xcodeproj/project.pbxproj` is committed and does not use
synchronised folder groups, so new files have to be registered in it
explicitly; all seven are — `PrayerAwardStore`, `PrayerAwardPersistence`,
`HealthKitMindfulClient`, `SettingsPrayerSection`, `DecayPauseClient`,
`PhoneDecayPauseStore` and `SettingsDecayPauseSection` — from commit
`bdbf6aec` on 17 September, "Regenerate Ironroad.xcodeproj for the decay pause
and prayer XP files". `scripts/regenerate-project.sh --check` should pass.

What that leaves, in plain terms: I expect the shared suite to build, and I
expect the interesting failures to be assertions rather than syntax. Item 2
above, SwiftUI's type-checker giving up on one of the two new Settings
sections, is the one compile failure I would still put money on, because
nothing about it can be predicted by reading.

## What I have already checked, statically

These are the symbols the new code leans on; each was confirmed to exist with
the spelling used, so they are unlikely to be the first failure:
`ScoringVersion.supported(id:)`, `DerivedAwardReceiptPayload`'s field list,
`SkillsAPIError`'s cases, `RecoveryEnergyScopeIdentity.make(baseURL:readKey:)`,
`RecoveryEnergyPersistence.scopeToken`, `ConnectionSettings.configuration`,
`.writeConfiguration`, `.cacheBaseURL`, `ReadSnapshotCache.init(kind:rootURL:validate:)`,
`ReadRequestIdentity.current(_:version:)`, `WorkoutOutcomeHTTPTransport`, and
`IronroadStyle`'s `progress`, `cream`, `muted`, `well`, `decayText` and
`gameFont(size:)`.

Also checked and **not** a problem, despite an earlier claim of mine to the
contrary: `SkillDecay.Rules.default` carries prayer at a 14-day grace and a
56-day half-life, which looks like it contradicts decision 30. It does not.
Those defaults are version 1's shipped constants; `ScoringVersion.v2`
overrides prayer and flexibility with decision 30's 7-day grace, 21-day
half-life and 30-level floor, and v3, v4 and v5 all inherit that. Decision 30
is correctly implemented.

## What to send back

The failing output is enough; there is no need to diagnose it. Useful, in
order: the first compile error with its file and line, whether the suite then
reaches the assertions, and any test that fails on a number rather than on
syntax. A failure on a number matters more than a failure on syntax, because
it means a spec decision was implemented wrongly rather than typed wrongly.

## After it is green

Both nodes move from `merged` to `live` only after deployment and a real
session, in this order, because the server refuses an award stamped with a
scoring version it does not know:

```sh
fly deploy        # server carries v5 first
make update-phone # then the phone submits under v5
```

Then a real mindful session should appear as a Prayer award, and the Settings
toggle under Atrophy should report 28 days of pause allowance left for 2026.
