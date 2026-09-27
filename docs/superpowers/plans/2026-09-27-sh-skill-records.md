# Personal records in each skill Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Roadmap node:** `sh-skill-records` (PR #122, branch `claude/skill-records`).

**Goal:** Tapping a lifting skill opens its lifts: each lift's lifetime count (sessions, working sets, repetitions), best estimated one-rep max, lifetime volume and first-logged date, the lifts never tried, and a lift page with its milestone history; after each workout the phone prints one OSRS-style count line per lift trained and a milestone banner at the agreed round numbers. The counts reach back through the whole Hevy history, read for counting only. The Quests tab is renamed Notice Board.

**Architecture:** A resumable, counting-only importer copies pre-Ironroad Hevy workouts into three new `lift_history_*` tables that nothing in scoring, drops, decay or the projection ever reads. A pure `LiftRecords` builder in `IronroadCore` folds the scored trace (`workout_log`/`workout_exercise`/`workout_set`, deleted workouts excluded) and the history tables (deduplicated by workout ID) into per-lift records and per-workout count lines, all computed at read time, so no scoring path and no stored outcome changes. Two read routes serve the phone; every player-facing string comes from one registered Core copy table.

**Tech Stack:** Swift 6, SwiftPM, swift-testing, GRDB (SQLite), Hummingbird, ServiceLifecycle, SwiftUI (iOS and watchOS), HevyKit.

**Spec:** `docs/product/2026-09-22-collections-achievements-and-quests.md` (decisions of 22 Sep, settled 27 Sep 2026), `ironroad-app-spec.md` *Collection log* (movement table and per-entry fields), concept screens `design/concepts/records/2026-09-22-{1-skill-lifts,2-lift-record,3-workout-counts}.png` with `design/concepts/records/README.md`. Figures on the concepts are illustrative.

## Global Constraints

- **Worktree:** `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/skill-records` (call it `WT`). Start every Bash call with `cd "$WT" &&`. Never run git in another worktree.
- **Roadmap guard:** edits to work files need `sh-skill-records` actively claimed on this branch. Before the first code task run `python3 tools/roadmap/claim.py sh-skill-records "building: <task title>"` and commit the three `docs/roadmap/` files. Every push must move `docs/roadmap/tech-tree.json`; after a push run `tools/roadmap/push_roadmap_to_master.sh "<what moved>"` (if its pages step fails with `Permission denied (publickey)`, run `ROADMAP_PAGES_REMOTE=https://github.com/OlliePage/p-b34bad6f3a43.git bash tools/roadmap/publish_pages.sh`). Do not type the phrases for pushing or PR creation/merging inside a grep; the guard matches command text.
- **Git:** never force-push, never commit to master, never merge the PR, never use bare `git stash`. Commits use the configured local identity (Milo Garth); no `--author`, no `-c user.name`. End every commit message with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **Build output on the SSD:** SwiftPM `--scratch-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/skill-records-<MMDD>/spm` (a fresh path per builder session; stale incremental builds have produced false SIGSEGVs). xcodebuild `-derivedDataPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/skill-records-<MMDD>/dd -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/ironroad-spm-packages`. Below, `$SPM` and `$DD` mean those two paths.
- **Focused test command:** `./scripts/test.sh --scratch-path "$SPM" --filter <SuiteOrTestName>`. Full suite: `./scripts/test.sh --scratch-path "$SPM"`.
- **Migration numbering:** master's last migration at planning time is `v56-quiet-hours-silent-push`. The new migration is `v57-lift-history` **only if** master still ends at v56 when the task runs: check `grep -n 'registerMigration("' Sources/IronroadPersistence/Database.swift | tail -3` on `origin/master` first and take the next free number after master's highest. Append it after master's last `registerMigration`, never between existing ones, and add it to `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift`'s `expectedIdentifiers`. No `ALTER TABLE … ADD COLUMN … CHECK` (rejected by `MigrationPortabilityTests`); CHECKs go inside `CREATE TABLE`.
- **Counting only:** pre-Ironroad workouts never earn XP, never roll drops, never touch decay, never enter `workout_log`, `xp_award`, `xp_event`, `workout_set_xp`, `session_drop_roll`, `projection_run`, or any outbox. Only the two new stores (`SQLiteLiftHistoryImportStore`, `SQLiteLiftRecordsStore`) and `Database.swift` may name a `lift_history_` table.
- **Milestones (decided 27 Sep 2026):** sessions at 100, 500, then every 1,000 (1,000, 2,000, 3,000 …); repetitions at 1,000, then every 10,000 (10,000, 20,000 …). Sets are shown, never celebrated.
- **Warm-ups** count toward none of sessions, sets, repetitions, best e1RM or volume. A workout counts as a session of a lift only if it has at least one working (non-warm-up) set of it.
- **Copy:** every player-facing string these screens show comes from `LiftRecordCopy` in `IronroadCore`, registered with `DisplayCopyRegistry` under context `skillRecords`, judged at the `.record` tier. The record tier still bans the schedule words, which include `session`, `sessions`, `workout`, `workouts`, `training`, `train`, `gym`: no string in `LiftRecordCopy` may contain them (see Decision D1).
- **Notice Board:** the tab formerly titled Quests is titled "Notice Board" everywhere a player reads it (phone tab, watch screen title and hint). Code identifiers (`ShellDestination.quests`, `QuestsPayload`, `/quests`, accessibility IDs such as `phone.navigation.quests`, asset `NavQuests`) are not renamed.
- **Voice in docs and copy:** British English, full sentences, no em-dash chains.

## Decisions taken in this plan (read before building)

- **D1. "Sessions" is not a word the app may print.** `DisplayCopyPolicy.Banned.schedules` bans `session`/`sessions` even for record surfaces, and the concept screens use it. The plan keeps the rule and counts in the OSRS kill-count style instead: the lift page's first column is **TIMES** ("512 times"), the count line is "Your Bench Press count is: 512.", a session milestone reads "Your 500th Bench Press" and a rep milestone "20,000 Bench Press reps". The data model still calls the unit `sessions`. **Settled by Ollie, 27 Sep 2026:** keep this rule as written; "sessions"/"workout" stay off every record screen, and the count/milestone lines above ship unchanged.
- **D2. New routes instead of reshaping `/collection-log`.** The record said `/collection-log` would feed the records and keep its name. No client reads that route today (`grep` finds none in `Apps/`), and its semantics differ (per template, warm-ups included, tiers, no sets or reps). Reshaping it would silently change a documented payload; adding `GET /skills/{skill}/lifts` and `GET /workouts/{workoutID}/counts` leaves it untouched and free for the item log (`it-collection-log`). [ASSUMPTION] Ollie does not mind the route names; nothing player-facing depends on them.
- **D3. A lift is a movement, grouped from Hevy titles.** The spec's "about 200 canonical movements" table (decision 21) does not exist in code. This plan groups Hevy templates by stripping a trailing equipment suffix: "Bench Press (Barbell)", "Bench Press (Dumbbell)" and "Bench Press (Smith Machine)" are one lift, Bench Press, with marks BB, DB and SM, as concept 1 shows. Only a known equipment word is stripped; "Plate Squeeze (Svend Press)" stays whole. [ASSUMPTION] This title grouping is an acceptable stand-in for the curated table; Task 1 writes a review listing of the grouping over the 464-template fixture so it can be eyeballed.
- **D4. Lifts belong to the skill of their template's primary muscle group** (`MuscleGroupAttribution.skill(for:)`, the same mapping the collection log uses). Only the eleven `Skill.lifting` skills get a lifts page; endurance, conditioning, flexibility and prayer keep their current detail screen. Templates whose group maps to no skill (cardio, full body, neck, abductors, adductors, other) appear on no page and print no count line. Custom templates count like library ones. [ASSUMPTION]
- **D5. Everything about counts is computed at read time.** Count lines and milestones for a workout are "as of that workout" (all sessions ending at or before it, ties broken by workout ID). Nothing is written at scoring time, so the scoring commit, outcome snapshots (`WorkoutOutcomePayload`) and push payloads do not change. Consequence: if history arrives after a workout was scored, that workout's count line grows to include the history, which is correct.
- **D6. Which Hevy workouts the history importer copies.** Those that ended strictly before the cutoff and whose ID is not in `workout_log` for the user. The cutoff is `workout_import_state.connected_at` (the moment Ironroad started watching Hevy); when there is no import-state row, the earliest `workout_log.ended_at`; when neither exists, the importer waits. Later workouts arrive through ordinary ingest. The records query also ignores any history row whose ID is in `workout_log` (deleted or not), so a scored workout is never double-counted and a workout deleted in Ironroad does not come back through history.
- **D7. Best e1RM and volume only for loaded lifts.** Epley e1RM (`weight × (1 + reps / LiftingXP.Constants.default.epleyRepetitionDivisor)`, the collection log's formula) and volume (`weight × reps`) are computed over working sets with weight > 0 and reps > 0, and only for variants whose template `type` is `weight_reps`. For bodyweight, assisted and timed variants the logged weight is not load moved (`WorkoutExercisePayload.isWeightAndReps` explains why). A lift with sessions but no loaded best shows "Best: bodyweight". [ASSUMPTION]
- **D8. Where the count lines and banner appear.** On the Adventure Log's workout page (concept 3) and on the post-workout result screen (`PhoneWorkoutOutcomeScreen`, Hevy outcomes only), each loading `GET /workouts/{id}/counts`. The milestone banner is a card at the top of that counts panel. No push notification text changes and no new system banner is added. [ASSUMPTION] Ollie may later want the milestone in the push body; that is a separate small change to the outcome content.
- **D9. The XP ledger moves one level down on lifting skills.** Concept 1 shows the lifts list where the ledger was. On a lifting skill, the detail screen shows the hero, the lifts section, then an "XP LEDGER" row that pushes the existing full-screen `PhoneSkillXPLedgerScreen`. Non-lifting skills are unchanged. [ASSUMPTION]
- **D10. Hevy deletions or edits of pre-Ironroad workouts are not tracked.** The history is a snapshot; the importer re-reads everything only when an operator restarts it. [ASSUMPTION] Rare enough for a personal history; a later node can subscribe it to `workoutEvents`.
- **D11. Hevy paging.** `/v1/workouts` returns full workouts, newest first, ten per page (the owner's 270 workouts are 27 pages); the importer needs no per-workout fetch. [ASSUMPTION, carried from the record] the endpoint pages the whole account history; verified once live in Task 16.

## File Structure

| File | Responsibility |
|---|---|
| Create `Sources/IronroadCore/LiftMovement.swift` | Hevy title → movement name and equipment mark (D3) |
| Create `Sources/IronroadCore/LiftMilestones.swift` | Thresholds, crossings between two totals, the next threshold |
| Create `Sources/IronroadCore/LiftRecords.swift` | Pure builder: observations + templates → skill lifts payload and workout count lines |
| Create `Sources/IronroadCore/LiftRecordPayloads.swift` | Codable payloads for both routes |
| Create `Sources/IronroadCore/LiftRecordCopy.swift` | Every player-facing string of the feature |
| Modify `Sources/IronroadCore/DisplayCopyPolicy.swift` | Add `skillRecords` to `Contexts.record` with its justification |
| Modify `Sources/IronroadCore/DisplayCopyRegistry.swift` | Register `skillRecords` in `registerCoreTables()` |
| Modify `Sources/IronroadPersistence/Database.swift` | Migration `v57-lift-history` (or next free) |
| Create `Sources/IronroadServer/LiftHistoryImport.swift` | `HistoricalWorkout`, state, constants, store protocol |
| Create `Sources/IronroadServer/LiftHistoryImportService.swift` | Paging service |
| Create `Sources/IronroadPersistence/SQLiteLiftHistoryImportStore.swift` | Import state and history rows |
| Create `Sources/IronroadPersistence/SQLiteLiftRecordsStore.swift` | The union read feeding `LiftRecords` |
| Modify `Sources/IronroadServer/Stores.swift`, `ServerStores.swift`, `ServerComposition.swift`, `ServerConfiguration.swift`, `WebhookRouter.swift`, `Sources/IronroadPersistence/SQLiteStoreSet.swift`, `Sources/ironroad-server/Entrypoint.swift`, `Sources/ironroad-qa-server/Entrypoint.swift` | Wiring |
| Create `Apps/Shared/Orchestration/SkillLiftsPresentation.swift` | Testable phone presentation (filters, row text, formatting) |
| Modify `Apps/Shared/SkillsAPIClient.swift` | `skillLifts(for:)`, `workoutCounts(id:)` |
| Create `Apps/iOS/PhoneSkillLiftsSection.swift`, `Apps/iOS/PhoneLiftRecordScreen.swift`, `Apps/iOS/PhoneLiftCountsPanel.swift` | Phone views |
| Modify `Apps/iOS/PhoneSkillDetailScreen.swift`, `Apps/iOS/PhoneAdventureLogScreen.swift`, `Apps/iOS/PhoneWorkoutOutcomeScreen.swift` | Hosting the new views |
| Modify `Apps/Shared/Orchestration/ShellDestination.swift`, `Apps/watchOS/WatchQuestsScreen.swift`, `Apps/watchOS/WatchEquipmentScreens.swift`, `Apps/README.md`, `ironroad-app-spec.md` | Notice Board rename |

New Swift files under `Apps/` must be added to the Xcode project: run `scripts/regenerate-project.sh` then `scripts/regenerate-project.sh --check` after creating them.

## Review Focus

1. **The importer finishing must not stop the server.** A ServiceLifecycle service whose `run()` returns ends the whole group by default. After the history is complete the service must idle until cancelled (Task 7 pins this with a test that `run()` is still suspended after completion).
2. **A scored workout that also appears in the Hevy history is counted once.** The bootstrap workout ended before `connected_at` and is in `workout_log`; it must not be imported and, if a row slipped in, must not be read (Tasks 6 and 9 each pin it).
3. **Hevy returns 429 or 5xx halfway through the 27 pages.** The pass stops, records a failure, keeps every page already accepted, and the next pass resumes at the first unaccepted page, never page 1 (Task 7).
4. **A workout is added in Hevy while the import is paging.** Items shift one place later, so a workout can be seen twice; the upsert must make that harmless, and a changed `page_count` restarts the scan from page 1 (Tasks 6 and 7).
5. **Warm-up-only exercises and bodyweight lifts.** A workout whose only sets of a lift are warm-ups is not a session of it; an assisted pull-up's counterweight never becomes a best e1RM (Task 3).

---

### Task 0: Claim and baseline

**Files:** `docs/roadmap/tech-tree.json`, `docs/roadmap/index.html`, `docs/roadmap/tech-tree.html` (generated).

- [x] **Step 1:** `cd "$WT" && git fetch origin && git status --short && git log -1 --oneline`. Stop and report if the tree is dirty.
- [x] **Step 2:** `cd "$WT" && git merge origin/master` if master moved (roadmap conflicts: `git checkout origin/master -- docs/roadmap/tech-tree.json docs/roadmap/index.html docs/roadmap/tech-tree.html`, then re-claim). Re-check the last migration name per Global Constraints.
- [x] **Step 3:** `cd "$WT" && python3 tools/roadmap/claim.py sh-skill-records "building: skill records (plan 2026-09-27)"`, then commit the three roadmap files: `git add docs/roadmap && git commit -m "Roadmap: sh-skill-records building from the 27 Sep plan" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`.
- [x] **Step 4:** Baseline: `cd "$WT" && ./scripts/test.sh --scratch-path "$SPM" 2>&1 | tail -5`. Record the final summary line in the PR's QA notes; any failure here predates this work and is reported, not fixed.

---

### Task 1: Movement grouping from Hevy titles

**Files:**
- Create: `Sources/IronroadCore/LiftMovement.swift`
- Test: `Tests/IronroadCoreTests/LiftMovementTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public struct LiftMovement: Sendable, Equatable {
      public let name: String      // "Bench Press"
      public let key: String       // "bench press" (lowercased, whitespace-collapsed name)
      public let mark: String?     // "BB", "DB", … or nil
      public static func parse(title: String, templateType: String?) -> LiftMovement
      public static let equipmentMarks: [String: String] // lowercased suffix → mark
  }
  ```

- [x] **Step 1: Write the failing tests**

```swift
import Foundation
import Testing
@testable import IronroadCore

@Suite("Lift movement grouping")
struct LiftMovementTests {
    @Test("A known equipment suffix is stripped and becomes the mark")
    func equipmentSuffix() {
        let barbell = LiftMovement.parse(title: "Bench Press (Barbell)", templateType: "weight_reps")
        let dumbbell = LiftMovement.parse(title: "Bench Press (Dumbbell)", templateType: "weight_reps")
        let smith = LiftMovement.parse(title: "Bench Press (Smith Machine)", templateType: "weight_reps")
        #expect(barbell == LiftMovement(name: "Bench Press", key: "bench press", mark: "BB"))
        #expect(dumbbell.key == barbell.key)
        #expect(dumbbell.mark == "DB")
        #expect(smith.mark == "SM")
    }

    @Test("A parenthetical that is not equipment stays in the name")
    func nonEquipmentSuffix() {
        let svend = LiftMovement.parse(title: "Plate Squeeze (Svend Press)", templateType: "weight_reps")
        #expect(svend.name == "Plate Squeeze (Svend Press)")
        #expect(svend.mark == nil)
    }

    @Test("A bodyweight template with no suffix is marked BW; a loaded one has no mark")
    func noSuffix() {
        #expect(LiftMovement.parse(title: "Push Up", templateType: "bodyweight_reps").mark == "BW")
        #expect(LiftMovement.parse(title: "Push Up", templateType: "bodyweight_assisted_reps").mark == "BW")
        #expect(LiftMovement.parse(title: "Deadlift", templateType: "weight_reps").mark == nil)
    }

    @Test("Case and spacing differences share a key")
    func keyNormalisation() {
        let a = LiftMovement.parse(title: "Lat  Pulldown (cable)", templateType: nil)
        let b = LiftMovement.parse(title: "Lat Pulldown (Cable)", templateType: nil)
        #expect(a.key == b.key)
        #expect(a.mark == "CB")
    }

    @Test("Every fixture template parses to a non-empty name and key")
    func fixtureCoverage() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("qa/fixtures/exercise-templates.json")
        struct Template: Decodable { let title: String; let type: String? }
        let templates = try JSONDecoder().decode([Template].self, from: Data(contentsOf: url))
        #expect(templates.count >= 400)
        for template in templates {
            let movement = LiftMovement.parse(title: template.title, templateType: template.type)
            #expect(!movement.name.isEmpty, "\(template.title)")
            #expect(!movement.key.isEmpty, "\(template.title)")
        }
    }
}
```

- [x] **Step 2: Run:** `./scripts/test.sh --scratch-path "$SPM" --filter LiftMovementTests`. Expected: FAIL, `cannot find 'LiftMovement' in scope`.

- [x] **Step 3: Implement**

```swift
import Foundation

/// A lift as the player thinks of it: one movement however it was loaded.
///
/// The spec's curated movement table (decision 21) does not exist yet, so
/// the grouping is read from Hevy's own titles, which put the equipment in a
/// trailing parenthesis: "Bench Press (Barbell)". Only a known equipment word
/// is stripped, because Hevy also uses parentheses for other things
/// ("Plate Squeeze (Svend Press)"). Plan 2026-09-27, decision D3.
public struct LiftMovement: Sendable, Equatable {
    public let name: String
    public let key: String
    public let mark: String?

    public init(name: String, key: String, mark: String?) {
        self.name = name
        self.key = key
        self.mark = mark
    }

    /// Lowercased Hevy suffix → the two-letter mark shown on the lift row.
    public static let equipmentMarks: [String: String] = [
        "barbell": "BB", "dumbbell": "DB", "machine": "MC", "machine plates": "MC",
        "cable": "CB", "smith machine": "SM", "smith": "SM", "band": "BD",
        "kettlebell": "KB", "weighted": "WT", "bodyweight": "BW", "assisted": "AS",
        "suspension": "SU", "trap bar": "TB", "sandbag": "SB",
    ]

    public static func parse(title: String, templateType: String?) -> LiftMovement {
        let trimmed = collapse(title)
        if trimmed.hasSuffix(")"), let open = trimmed.lastIndex(of: "(") {
            let inner = trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)]
            let base = collapse(String(trimmed[..<open]))
            if let mark = equipmentMarks[inner.lowercased()], !base.isEmpty {
                return LiftMovement(name: base, key: base.lowercased(), mark: mark)
            }
        }
        let bodyweight = templateType?.hasPrefix("bodyweight") == true
        return LiftMovement(name: trimmed, key: trimmed.lowercased(), mark: bodyweight ? "BW" : nil)
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
```

- [x] **Step 4: Run** the filter again. Expected: PASS (5 tests).
- [x] **Step 5: Review listing for Ollie.** Write a one-off script output (not committed code) to `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/skill-records-<MMDD>/movement-groups.txt` listing each movement key with its variant titles, using `python3` over `qa/fixtures/exercise-templates.json` with the same suffix rule. Note its path and the count of movements in the PR QA notes (`QA-NOTES.md` section in the PR body). Do not commit the listing.
- [x] **Step 6: Commit:** `git add Sources/IronroadCore/LiftMovement.swift Tests/IronroadCoreTests/LiftMovementTests.swift && git commit -m "Core: group Hevy templates into lifts by equipment suffix" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Milestone thresholds

**Files:**
- Create: `Sources/IronroadCore/LiftMilestones.swift`
- Test: `Tests/IronroadCoreTests/LiftMilestonesTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public enum LiftMilestoneUnit: String, Codable, Sendable, CaseIterable { case sessions, repetitions }
  public enum LiftMilestones {
      /// Thresholds t with before < t <= after, ascending.
      public static func crossed(_ unit: LiftMilestoneUnit, from before: Int, to after: Int) -> [Int]
      /// The smallest threshold strictly greater than total.
      public static func next(_ unit: LiftMilestoneUnit, after total: Int) -> Int
  }
  ```

- [x] **Step 1: Write the failing tests**

```swift
import Testing
@testable import IronroadCore

@Suite("Lift milestones")
struct LiftMilestonesTests {
    @Test("Sessions: 100, 500, then every 1,000")
    func sessionThresholds() {
        #expect(LiftMilestones.crossed(.sessions, from: 0, to: 3_000) == [100, 500, 1_000, 2_000, 3_000])
        #expect(LiftMilestones.crossed(.sessions, from: 99, to: 100) == [100])
        #expect(LiftMilestones.crossed(.sessions, from: 100, to: 101) == [])
        #expect(LiftMilestones.crossed(.sessions, from: 999, to: 1_000) == [1_000])
        #expect(LiftMilestones.crossed(.sessions, from: 1_000, to: 1_999) == [])
    }

    @Test("Repetitions: 1,000, then every 10,000")
    func repetitionThresholds() {
        #expect(LiftMilestones.crossed(.repetitions, from: 0, to: 30_000) == [1_000, 10_000, 20_000, 30_000])
        #expect(LiftMilestones.crossed(.repetitions, from: 19_990, to: 20_036) == [20_000])
        #expect(LiftMilestones.crossed(.repetitions, from: 1_000, to: 9_999) == [])
    }

    @Test("A single workout can cross more than one threshold, and never backwards")
    func edgeCases() {
        #expect(LiftMilestones.crossed(.repetitions, from: 900, to: 10_100) == [1_000, 10_000])
        #expect(LiftMilestones.crossed(.sessions, from: 600, to: 400) == [])
    }

    @Test("Next threshold")
    func next() {
        #expect(LiftMilestones.next(.sessions, after: 0) == 100)
        #expect(LiftMilestones.next(.sessions, after: 100) == 500)
        #expect(LiftMilestones.next(.sessions, after: 512) == 1_000)
        #expect(LiftMilestones.next(.sessions, after: 1_000) == 2_000)
        #expect(LiftMilestones.next(.repetitions, after: 20_036) == 30_000)
        #expect(LiftMilestones.next(.repetitions, after: 999) == 1_000)
    }
}
```

- [x] **Step 2: Run** `--filter LiftMilestonesTests`. Expected: FAIL (undefined).
- [x] **Step 3: Implement**

```swift
/// The round numbers a lift's count is celebrated at (Ollie, 27 Sep 2026):
/// sessions at 100, 500 and every 1,000; repetitions at 1,000 and every
/// 10,000. Sets are shown but never celebrated, so they have no unit here.
public enum LiftMilestoneUnit: String, Codable, Sendable, CaseIterable {
    case sessions
    case repetitions
}

public enum LiftMilestones {
    private static func rule(_ unit: LiftMilestoneUnit) -> (early: [Int], step: Int) {
        switch unit {
        case .sessions: ([100, 500], 1_000)
        case .repetitions: ([1_000], 10_000)
        }
    }

    public static func crossed(_ unit: LiftMilestoneUnit, from before: Int, to after: Int) -> [Int] {
        guard after > before else { return [] }
        var result: [Int] = []
        var threshold = next(unit, after: before)
        while threshold <= after {
            result.append(threshold)
            threshold = next(unit, after: threshold)
        }
        return result
    }

    public static func next(_ unit: LiftMilestoneUnit, after total: Int) -> Int {
        let (early, step) = rule(unit)
        if let first = early.first(where: { $0 > total }) { return first }
        return (max(total, 0) / step + 1) * step
    }
}
```

Check `next(.sessions, after: 500)`: no early threshold above 500, so `(500/1000 + 1) * 1000 = 1000`. Correct.

- [x] **Step 4: Run.** Expected: PASS.
- [x] **Step 5: Commit** `Core: milestone thresholds for lift counts` (with co-author line).

---

### Task 3: The records builder

**Files:**
- Create: `Sources/IronroadCore/LiftRecordPayloads.swift`, `Sources/IronroadCore/LiftRecords.swift`
- Test: `Tests/IronroadCoreTests/LiftRecordsTests.swift`

**Interfaces:**
- Consumes: `LiftMovement.parse`, `LiftMilestones`, `LiftMilestoneUnit`, `Skill`, `Skill.lifting`, `LiftingXP.Constants.default.epleyRepetitionDivisor`.
- Produces (payloads, all `Codable, Sendable, Equatable`):
  ```swift
  public struct LiftObservation: Sendable, Equatable {   // one set row, scored or historical
      public let workoutID: String; public let endedAt: Date
      public let exerciseIndex: Int; public let setIndex: Int
      public let templateID: String?; public let exerciseTitle: String
      public let setType: String            // Hevy raw: "normal", "warmup", "dropset", "failure", …
      public let weightKilograms: Double?; public let repetitions: Double?
  }
  public struct LiftTemplate: Sendable, Equatable {
      public let id: String; public let title: String; public let type: String?; public let skill: Skill?
  }
  public struct LiftVariantPayload { templateID: String; title: String; mark: String?; sessions: Int }
  public struct LiftMilestonePayload { unit: LiftMilestoneUnit; threshold: Int; reachedAt: Date; workoutID: String }
  public struct LiftNextMilestonePayload { unit: LiftMilestoneUnit; threshold: Int; remaining: Int; progress: Double }
  public struct LiftRecordPayload: Identifiable { id → key
      key: String; name: String; skill: Skill; variants: [LiftVariantPayload]
      sessions: Int; workingSets: Int; repetitions: Int
      bestEstimatedOneRepMaxKilograms: Double?; lifetimeVolumeKilograms: Double
      firstLoggedAt: Date?; milestones: [LiftMilestonePayload]   // newest first
      nextMilestone: LiftNextMilestonePayload?                     // nil when sessions == 0
  }
  public enum LiftHistoryState: String, Codable, Sendable { case waiting, counting, complete, failed, disabled }
  public struct LiftHistoryStatusPayload { state: LiftHistoryState; workoutsCounted: Int; countedFrom: Date? }
  public struct SkillLiftsPayload { skill: Skill; lifts: [LiftRecordPayload]; tried: Int; total: Int; history: LiftHistoryStatusPayload }
  public struct WorkoutLiftCountLinePayload: Identifiable { id → key
      key: String; name: String; sessions: Int; repetitions: Int; milestones: [LiftMilestonePayload] }
  public struct WorkoutLiftCountsPayload { workoutID: String; lines: [WorkoutLiftCountLinePayload] }
  public enum LiftRecords {
      public static func skillLifts(skill: Skill, templates: [LiftTemplate], observations: [LiftObservation],
                                    history: LiftHistoryStatusPayload,
                                    epleyRepetitionDivisor: Double = LiftingXP.Constants.default.epleyRepetitionDivisor) -> SkillLiftsPayload
      /// nil when `workoutID` has no observations at all.
      public static func workoutCounts(workoutID: String, templates: [LiftTemplate], observations: [LiftObservation]) -> WorkoutLiftCountsPayload?
  }
  ```
  Give every payload a public memberwise `init` and plain synthesised `Codable` (they are new, so no legacy decoding is needed). Dates encode through the server's existing `APIJSONCoding` in the router, not here.

**Rules the builder implements** (each has a test below):
1. A template belongs to a lift keyed `(skill, LiftMovement.key)`; the skill is the template's `skill`. An observation whose `templateID` is nil, or not in `templates`, or whose template skill is nil or not in `Skill.lifting`, is ignored.
2. Working set = `setType != "warmup"`. Sessions = distinct workout IDs with at least one working set of the lift. Working sets = count. Repetitions = sum of `max(0, repetitions ?? 0)` over working sets, rounded down to `Int` after summing.
3. Best e1RM and volume: working sets with weight > 0 and reps > 0 whose template `type == "weight_reps"`; e1RM `weight * (1 + reps / divisor)`; non-finite values dropped.
4. First-logged = earliest `endedAt` among the lift's sessions.
5. Milestones: order the lift's sessions by `(endedAt, workoutID)`; walk them keeping cumulative sessions and repetitions; every threshold crossed by a session is stamped with that session's `endedAt` and `workoutID`. Returned newest first.
6. Next milestone: for each unit, `threshold = LiftMilestones.next(unit, after: total)`, `progress = total ÷ threshold`; show the unit with the higher progress (ties: sessions). `remaining = threshold − total`.
7. Lift list for a skill: every lift with at least one template of that skill, including never-tried ones (sessions 0, no best, no milestones, `nextMilestone` nil). Order: tried lifts by sessions descending then name; then never-tried by name. `tried` counts lifts with sessions > 0; `total` counts all. Variants ordered by sessions descending then title.
8. Workout counts: lines for the lifts (per rule 1) that have at least one working set in `workoutID`, in the order of their first exercise index in that workout. `sessions` and `repetitions` are totals over sessions ordered at or before this workout by `(endedAt, workoutID)`; `milestones` are those rule 5 stamps with this `workoutID`.

- [x] **Step 1: Write the failing tests** (`Tests/IronroadCoreTests/LiftRecordsTests.swift`)

```swift
import Foundation
import Testing
@testable import IronroadCore

private let t0 = Date(timeIntervalSince1970: 1_646_611_200) // 7 Mar 2022
private func day(_ n: Int) -> Date { t0.addingTimeInterval(Double(n) * 86_400) }

private let templates: [LiftTemplate] = [
    LiftTemplate(id: "BB", title: "Bench Press (Barbell)", type: "weight_reps", skill: .chest),
    LiftTemplate(id: "DB", title: "Bench Press (Dumbbell)", type: "weight_reps", skill: .chest),
    LiftTemplate(id: "FLY", title: "Chest Fly (Dumbbell)", type: "weight_reps", skill: .chest),
    LiftTemplate(id: "DIP", title: "Chest Dip (Assisted)", type: "bodyweight_assisted_reps", skill: .chest),
    LiftTemplate(id: "RUN", title: "Running", type: "distance_duration", skill: nil),
    LiftTemplate(id: "ROW", title: "Bent Over Row (Barbell)", type: "weight_reps", skill: .back),
]

private func set(_ workout: String, _ d: Int, _ template: String?, _ exercise: Int, _ index: Int,
                 _ type: String = "normal", kg: Double? = 100, reps: Double? = 5) -> LiftObservation {
    LiftObservation(workoutID: workout, endedAt: day(d), exerciseIndex: exercise, setIndex: index,
                    templateID: template, exerciseTitle: "x", setType: type,
                    weightKilograms: kg, repetitions: reps)
}

private let noHistory = LiftHistoryStatusPayload(state: .complete, workoutsCounted: 0, countedFrom: nil)

@Suite("Lift records")
struct LiftRecordsTests {
    @Test("Barbell and dumbbell variants are one lift; warm-ups count toward nothing")
    func groupingAndWarmups() {
        let observations = [
            set("w1", 1, "BB", 0, 0, "warmup", kg: 60, reps: 10),
            set("w1", 1, "BB", 0, 1), set("w1", 1, "BB", 0, 2),
            set("w2", 2, "DB", 0, 0, kg: 40, reps: 8),
            set("w3", 3, "DB", 0, 0, "warmup", kg: 20, reps: 12), // warm-up only: not a session
        ]
        let payload = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: observations, history: noHistory)
        let bench = payload.lifts.first { $0.key == "bench press" }
        #expect(bench?.sessions == 2)
        #expect(bench?.workingSets == 3)
        #expect(bench?.repetitions == 18)
        #expect(bench?.variants.map(\.mark) == ["BB", "DB"])
        #expect(bench?.firstLoggedAt == day(1))
        #expect(bench?.lifetimeVolumeKilograms == 100 * 5 * 2 + 40 * 8)
    }

    @Test("Best e1RM is Epley over loaded working sets only; assisted weight is never a best")
    func bestEstimate() {
        let observations = [
            set("w1", 1, "BB", 0, 0, "warmup", kg: 200, reps: 1),
            set("w1", 1, "BB", 0, 1, kg: 100, reps: 5),
            set("w1", 1, "DIP", 1, 0, kg: 30, reps: 8),
        ]
        let payload = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: observations,
                                             history: noHistory, epleyRepetitionDivisor: 30)
        let bench = payload.lifts.first { $0.key == "bench press" }
        #expect(bench?.bestEstimatedOneRepMaxKilograms == 100 * (1 + 5.0 / 30))
        let dip = payload.lifts.first { $0.key == "chest dip" }
        #expect(dip?.sessions == 1)
        #expect(dip?.bestEstimatedOneRepMaxKilograms == nil)
        #expect(dip?.lifetimeVolumeKilograms == 0)
    }

    @Test("Never-tried lifts are listed after tried ones; other skills and unmapped templates are absent")
    func neverTried() {
        let observations = [set("w1", 1, "BB", 0, 0), set("w1", 1, "RUN", 1, 0), set("w1", 1, "ROW", 2, 0)]
        let payload = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: observations, history: noHistory)
        #expect(payload.lifts.map(\.key) == ["bench press", "chest dip", "chest fly"])
        #expect(payload.tried == 1)
        #expect(payload.total == 3)
        #expect(payload.lifts[1].sessions == 0)
        #expect(payload.lifts[1].nextMilestone == nil)
    }

    @Test("Milestones are stamped with the session that crossed them, newest first")
    func milestoneHistory() {
        // 100 sessions of 10 reps each: 1,000 reps at session 100, 100 sessions at session 100.
        let observations = (1...100).map { set("w\($0)", $0, "BB", 0, 0, kg: 100, reps: 10) }
        let bench = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: observations, history: noHistory)
            .lifts.first { $0.key == "bench press" }
        #expect(bench?.milestones.map(\.threshold).sorted() == [100, 1_000])
        #expect(bench?.milestones.allSatisfy { $0.workoutID == "w100" && $0.reachedAt == day(100) } == true)
        #expect(bench?.nextMilestone?.unit == .sessions)   // 100/500 = 0.2 beats 1000/10000 = 0.1
        #expect(bench?.nextMilestone?.threshold == 500)
        #expect(bench?.nextMilestone?.remaining == 400)
    }

    @Test("Workout counts are as of that workout, in the workout's exercise order, with its milestones")
    func workoutCounts() {
        var observations = (1...99).map { set("h\($0)", $0, "BB", 0, 0, kg: 100, reps: 10) }
        observations.append(set("w100", 100, "FLY", 0, 0, kg: 20, reps: 12))
        observations.append(set("w100", 100, "BB", 1, 0, kg: 100, reps: 10))
        observations.append(set("w100", 100, "RUN", 2, 0, kg: nil, reps: nil))
        observations.append(set("w101", 101, "BB", 0, 0))   // later: must not count toward w100
        let counts = LiftRecords.workoutCounts(workoutID: "w100", templates: templates, observations: observations)
        #expect(counts?.lines.map(\.key) == ["chest fly", "bench press"])
        #expect(counts?.lines[1].sessions == 100)
        #expect(counts?.lines[1].repetitions == 1_000)
        #expect(counts?.lines[1].milestones.map(\.threshold).sorted() == [100, 1_000])
        #expect(counts?.lines[0].milestones.isEmpty == true)
        #expect(LiftRecords.workoutCounts(workoutID: "nope", templates: templates, observations: observations) == nil)
    }

    @Test("Two workouts ending at the same instant are ordered by ID")
    func tieBreak() {
        let observations = [set("b", 1, "BB", 0, 0), set("a", 1, "BB", 0, 0)]
        #expect(LiftRecords.workoutCounts(workoutID: "a", templates: templates, observations: observations)?.lines.first?.sessions == 1)
        #expect(LiftRecords.workoutCounts(workoutID: "b", templates: templates, observations: observations)?.lines.first?.sessions == 2)
    }

    @Test("Payloads round-trip through JSON")
    func codable() throws {
        let payload = LiftRecords.skillLifts(skill: .chest, templates: templates,
                                             observations: [set("w1", 1, "BB", 0, 0)], history: noHistory)
        let data = try JSONEncoder().encode(payload)
        #expect(try JSONDecoder().decode(SkillLiftsPayload.self, from: data) == payload)
    }
}
```

- [x] **Step 2: Run** `--filter LiftRecordsTests`. Expected: FAIL (undefined types).
- [x] **Step 3: Implement** `LiftRecordPayloads.swift` (the structs above with memberwise public inits) and `LiftRecords.swift`. Implementation outline (write it out fully; keep it one enum with small private helpers):
  - Build `templateByID` and, per template with a lifting skill, `LiftMovement.parse(title:templateType:)`; lift key string is `"\(skill.rawValue)|\(movement.key)"` internally, exposed `key` is `movement.key`.
  - Drop warm-ups and unmapped observations first; group by lift, then by workout ID.
  - Per lift, sort sessions by `(endedAt, workoutID)`; walk cumulative totals; call `LiftMilestones.crossed(.sessions, from: n-1, to: n)` and `.crossed(.repetitions, from: repsBefore, to: repsAfter)` per session.
  - `name`: the movement name of the lift's first variant by template ID (stable).
  - Do not sanitise counts beyond `max(0, …)`; sanitise doubles as `CollectionLog` does (non-finite best → nil; non-finite or negative volume → 0).
- [x] **Step 4: Run.** Expected: PASS (7 tests).
- [x] **Step 5: Commit** `Core: per-lift records and per-workout count lines`.

---

### Task 4: Registered copy

**Files:**
- Create: `Sources/IronroadCore/LiftRecordCopy.swift`
- Modify: `Sources/IronroadCore/DisplayCopyPolicy.swift` (`Contexts.record`, and its doc comment), `Sources/IronroadCore/DisplayCopyRegistry.swift` (`registerCoreTables()`)
- Test: `Tests/IronroadCoreTests/LiftRecordCopyTests.swift`; modify `Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift` (`requiredContexts` gains `"skillRecords"`)

**Interfaces:**
- Produces:
  ```swift
  public enum LiftRecordCopy {
      public static func countLine(name: String, count: Int) -> String          // "Your Bench Press count is: 512."
      public static func milestoneLine(name: String, _ m: LiftMilestonePayload) -> String
          // sessions: "Milestone: your 500th Bench Press!"  repetitions: "Milestone: 20,000 Bench Press reps!"
      public static func milestoneBannerTitle() -> String                        // "Milestone!"
      public static func milestoneBannerBody(name: String, _ m: LiftMilestonePayload) -> String
          // sessions: "Your 500th Bench Press."  repetitions: "Your 20,000th Bench Press rep."
      public static func milestoneListLabel(name: String, _ m: LiftMilestonePayload) -> String
          // sessions: "500th Bench Press"  repetitions: "20,000th rep"
      public static func nextMilestone(name: String, _ next: LiftNextMilestonePayload) -> String
          // sessions: "Next: your 1,000th Bench Press"  repetitions: "Next: your 30,000th rep"
      public static func remaining(_ next: LiftNextMilestonePayload) -> String   // "488 to go"
      public static let listHeading: (String) -> String   // skill name → "YOUR CHEST LIFTS"
      public static func triedSummary(tried: Int, total: Int) -> String          // "12 OF 19 TRIED"
      public static func filterAll(_ n: Int) -> String; filterLogged(_ n: Int) -> String; filterNever(_ n: Int) -> String // "ALL 19", "LOGGED 12", "NEVER 7"
      public static let timesUnit = "times"          // row caption and first column label "TIMES"
      public static let setsLabel = "SETS", repsLabel = "REPS", countHeading = "LIFETIME COUNT"
      public static let bestHeading = "BEST E1RM", bestNote = "Estimated from working sets"
      public static let volumeHeading = "LIFETIME VOLUME", volumeNote = "Weight × reps, every working set"
      public static let milestonesHeading = "MILESTONES", countsHeading = "COUNTS"
      public static let bestBodyweight = "Best: bodyweight"
      public static func best(kilograms: String) -> String                       // "best 112.5 kg" (caller formats number)
      public static func since(date: String) -> String                            // "SINCE 14 JAN 2021"
      public static let neverTried = "Not tried yet"
      public static let xpLedgerRow = "XP LEDGER"
      public static let loading = "Reading your lifts…"
      public static let unavailableTitle = "LIFTS UNAVAILABLE"
      public static let unavailableMessage = "Your lifts couldn't be loaded. Try again shortly."
      public static func historyStatus(_ status: LiftHistoryStatusPayload) -> String?
          // waiting/counting: "Still counting your older Hevy history."  failed: "Older Hevy history couldn't be read yet; counts may be low."
          // complete: nil   disabled: nil
      public static func sampleStrings() -> [String]   // every template above rendered with fixed sample values
  }
  ```
  Number formatting inside copy uses a fixed `en_GB` grouping formatter (`1,000`), never the device locale, so registered samples are stable. Ordinals: 1st, 2nd, 3rd, 4th … 11th, 12th, 13th, 21st, 100th, 1,000th (write a small `ordinal(_:)` helper and test it).

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import Testing
@testable import IronroadCore

@Suite("Lift record copy")
struct LiftRecordCopyTests {
    private func milestone(_ unit: LiftMilestoneUnit, _ threshold: Int) -> LiftMilestonePayload {
        LiftMilestonePayload(unit: unit, threshold: threshold, reachedAt: Date(timeIntervalSince1970: 0), workoutID: "w")
    }

    @Test("The count line and milestone lines read as the concept, without the banned words")
    func lines() {
        #expect(LiftRecordCopy.countLine(name: "Bench Press", count: 512) == "Your Bench Press count is: 512.")
        #expect(LiftRecordCopy.milestoneLine(name: "Bench Press", milestone(.repetitions, 20_000)) == "Milestone: 20,000 Bench Press reps!")
        #expect(LiftRecordCopy.milestoneLine(name: "Bench Press", milestone(.sessions, 500)) == "Milestone: your 500th Bench Press!")
        #expect(LiftRecordCopy.milestoneBannerBody(name: "Bench Press", milestone(.repetitions, 20_000)) == "Your 20,000th Bench Press rep.")
        #expect(LiftRecordCopy.milestoneListLabel(name: "Bench Press", milestone(.sessions, 100)) == "100th Bench Press")
    }

    @Test("Ordinals")
    func ordinals() {
        #expect([1, 2, 3, 4, 11, 12, 13, 21, 100, 1_000].map(LiftRecordCopy.ordinal)
                == ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "100th", "1,000th"])
    }

    @Test("History status explains an incomplete count and is silent once complete")
    func historyStatus() {
        #expect(LiftRecordCopy.historyStatus(.init(state: .counting, workoutsCounted: 40, countedFrom: nil)) != nil)
        #expect(LiftRecordCopy.historyStatus(.init(state: .complete, workoutsCounted: 270, countedFrom: nil)) == nil)
    }

    @Test("Every sample passes the record tier and names no session or workout")
    func policy() {
        for text in LiftRecordCopy.sampleStrings() {
            #expect(DisplayCopyPolicy.violations(in: text, context: "skillRecords").isEmpty, "\(text)")
        }
        #expect(DisplayCopyPolicy.Contexts.tier(for: "skillRecords") == .record)
    }
}
```

  And add `"skillRecords"` to `requiredContexts` in `DisplayCopyRegistryTests.everyRegisteredStringPasses`.

- [ ] **Step 2: Run** `--filter "LiftRecordCopyTests|DisplayCopyRegistryTests"`. Expected: FAIL.
- [ ] **Step 3: Implement** `LiftRecordCopy`, add `"skillRecords"` to `DisplayCopyPolicy.Contexts.record` with a doc-comment paragraph re-justifying the tier as the policy asks: the lift page, list and count lines only name what the player already did (a movement, a load, a count), never what to do next; they still may not name a frequency or a session, which is why the unit is "times". In `registerCoreTables()` add `registerLocked(context: "skillRecords") { LiftRecordCopy.sampleStrings() }`, and add `skillRecords` to that function's doc comment list.
- [ ] **Step 4: Run.** Expected: PASS. Then run `--filter DisplayCopyPolicyTests` to confirm nothing else moved.
- [ ] **Step 5: Commit** `Core: registered copy for lift records and count lines`.

---

### Task 5: Migration for the counting-only history

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift` (append after master's last migration)
- Modify: `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift`
- Test: `Tests/IronroadPersistenceTests/LiftHistoryMigrationTests.swift`

- [x] **Step 1: Write the failing test**

```swift
import Foundation
import GRDB
import Testing
@testable import IronroadPersistence

@Suite("Lift history migration")
struct LiftHistoryMigrationTests {
    @Test("The four lift history tables exist and cascade from workout to set")
    func tables() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            for table in ["lift_history_import", "lift_history_workout", "lift_history_exercise", "lift_history_set"] {
                #expect(try db.tableExists(table), "\(table)")
            }
            try db.execute(sql: "INSERT INTO lift_history_workout (user_id, workout_id, ended_at, imported_at) VALUES ('owner', 'w', 1, 2)")
            try db.execute(sql: "INSERT INTO lift_history_exercise (user_id, workout_id, exercise_index, title, template_id) VALUES ('owner', 'w', 0, 'Bench Press (Barbell)', 'BB')")
            try db.execute(sql: "INSERT INTO lift_history_set (user_id, workout_id, exercise_index, set_index, set_type, weight_kg, repetitions) VALUES ('owner', 'w', 0, 0, 'normal', 100, 5)")
            try db.execute(sql: "DELETE FROM lift_history_workout WHERE workout_id = 'w'")
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM lift_history_set") == 0)
        }
    }

    @Test("History tables reference nothing in the scoring trace")
    func noScoringForeignKeys() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.read { db in
            for table in ["lift_history_workout", "lift_history_exercise", "lift_history_set"] {
                let targets = try db.foreignKeys(on: table).map(\.destinationTable)
                #expect(targets.allSatisfy { $0.hasPrefix("lift_history_") }, "\(table) → \(targets)")
            }
        }
    }
}
```

  Also append the new identifier to `MigrationLedgerTests.expectedIdentifiers`.

- [x] **Step 2: Run** `--filter "LiftHistoryMigrationTests|MigrationLedgerTests"`. Expected: FAIL.
- [x] **Step 3: Implement** (name per Global Constraints; shown as v57):

```swift
        // `sh-skill-records` (plan 2026-09-27, D6): Hevy workouts from before
        // Ironroad, copied for counting only. Deliberately no foreign key to
        // `workout_log` or `xp_award` and no `kind` column: nothing here is an
        // award, and scoring, drops, decay and the projection never read these
        // tables (`LiftHistoryIsolationTests` enforces that). Unlike the
        // scoring trace this is a disposable snapshot, so rows cascade.
        migrator.registerMigration("v57-lift-history") { db in
            try db.execute(sql: """
                CREATE TABLE lift_history_import (
                    user_id TEXT PRIMARY KEY NOT NULL,
                    next_page INTEGER NOT NULL DEFAULT 1 CHECK (next_page >= 1),
                    page_count INTEGER CHECK (page_count IS NULL OR page_count >= 0),
                    started_at DOUBLE,
                    completed_at DOUBLE,
                    last_attempt_at DOUBLE,
                    failure_code TEXT
                )
                """)
            try db.execute(sql: """
                CREATE TABLE lift_history_workout (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    ended_at DOUBLE NOT NULL,
                    imported_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, workout_id)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE lift_history_exercise (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    exercise_index INTEGER NOT NULL CHECK (exercise_index >= 0),
                    title TEXT NOT NULL,
                    template_id TEXT,
                    PRIMARY KEY (user_id, workout_id, exercise_index),
                    FOREIGN KEY (user_id, workout_id)
                        REFERENCES lift_history_workout (user_id, workout_id) ON DELETE CASCADE
                )
                """)
            try db.execute(sql: """
                CREATE TABLE lift_history_set (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    exercise_index INTEGER NOT NULL,
                    set_index INTEGER NOT NULL CHECK (set_index >= 0),
                    set_type TEXT NOT NULL,
                    weight_kg DOUBLE,
                    repetitions DOUBLE,
                    PRIMARY KEY (user_id, workout_id, exercise_index, set_index),
                    FOREIGN KEY (user_id, workout_id, exercise_index)
                        REFERENCES lift_history_exercise (user_id, workout_id, exercise_index) ON DELETE CASCADE
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_lift_history_exercise_template
                ON lift_history_exercise (user_id, template_id)
                """)
        }
```

  The import state row carries no `workouts_counted` column; the count is `SELECT COUNT(*) FROM lift_history_workout WHERE user_id = ?`.

- [x] **Step 4: Run** the filter, then `--filter "MigrationPortabilityTests|DatabaseTests"`. Expected: PASS.
- [x] **Step 5: Commit** `Persistence: counting-only lift history tables`.

---

### Task 6: The history import store

**Files:**
- Create: `Sources/IronroadServer/LiftHistoryImport.swift`
- Create: `Sources/IronroadPersistence/SQLiteLiftHistoryImportStore.swift`
- Test: `Tests/IronroadPersistenceTests/SQLiteLiftHistoryImportStoreTests.swift`, `Tests/IronroadServerTests/HistoricalWorkoutTests.swift`

**Interfaces:**
- Produces (in `IronroadServer`, beside `WorkoutImport.swift`'s pattern):
  ```swift
  public struct HistoricalSet: Sendable, Equatable { index: Int; setType: String; weightKilograms: Double?; repetitions: Double? }
  public struct HistoricalExercise: Sendable, Equatable { index: Int; title: String; templateID: String?; sets: [HistoricalSet] }
  public struct HistoricalWorkout: Sendable, Equatable {
      public let workoutID: String; public let endedAt: Date; public let exercises: [HistoricalExercise]
      public init(workoutID: String, endedAt: Date, exercises: [HistoricalExercise]) throws  // same ID validation as DiscoveredWorkout
      public init(_ workout: HevyWorkout) throws   // throws WorkoutImportError.invalidWorkout without id or end time
  }
  public struct LiftHistoryImportState: Sendable, Equatable {
      nextPage: Int; pageCount: Int?; startedAt: Date?; completedAt: Date?; lastAttemptAt: Date?; failureCode: String?; workoutsCounted: Int
  }
  public enum LiftHistoryImportError: Error, Sendable, Equatable { case stalePage }
  public protocol LiftHistoryImportStore: Sendable {
      func state(for user: UserID) async throws -> LiftHistoryImportState   // a fresh default row if none
      func cutoff(for user: UserID) async throws -> Date?                   // D6
      /// Upserts every workout in `workouts` that ended before `cutoff` and is not in workout_log,
      /// then sets next_page = page + 1 and page_count = pageCount, in one transaction.
      /// Throws `stalePage` unless `page == state.nextPage`.
      func acceptPage(_ workouts: [HistoricalWorkout], page: Int, pageCount: Int, cutoff: Date,
                      at date: Date, for user: UserID) async throws -> LiftHistoryImportState
      func complete(at date: Date, for user: UserID) async throws
      func restartScan(for user: UserID) async throws        // next_page = 1, page_count = NULL, keeps rows
      func recordFailure(_ code: String, at date: Date, for user: UserID) async throws
  }
  ```
  `HistoricalWorkout.init(_ HevyWorkout)`: exercise index is `Int(exercise.index ?? position)`, set index `Int(set.index ?? position)`, set type `set.type?.rawValue ?? "normal"`, title `exercise.title ?? exercise.exerciseTemplateID ?? "Exercise"`.

- [x] **Step 1: Write the failing tests.** Persistence tests (reuse the `seedWorkout` helper shape from `SQLiteCollectionLogStoreTests.swift`, copied into this file as a `private func`):
  1. `acceptsOnlyWorkoutsBeforeTheCutoff`: cutoff day 10; page with workouts ending day 5 and day 12 → one `lift_history_workout` row (day 5); state `nextPage == 2`, `pageCount == 27`, `workoutsCounted == 1`.
  2. `skipsWorkoutsAlreadyScored`: seed a scored workout `boot` in `workout_log` ending day 9; a page containing `boot` → no history row for `boot`.
  3. `acceptingTheSameWorkoutTwiceIsHarmless`: accept page 1 containing `w1` (2 sets), `restartScan`, accept page 1 again with `w1` now carrying 3 sets → exactly one workout row and 3 set rows.
  4. `refusesAStalePage`: state at next page 1; `acceptPage(page: 2 …)` throws `LiftHistoryImportError.stalePage` and writes nothing.
  5. `cutoffPrefersTheImportConnection`: with a `workout_import_state` row (`connected_at` day 20) and a scored workout ending day 3 → cutoff day 20; without the import row → day 3; with neither → nil.
  6. `complete` sets `completedAt`; `recordFailure` sets `failureCode` and `lastAttemptAt` without moving `nextPage`; a later `acceptPage` clears `failureCode`.
  7. `usersAreSeparate`: rows for `.owner` never appear in `state(for: UserID("other"))`.

  Server test (`HistoricalWorkoutTests`): decode an inline JSON literal in the style `Tests/HevyKitTests/HevyDecodingTests.swift` uses (one workout, two exercises, one `"type": "warmup"` set, one `"type": "normal"` set with `weight_kg` and `reps`) into `HevyWorkout`, build `HistoricalWorkout`, assert exercise count, that the warm-up set keeps `setType == "warmup"`, and that the same literal without `end_time` throws `WorkoutImportError.invalidWorkout`. `qa/fixtures/full-body-a.json` is a real-shaped workout to copy field names from.

- [x] **Step 2: Run** `--filter "SQLiteLiftHistoryImportStoreTests|HistoricalWorkoutTests"`. Expected: FAIL.
- [x] **Step 3: Implement.** `SQLiteLiftHistoryImportStore(database: IronroadDatabase, now: @Sendable () -> Date = Date.init)`. `acceptPage` in one `database.writer.write`: insert the import row if missing (`INSERT OR IGNORE`, `started_at = date`); read `next_page`, compare; for each eligible workout `DELETE FROM lift_history_workout WHERE user_id = ? AND workout_id = ?` (cascade clears children) then insert workout, exercises, sets; update `next_page`, `page_count`, `last_attempt_at`, `failure_code = NULL`. Eligibility SQL: `NOT EXISTS (SELECT 1 FROM workout_log WHERE user_id = ? AND workout_id = ?)` and `endedAt < cutoff`.
- [x] **Step 4: Run.** Expected: PASS.
- [x] **Step 5: Commit** `Persistence: resumable, idempotent store for counting-only Hevy history`.

---

### Task 7: The paging service

**Files:**
- Create: `Sources/IronroadServer/LiftHistoryImportService.swift`
- Test: `Tests/IronroadServerTests/LiftHistoryImportServiceTests.swift`

**Interfaces:**
- Consumes: `LiftHistoryImportStore`, `HistoricalWorkout`, `WorkoutImportService.FetchPage` (`@Sendable (Int, Int) async throws -> HevyPage<HevyWorkout>`).
- Produces:
  ```swift
  public struct LiftHistoryImportConstants: Sendable, Equatable {
      public let pageSize: Int              // 10 (the API maximum)
      public let pagePause: Duration        // .seconds(2) between pages: 27 pages ≈ 1 minute
      public let retryInterval: Duration    // .seconds(15 * 60) after a failure or while waiting for a cutoff
      public let idleInterval: Duration     // .seconds(24 * 60 * 60) once complete
      public let maximumPagesPerPass: Int   // 60
      public static let `default`: Self
  }
  public actor LiftHistoryImportService: Service {
      public init(store: any LiftHistoryImportStore, user: UserID, fetchPage: @escaping WorkoutImportService.FetchPage,
                  constants: LiftHistoryImportConstants = .default, now: @escaping @Sendable () -> Date = Date.init,
                  logger: Logger = Logger(label: "ironroad.lift-history"))
      init(…, sleep: @escaping @Sendable (Duration) async throws -> Void)   // internal, for tests
      public func runOnce() async throws -> LiftHistoryImportState
      public func run() async throws
  }
  ```

**Pass algorithm (`runOnce`)**
1. `state = store.state(for:)`. If `completedAt != nil` return it.
2. `cutoff = store.cutoff(for:)`; if nil return state (waiting).
3. Loop at most `maximumPagesPerPass` times: `p = state.nextPage`; `page = fetchPage(p, pageSize)`.
   - Validate as `WorkoutImportService.page` does (`page.page == p`, `items.count <= pageSize`, non-empty only if `p <= pageCount`); otherwise throw `WorkoutImportError.invalidSourcePage`.
   - If `state.pageCount != nil && page.pageCount != state.pageCount`: `restartScan`, reload state, continue (the account gained or lost a workout mid-scan; upserts make re-reading harmless).
   - If `page.items.isEmpty` (past the end, including an empty account): `complete`, return.
   - Convert items with `HistoricalWorkout.init(_:)`; `acceptPage(…)`.
   - If `p >= page.pageCount`: `complete`, return.
   - `sleep(pagePause)`.
4. Any thrown error except `CancellationError`: `recordFailure(code)` with `"rate_limited"` for `HevyError.rateLimited`, `"unauthorised"` for `.unauthorised`, `"invalid_source_response"` for decoding/invalid page, else `"source_unavailable"`; rethrow. `HevyClient` has already retried a 429 up to three attempts honouring `Retry-After`.

**`run()`**: loop until cancelled: `runOnce()` (catch and log non-cancellation errors), then sleep `idleInterval` if complete, else `retryInterval`, else `pagePause` if the pass stopped only because it hit `maximumPagesPerPass`. It must never return while not cancelled (Review Focus 1). Wrap with `cancelWhenGracefulShutdown` like `WorkoutImportService.run()`.

- [ ] **Step 1: Write the failing tests** with an in-memory fake store (a small actor implementing `LiftHistoryImportStore` over dictionaries) and a scripted `fetchPage` closure returning `HevyPage(page:pageCount:items:)` built from `HevyWorkout` values decoded from JSON literals (`{"id":"w1","title":"Push","start_time":"2022-03-07T18:00:00Z","end_time":"2022-03-07T19:00:00Z","exercises":[…]}`), and `sleep: { _ in }`:
  1. `importsEveryPageThenCompletes`: 3 pages → store saw pages 1, 2, 3 in order; state complete.
  2. `resumesAfterARateLimit`: page 2 throws `HevyError.rateLimited(retryAfter: 30)` → `runOnce` throws, `failureCode == "rate_limited"`, `nextPage == 2`; second `runOnce` fetches 2 then 3 and completes; page 1 was fetched exactly once overall.
  3. `restartsWhenThePageCountChanges`: page 1 says pageCount 3; page 2 says 4 → store restart called, next fetch is page 1.
  4. `waitsForACutoff`: cutoff nil → no fetch at all.
  5. `completeIsANoOp`: completed state → no fetch.
  6. `emptyAccountCompletes`: page 1 `pageCount 0`, no items → complete.
  7. `runStaysAliveAfterCompletion`: start `run()` in a task with a `sleep` that records calls and suspends on the second call (use an `AsyncStream` continuation); assert the task has not finished after completion and that cancelling it ends it.
- [ ] **Step 2: Run** `--filter LiftHistoryImportServiceTests`. Expected: FAIL.
- [ ] **Step 3: Implement** the actor as specified (keep the owned-pass coalescing from `WorkoutImportService` only if a manual trigger is added; this plan adds none, so a plain actor method suffices).
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `Server: paging service that counts pre-Ironroad Hevy history`.

---

### Task 8: Proof that history never touches scoring

**Files:**
- Test: `Tests/IronroadPersistenceTests/LiftHistoryIsolationTests.swift`

- [ ] **Step 1: Write the tests**
  1. `onlyTheLiftStoresNameTheHistoryTables`: walk every `.swift` file under `Sources/` (path from `#filePath`, as `LiftMovementTests.fixtureCoverage` does) and assert the string `lift_history_` appears only in `Sources/IronroadPersistence/Database.swift`, `SQLiteLiftHistoryImportStore.swift` and `SQLiteLiftRecordsStore.swift`.
  2. `acceptingHistoryWritesNothingElse`: in an in-memory database seed one scored workout (the `seedWorkout` helper), snapshot `SELECT COUNT(*)` of every table in `sqlite_master` whose name does not start with `lift_history_` or `grdb_`, accept a 3-workout history page through `SQLiteLiftHistoryImportStore`, and assert every one of those counts is unchanged.
  3. `projectionReplayIgnoresHistory`: with history rows present, call `SQLiteProjectionStore.replay(fromDate: nil, reason: .devReplay, now:, for: .owner)` (`Sources/IronroadPersistence/SQLiteProjectionStore.swift:46`; copy the store's construction from `Tests/IronroadPersistenceTests/SQLiteProjectionStoreTests.swift`, and check the `ProjectionReason` case name there) and assert `xp_event` totals per skill equal the totals from the same replay on a database without history rows.
- [ ] **Step 2: Run** `--filter LiftHistoryIsolationTests`. Expected: PASS. These are guard tests over code already written in Tasks 5–6, so they pass on arrival; to prove each can fail, temporarily add `-- lift_history_workout` as a comment in `Sources/IronroadPersistence/SQLiteCollectionLogStore.swift`, see test 1 fail, and revert. If test 2 or 3 fails, the isolation is broken: stop and report rather than loosening the test.
- [ ] **Step 3: Commit** `Tests: counting-only history never reaches scoring, drops or decay`.

---

### Task 9: The records read store

**Files:**
- Create: `Sources/IronroadPersistence/SQLiteLiftRecordsStore.swift`
- Modify: `Sources/IronroadServer/Stores.swift` (protocol)
- Test: `Tests/IronroadPersistenceTests/SQLiteLiftRecordsStoreTests.swift`

**Interfaces:**
- Produces (protocol in `Stores.swift`, next to `CollectionLogStore`):
  ```swift
  public protocol LiftRecordsStore: Sendable {
      func skillLifts(_ skill: Skill, historyEnabled: Bool, for user: UserID) async throws -> SkillLiftsPayload
      /// nil when the workout is unknown or deleted.
      func workoutCounts(workoutID: String, for user: UserID) async throws -> WorkoutLiftCountsPayload?
  }
  ```
- `SQLiteLiftRecordsStore(database:, liftingConstants: LiftingXP.Constants = .default)`.

**Read (one `database.writer.read`):**
- Templates: `SELECT id, title, type, primary_muscle_group FROM exercise_template` → `LiftTemplate(skill: MuscleGroupAttribution.skill(for: HevyMuscleGroup(rawValue:)))`, as `SQLiteCollectionLogStore.readLibrary` does.
- Observations:
  ```sql
  SELECT e.workout_id, l.ended_at, e.exercise_index, e.title, e.template_id,
         s.set_index, s.set_type, s.weight_kg, s.repetitions
  FROM workout_exercise e
  JOIN workout_log l ON l.workout_id = e.workout_id AND l.user_id = e.user_id AND l.deleted_at IS NULL
  JOIN workout_set s ON s.workout_id = e.workout_id AND s.exercise_index = e.exercise_index AND s.user_id = e.user_id
  WHERE e.user_id = ? AND e.template_id IS NOT NULL
  UNION ALL
  SELECT e.workout_id, w.ended_at, e.exercise_index, e.title, e.template_id,
         s.set_index, s.set_type, s.weight_kg, s.repetitions
  FROM lift_history_workout w
  JOIN lift_history_exercise e ON e.user_id = w.user_id AND e.workout_id = w.workout_id
  JOIN lift_history_set s ON s.user_id = e.user_id AND s.workout_id = e.workout_id AND s.exercise_index = e.exercise_index
  WHERE w.user_id = ? AND e.template_id IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM workout_log l WHERE l.user_id = w.user_id AND l.workout_id = w.workout_id)
  ```
  The history half is skipped entirely when `historyEnabled` is false.
- History status: `disabled` when not enabled; `complete` when `lift_history_import.completed_at` is set; `failed` when `failure_code` is set; `counting` when a row exists; `waiting` otherwise. `workoutsCounted` = history workout count; `countedFrom` = earliest history `ended_at`.
- `workoutCounts`: return nil unless `workout_log` has the ID with `deleted_at IS NULL`; always include history (counts are part of the record once imported), then `LiftRecords.workoutCounts`.

- [ ] **Step 1: Write the failing tests:**
  1. `scoredAndHistoricalWorkoutsAddUp`: library with Bench Press (Barbell) chest; 2 history workouts and 1 scored → bench sessions 3; `history.state == .counting` until `complete` is called on the import store, then `.complete`, `workoutsCounted == 2`.
  2. `aScoredWorkoutInHistoryCountsOnce`: insert the same ID into both (write the history row directly with SQL, bypassing the store's guard) → sessions 1.
  3. `deletedWorkoutsDoNotCount`: set `workout_log.deleted_at` on a scored workout, and also have a history row with that ID → sessions 0 for it; `workoutCounts` for it returns nil.
  4. `historyDisabledReadsOnlyTheScoredTrace`: `historyEnabled: false` → only scored sessions, state `.disabled`.
  5. `workoutCountsIncludeEarlierHistory`: 99 history bench workouts of 10 reps, then a scored one → its line reads sessions 100, reps 1,000, milestones [100 sessions, 1,000 reps].
  6. `usersAreSeparate`.
- [ ] **Step 2: Run** `--filter SQLiteLiftRecordsStoreTests`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** that filter and `LiftHistoryIsolationTests`. Expected: PASS.
- [ ] **Step 5: Commit** `Persistence: lift records over the scored trace and counted history`.

---

### Task 10: Routes, configuration and composition

**Files:**
- Modify: `Sources/IronroadServer/WebhookRouter.swift` (parameter `liftRecords: (any LiftRecordsStore)? = nil`, `liftHistoryEnabled: Bool = false`; two routes)
- Modify: `Sources/IronroadServer/ServerConfiguration.swift` (`liftHistoryImportEnabled: Bool`, env `IRONROAD_LIFT_HISTORY_IMPORT`)
- Modify: `Sources/IronroadServer/ServerStores.swift` (`liftRecords`, `liftHistoryImport` optional stores), `Sources/IronroadPersistence/SQLiteStoreSet.swift` (construct both), `Sources/IronroadServer/ServerComposition.swift` (service + router args)
- Test: `Tests/IronroadServerTests/LiftRecordsRouteTests.swift`, additions to the existing configuration tests (`grep -ln "IRONROAD_IMPORT_INTERVAL_SECONDS" Tests/IronroadServerTests`), `Tests/IronroadPersistenceTests/SQLiteStoreSetTests.swift`

**Routes** (copy the shape of `/collection-log`: read-key auth, 503 without a store, JSON via `writeJSONEncodable`, errors logged and answered 503):
- `GET /skills/:skill/lifts`: 404 for an unknown skill or a non-lifting skill (`Skill.lifting.contains`); 200 with `SkillLiftsPayload`.
- `GET /workouts/:workoutID/counts`: 400 for an empty or over-long ID (`workoutHistoryConstants.maximumWorkoutIDLength`, as `/workouts/:workoutID` does); 404 when the store returns nil; 200 with `WorkoutLiftCountsPayload`.

**Configuration:** `IRONROAD_LIFT_HISTORY_IMPORT` accepts `1`/`true` (on) and `0`/`false` (off); unset means **on** (Ollie's 27 Sep decision: full history, no setting); any other value throws `ConfigurationError.invalid`. The service is built only when the flag is on, the store exists and `fetchWorkouts` is non-nil; its `user` comes from `currentUser.user(origin: .backgroundService)`. Append it to `services` after `workoutImport`. The router's `liftHistoryEnabled` is the same flag, so a disabled import also hides any rows left from an earlier run.

- [ ] **Step 1: Write the failing tests:** route tests with a fake `LiftRecordsStore` (as `CollectionLogRouteTests` does): 401 without the read key; 503 without a store; 404 for `endurance` and for `nonsense`; 200 decodes `SkillLiftsPayload` for `chest`; counts 404 when the fake returns nil, 200 otherwise; configuration: unset → true, `0` → false, `maybe` → throws; store set exposes `liftRecords is SQLiteLiftRecordsStore`.
- [ ] **Step 2: Run** `--filter "LiftRecordsRouteTests|SQLiteStoreSetTests|ServerConfiguration"`. Expected: FAIL.
- [ ] **Step 3: Implement** and wire. Both entrypoints already pass `fetchWorkouts`; the QA server's comes from its fixture stash, so the QA rig counts its stash history without touching Hevy.
- [ ] **Step 4: Run** the filters, then the full suite `./scripts/test.sh --scratch-path "$SPM" 2>&1 | tail -5`. Expected: all pass.
- [ ] **Step 5: Commit** `Server: lift records routes and the history importer wired in`. Then the milestone push (see Global Constraints: re-claim with a progress note, commit roadmap files, push, `push_roadmap_to_master.sh`).

---

### Task 11: Phone client and presentation

**Files:**
- Modify: `Apps/Shared/SkillsAPIClient.swift` (`func skillLifts(for skill: Skill) async throws -> SkillLiftsPayload`, path `["skills", skill.rawValue, "lifts"]`; `func workoutCounts(id: String) async throws -> WorkoutLiftCountsPayload`, path `workouts/<id>/counts`, both through the existing `get`/`send` helpers so dates decode with `APIJSONCoding`)
- Create: `Apps/Shared/Orchestration/SkillLiftsPresentation.swift`
- Test: `Tests/IronroadAppOrchestrationTests/SkillLiftsPresentationTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public enum SkillLiftsFilter: CaseIterable, Sendable { case all, logged, never }
  public struct SkillLiftRow: Identifiable, Equatable, Sendable {
      public let id: String            // lift key
      public let name: String
      public let marks: [String]       // variant marks, de-duplicated, in variant order, nil marks skipped
      public let bestText: String?     // "best 112.5 kg" | "Best: bodyweight" | nil when never tried
      public let countText: String     // "512" | "0"
      public let countCaption: String  // LiftRecordCopy.timesUnit
      public let pictureTemplateIDs: [String] // variant template IDs, most-logged first
      public let isTried: Bool
  }
  public enum SkillLiftsPresentation {
      public static func rows(_ payload: SkillLiftsPayload, filter: SkillLiftsFilter) -> [SkillLiftRow]
      public static func filterLabel(_ filter: SkillLiftsFilter, payload: SkillLiftsPayload) -> String // "ALL 19"
      public static func kilograms(_ value: Double) -> String   // "112.5 kg", "100 kg" (en_GB, at most one decimal)
      public static func volume(_ kilograms: Double) -> String  // < 1,000 kg: "850 kg"; < 100 t: "12.5 t"; else "1,479 t"
      public static func count(_ value: Int) -> String          // "20,036"
      public static func date(_ value: Date) -> String          // "14 Jan 2021", en_GB, Europe/London
  }
  ```

- [ ] **Step 1: Write the failing tests** covering: filter counts and row order match the payload order; a never-tried row has `bestText == nil`, `countText == "0"`; `marks` de-duplicate `["BB","BB","DB"]` to `["BB","DB"]`; `kilograms(112.5) == "112.5 kg"`, `kilograms(100) == "100 kg"`; `volume(850) == "850 kg"`, `volume(12_500) == "12.5 t"`, `volume(1_479_000) == "1,479 t"`; `count(20_036) == "20,036"`; `date` of 14 Jan 2021 12:00 UTC is `"14 Jan 2021"`.
- [ ] **Step 2: Run** `--filter SkillLiftsPresentationTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** Also add the two client methods (no SwiftPM test target covers `SkillsAPIClient`; the iOS compile gate in Task 15 does).
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `Phone: lift records client and presentation`.

---

### Task 12: Lifts on the skill screen, replacing the empty state

**Files:**
- Create: `Apps/iOS/PhoneSkillLiftsSection.swift`
- Modify: `Apps/iOS/PhoneSkillDetailScreen.swift` (body at lines 38–72; `PhoneSkillXPLedgerScreen` stays as is)

**Behaviour (concept `design/concepts/records/2026-09-22-1-skill-lifts.png`):**
- For `Skill.lifting` skills, `PhoneSkillDetailScreen.body` shows: `hero`, then `PhoneSkillLiftsSection`, then a row labelled `LiftRecordCopy.xpLedgerRow` that pushes `PhoneSkillXPLedgerScreen(snapshot:settings:viewModel:)` with `.phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)`, then `activeEffects` when present. Other skills keep today's layout exactly.
- `PhoneSkillLiftsSection` owns a `@StateObject` view model mirroring `PhoneSkillLedgerViewModel` (generation counter, configuration-version reset, `refresh()` calling `SkillsAPIClient.skillLifts(for:)`), refreshed on `.task(id: settings.configurationVersion)`, on `xpFinalizationRevision` change and from the screen's `.refreshable`.
- Header: `LiftRecordCopy.listHeading(skill.displayName)` left, `triedSummary` right; three filter buttons (`filterLabel`); rows from `SkillLiftsPresentation.rows`. Row: picture (first `ExercisePicture.assetName(templateID:)` hit among `pictureTemplateIDs`, else the dashed empty frame from the concept), name, mark chips, `bestText`, count and caption right-aligned. Never-tried rows dimmed (opacity 0.45). Each tried row is a `NavigationLink` to `PhoneLiftRecordScreen` (Task 13); never-tried rows are not tappable.
- States: loading → `LiftRecordCopy.loading`; error with no payload → `unavailableTitle`/`unavailableMessage` with retry (this replaces the "HISTORY UNAVAILABLE" panel the player saw on lifting skills); `historyStatus` line under the header when non-nil.
- Accessibility identifiers: `phone.skill.<skill>.lifts`, `phone.skill.<skill>.lift.<key with spaces as ->`, `phone.skill.<skill>.lifts.filter.<all|logged|never>`, `phone.skill.<skill>.xp-ledger`.
- Use the existing surfaces (`stoneSurface`, `skillTileSurface`, `IronroadStyle.gameFont`, `IronroadStyle.figure/header/muted`) so it matches the visual standard; read `docs/art/visual-standard.md` first.

- [ ] **Step 1:** Create the section, edit the screen, `scripts/regenerate-project.sh` and `scripts/regenerate-project.sh --check`.
- [ ] **Step 2: Compile gate:** `xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO -derivedDataPath "$DD" -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/ironroad-spm-packages build 2>&1 | grep -E "error:|BUILD" | tail -20`. Expected: `** BUILD SUCCEEDED **`.
- [ ] **Step 3: Commit** `Phone: a skill's lifts replace the empty history panel`.

---

### Task 13: One lift's record page

**Files:**
- Create: `Apps/iOS/PhoneLiftRecordScreen.swift`

**Behaviour (concept `…-2-lift-record.png`):** takes a `LiftRecordPayload` and the `Skill` (no fetch of its own; the list payload carries everything). Sections: hero (picture, `name.uppercased()`, `"\(skill.displayName.uppercased()) · " + LiftRecordCopy.since(date:)` using `SkillLiftsPresentation.date(firstLoggedAt)`); lifetime count card with three columns (sessions labelled `TIMES`, `SETS`, `REPS`, numbers via `SkillLiftsPresentation.count`), then `nextMilestone` text, `remaining` and a progress bar at `progress`; two tiles (`bestHeading` with `kilograms(best)` or `bestBodyweight`, `bestNote`; `volumeHeading` with `volume(...)`, `volumeNote`); `milestonesHeading` list of `milestoneListLabel` with `date(reachedAt)`, newest first, omitted when empty. Navigation title is the lift name. Identifier `phone.lift.<key>.record`. No "NEW" tag (the concept's tag has no agreed rule; omitted).

- [ ] **Step 1:** Implement, regenerate the project, `--check`.
- [ ] **Step 2:** iOS compile gate as in Task 12. Expected: BUILD SUCCEEDED.
- [ ] **Step 3: Commit** `Phone: a lift's record page with counts, best, volume and milestones`.

---

### Task 14: Count lines and the milestone banner after a workout

**Files:**
- Create: `Apps/iOS/PhoneLiftCountsPanel.swift`
- Modify: `Apps/iOS/PhoneAdventureLogScreen.swift` (`PhoneWorkoutDetailScreen.detailContent`, after the XP panel, before EXERCISES)
- Modify: `Apps/iOS/PhoneWorkoutOutcomeScreen.swift` (`canonical(_:)`, after `outcomeTotals` once `displayedPhase >= 1`, only when `outcome.source == .hevy` and `outcome.workoutID != nil`)

**Behaviour (concept `…-3-workout-counts.png`):** `PhoneLiftCountsPanel(workoutID:settings:)` loads `workoutCounts(id:)` with its own small view model (same generation pattern). Hidden entirely while loading, on error, on 404 and when `lines` is empty, so a Health award or an old workout shows nothing new. Otherwise: if any line has milestones, a banner card first: `milestoneBannerTitle()` and `milestoneBannerBody(name:_:)` for the largest milestone (repetitions before sessions at equal rank; one banner, the rest appear as lines), with the lift's picture; then a `LiftRecordCopy.countsHeading` title and a dark panel of `countLine` per line (count in the concept's red), followed by `milestoneLine` for every milestone (gold). Identifiers `phone.workout.counts`, `phone.workout.counts.banner`.

- [ ] **Step 1:** Implement the panel and both insertions; regenerate the project and `--check`.
- [ ] **Step 2:** iOS compile gate. Expected: BUILD SUCCEEDED.
- [ ] **Step 3: Commit** `Phone: kill-count style lines and milestone banner after a workout`.

---

### Task 15: Rename the Quests tab to Notice Board

**Files:**
- Modify: `Apps/Shared/Orchestration/ShellDestination.swift` (`title` for `.quests` → `"Notice Board"`; `compactTitle` for `.quests` → `"NOTICE BOARD"`)
- Modify: `Apps/watchOS/WatchQuestsScreen.swift:8` (`WatchMasterScreen(title: "Notice Board")`), `Apps/watchOS/WatchEquipmentScreens.swift:144` (hint `"Open Notice Board"`) and the comments on lines 134 and 272 there
- Modify: `Apps/README.md:22`, `ironroad-app-spec.md` (any "Quests tab" wording: add "(renamed Notice Board, 27 Sep 2026)" beside it), `Tests/iOSUITests/IronroadUISmokeTests.swift:164` and `IronroadNativeReviewTests.swift:94` comments
- Modify: `Apps/Shared/Orchestration/FightCopy.swift` or the Orchestration module's existing registration site (find it with `grep -rn "DisplayCopyRegistry.register" Apps/Shared/Orchestration`) to register `ShellDestination.allCases.map(\.title) + map(\.compactTitle)` under context `shellDestinations`
- Test: `Tests/IronroadAppOrchestrationTests/ShellDestinationTests.swift`

- [ ] **Step 1: Write the failing tests:** `#expect(ShellDestination.quests.title == "Notice Board")`, `#expect(ShellDestination.quests.compactTitle == "NOTICE BOARD")`, `#expect(ShellDestination.quests.accessibilityIDComponent == "quests")` (identifiers unchanged), and that every registered `shellDestinations` string passes `DisplayCopyPolicy.violations(in:)`.
- [ ] **Step 2: Run** `--filter ShellDestinationTests`. Expected: FAIL on the title.
- [ ] **Step 3: Implement.** Then `grep -rn '"Quests"' Apps` must return nothing.
- [ ] **Step 4: Run** the filter (PASS), the iOS compile gate and the watch gate: `xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO -derivedDataPath "$DD" -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/ironroad-spm-packages build 2>&1 | grep -E "error:|BUILD" | tail -20`. Expected: BUILD SUCCEEDED for both.
- [ ] **Step 5: Tile fit.** In Task 16's simulator run, check the upper-rail tile at iPhone 17 Pro width: "NOTICE BOARD" must be legible (two lines or scaled, not truncated with an ellipsis). If it cannot fit, stop and report with the screenshot; do not pick a shorter label without Ollie.
- [ ] **Step 6: Commit** `Phone and Watch: the Quests tab is now the Notice Board`.

---

### Task 16: End-to-end verification, QA notes and release

- [ ] **Step 1: Full suite** `./scripts/test.sh --scratch-path "$SPM" 2>&1 | tail -5`; iOS and watch compile gates. Paste the final summary lines into the PR's QA notes.
- [ ] **Step 2: QA server run.** Start `ironroad-qa-server` the way `HANDOVER.md` describes (its fixture stash serves `/v1/workouts` pages; nothing reaches Hevy). Confirm in its log that the history importer completes, then `curl -s -H "Authorization: <QA read key>" http://127.0.0.1:<port>/skills/chest/lifts | python3 -m json.tool | head -60` shows lifts with non-zero sessions and `history.state == "complete"`, and `/workouts/<a scored stash workout>/counts` returns lines. Record both outputs (trimmed) in QA notes.
- [ ] **Step 3: Simulator review.** Point a simulator build at the QA server and capture: Skills → Chest (lifts list, all three filters), a tried lift's page, a never-tried row, the XP ledger row pushing the ledger, an Adventure Log workout with count lines, the post-workout result screen, and the Notice Board tab. Compare each with the three concept PNGs and `docs/art/visual-standard.md`; list any gap in QA notes. Save screenshots under `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/skill-records-<MMDD>/review/` (see the memory note on simctl writing to the SSD: capture to a local temp path, then copy).
- [ ] **Step 4: Production check (read only, after deploy by the strategist, not by the builder).** With the read key, `GET /skills/chest/lifts` on production: `history.workoutsCounted` should be close to 270 minus the workouts scored since joining, and `countedFrom` should be 7 Mar 2022. A shortfall means Hevy's paging did not reach the start (D11): report it rather than retrying blindly.
- [ ] **Step 5: Release** `python3 tools/roadmap/claim.py sh-skill-records --release branch --evidence Tests/IronroadCoreTests/LiftRecordsTests.swift`; commit the roadmap files; push; `push_roadmap_to_master.sh "sh-skill-records on branch: records, counts, Notice Board"` (HTTPS pages fallback if needed); `gh pr ready 122`; add a dated status line to the PR body.

---

## Self-review against the spec

| Spec requirement | Task |
|---|---|
| Tapping a skill opens its lifts, logged and never tried | 3, 9, 10, 12 |
| Sessions, working sets, reps, warm-ups excluded | 3 |
| Best estimated one-rep max | 3 (D7) |
| Lifetime volume, first-logged date | 3, 13 |
| Replaces "History unavailable" | 12 |
| Count line after each workout, one per lift trained | 3, 9, 14 |
| Milestone banners, both units, agreed thresholds; sets never celebrated | 2, 3, 14 |
| Full Hevy history, counting only, never XP/drops/decay | 5, 6, 7, 8, 9 |
| Idempotent, resumable import; paging and rate limits | 6, 7 |
| Notice Board rename, "quest" kept free | 15 |
| All player-facing copy registered | 4, 15 |
| Migration appended after master's last | 5 |

Open for Ollie before or during the build: D3 (grouping by title suffix, with the review listing from Task 1), and whether "NOTICE BOARD" fits the tab tile (Task 15 Step 5). D1 ("times" instead of "sessions") was settled by Ollie on 27 Sep 2026: keep the rule as written. Everything else marked [ASSUMPTION] can ship as written and be revisited.
