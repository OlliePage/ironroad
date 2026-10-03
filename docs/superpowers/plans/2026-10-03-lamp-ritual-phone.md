# Lamp Ritual (iPhone) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the form-like iPhone lamp sheet with the approved lamp ritual. The player chooses a skill on a grid that shows each lamp's gain, holds to rub, sees a confirmed light reveal, and gets a result card.

**Architecture:** All decisions that can be tested without SwiftUI go in the `IronroadAppOrchestration` SwiftPM target, which both apps also compile, so the Watch plan can reuse them. That covers the progress bar maths, the copy, the quantity chips, the hold gate, the flow reducer and the typed outcome. `PhoneLampSpendBook` stays the only owner of lamp spends. It gains a typed confirmed outcome and a typed failure in place of strings. The SwiftUI screens in `Apps/iOS/LampRitual/` read those, and Inventory presents them full screen instead of the old sheet.

**Tech stack:** Swift 6, SwiftUI (iOS 26+), Swift Testing for unit tests, XCTest for UI tests, XcodeGen project.

**Spec:** `docs/superpowers/specs/2026-10-03-lamp-ritual-design.md` (approved 3 October 2026). The engineering reference is `design/concepts/items/2026-10-03-lamp-ritual/DEVELOPER-HANDOFF.md`, and the spec wins where they differ. The companion plan for the Watch is `docs/superpowers/plans/2026-10-03-lamp-ritual-watch.md`. It starts after this plan's Task 4.

## Before you start

- Work in `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/it-lamp-ritual`, on branch `claude/lamp-ritual-design` (draft PR OlliePage/ironroad#281). Roadmap node `it-lamp-ritual` is already claimed on this branch.
- **Dependency.** PR OlliePage/ironroad#280 (even item proportions in inventory slots) adds `ItemArtwork(itemID:fit:)` with `fit: .slot`, which trims a picture to its visible edges. Task 6 uses it to show the lamp large. Before Task 6, run `git fetch origin && git rebase origin/master`. If #280 has not merged by then, stop and report; do not copy its code into this branch.
- **Storage.** Verify `/Volumes/2TB_SSD_Storage` has Volume UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` (`diskutil info /Volumes/2TB_SSD_Storage`), is writable and has at least 20 GB free. Stop if not. Never fall back to the internal disk.
- **Shell variables** used in every command below:

```bash
W=/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/it-lamp-ritual
S=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/it-lamp-ritual
DD=$S/DerivedData
SPM=/Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/xcode-spm
mkdir -p $S/lamp-fixtures
```

- **SwiftPM tests:** `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter <Suite>`.
- **iOS unit tests:**

```bash
cd $W && TEST_RUNNER_IRONROAD_LAMP_RECOVERY_TEST_ROOT=$S/lamp-fixtures xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath $DD -clonedSourcePackagesDirPath $SPM -only-testing:IronroadTests/<Suite>
```

  If that simulator is missing, pick another iPhone from `xcrun simctl list devices available`.
- **New Swift files** under `Apps/` need the project regenerated with `scripts/regenerate-project.sh`. Commit only the `project.pbxproj` lines that register your files, and revert unrelated scheme churn with `git checkout -- Ironroad.xcodeproj/xcshareddata`.
- Commits use the local git identity. End every commit message with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Do not merge, mark the PR ready or push to `master`.

## Global constraints

- The lamp payout rules are unchanged: `LampRules.default` is Lesser 20‰, Standard 50‰, Greater 100‰ and Radiant 250‰ of the next level's cost. Arithmetic comes only from `LampSpend` and `LevelCurve`.
- Lamps apply one at a time and never merge. Every gain is previewed before commit. Nothing is spent without one deliberate action, and a retry never rubs the same lamps twice.
- The lamp menu stays Rub, Examine, Cancel (`PhoneBagItemMenu.lampRows`). There is no Drop.
- Skills appear in `Skill.allCases` order on iPhone: Chest, Back, Shoulders, Biceps, Triceps, Forearms, Quads, Hamstrings, Glutes, Calves, Core, Endurance, Conditioning, Flexibility, Prayer.
- The hold lasts one second (`LampHoldGate.duration = 1.0`), measured with a monotonic clock (`ProcessInfo.processInfo.systemUptime`).
- The reveal lasts about two seconds after confirmation. A tap skips presentation only.
- The gold contribution always ends in a glowing marker at least 3 pt wide. The bar's numeric proportion is never exaggerated.
- Quantity chips are ×1 ×2 ×3, limited to the lamps held, plus More when more than three are held. The range stays 1 to min(held, 1,000).
- "Rub another" resets the quantity to 1 and keeps the skill if it is still eligible.
- An accessible Rub action with one confirmation exists alongside the hold, on the same spend path.
- Copy is UK English and must pass `DisplayCopyPolicy` (no exercise names).
- Previews show only from a skills read started after the ritual opened (`LampSpendPresentation.levelsAreLive`).

## Review focus

1. **A finger that keeps holding, or a gesture callback that fires twice, at the threshold.** Expect exactly one spend request. Pinned in Task 3 (`LampHoldGate`) and Task 5 (`LampRitualFlow` ignores `holdCompleted` outside `.selected`).
2. **Reopening the ritual after a lost reply.** Expect the unconfirmed state with Check result, never a fresh chooser that invites another spend. Pinned in Task 5 (`initialPhase`).
3. **Rubbing the last lamp of a stack.** Expect no "Rub another" button. An unknown remaining count also hides it. Pinned in Task 5 (`offersRubAnother`).
4. **A duplicate replay from the server.** The server's answer to a retried request it had already processed must show as "Your earlier rub had landed.", never as a fresh reward. Pinned in Task 2 (copy) and Task 4 (outcome carries `duplicate`).
5. **A skill at level 99, or a batch that would cross into 99.** Expect a disabled tile with its reason and an empty gold slice. Pinned in Task 1 (nil outcome means zero gain, and level 99 stays full) and covered by the existing `options` tests.

---

### Task 1: Progress bar maths (`LampRitualBar`)

**Files:**
- Create: `Apps/Shared/Orchestration/LampRitualBar.swift`
- Test: `Tests/IronroadAppOrchestrationTests/LampRitualBarTests.swift`

**Interfaces:**
- Consumes: `LampSpend.Outcome` (`levelBefore`, `levelAfter`, `totalXPAfter`) and `LevelCurve.progressThroughLevel(fromXP:) -> Double`.
- Produces: `public struct LampRitualBar: Equatable, Sendable { current: Double; gain: Double; crossesLevel: Bool }` and `public static func preview(totalXP: Double, outcome: LampSpend.Outcome?) -> LampRitualBar`.

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private func start(of level: Int) -> Double { Double(LevelCurve.xp(forLevel: level)) }
private func span(_ level: Int) -> Double { Double(LevelCurve.xp(forLevel: level + 1) - LevelCurve.xp(forLevel: level)) }
private func outcome(_ grade: LampGrade, _ quantity: Int, at total: Double) throws -> LampSpend.Outcome {
    try LampSpend.spend(grade: grade, quantity: quantity, atTotalXP: total, rules: .default).get()
}

@Suite("Lamp ritual bar")
struct LampRitualBarTests {
    @Test("A small gain stays inside the bar as a visible gold slice")
    func smallGain() throws {
        let total = start(of: 1) + 0.33 * span(1)
        let bar = LampRitualBar.preview(totalXP: total, outcome: try outcome(.lesser, 1, at: total))
        #expect(!bar.crossesLevel)
        #expect(bar.gain > 0)
        #expect(bar.current + bar.gain <= 1)
        #expect(abs(bar.gain - 0.02) < 0.01)
    }

    @Test("Crossing a level fills the bar to its end and no further")
    func crossing() throws {
        let total = start(of: 28) - 1
        let bar = LampRitualBar.preview(totalXP: total, outcome: try outcome(.lesser, 1, at: total))
        #expect(bar.crossesLevel)
        #expect(abs(bar.current + bar.gain - 1) < 1e-9)
    }

    @Test("A batch crossing several levels still ends at the bar's end")
    func multiLevel() throws {
        let total = start(of: 10)
        let spent = try outcome(.radiant, 8, at: total)
        #expect(spent.levelAfter > spent.levelBefore + 1)
        let bar = LampRitualBar.preview(totalXP: total, outcome: spent)
        #expect(bar.crossesLevel)
        #expect(abs(bar.current + bar.gain - 1) < 1e-9)
    }

    @Test("No outcome means no gold, and level 99 shows a full bar")
    func noOutcome() {
        let mid = start(of: 40) + 0.5 * span(40)
        #expect(LampRitualBar.preview(totalXP: mid, outcome: nil) == .init(current: LevelCurve.progressThroughLevel(fromXP: Int(mid)), gain: 0, crossesLevel: false))
        let capped = LampRitualBar.preview(totalXP: start(of: 99), outcome: nil)
        #expect(capped.current == 1)
        #expect(capped.gain == 0)
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampRitualBarTests`
Expected: the build fails with "cannot find 'LampRitualBar' in scope".

- [ ] **Step 3: Write the implementation**

```swift
import IronroadCore

/// What a skill tile's bar shows: progress through the current level in
/// green, then the lamp's contribution in gold, clipped at the bar's end. A
/// crossing fills the bar; the result card shows the new level's progress
/// from a fresh read rather than from this preview.
public struct LampRitualBar: Equatable, Sendable {
    public let current: Double
    public let gain: Double
    public let crossesLevel: Bool

    public init(current: Double, gain: Double, crossesLevel: Bool) {
        self.current = current
        self.gain = gain
        self.crossesLevel = crossesLevel
    }

    public static func preview(totalXP: Double, outcome: LampSpend.Outcome?) -> LampRitualBar {
        let current = LevelCurve.progressThroughLevel(fromXP: Int(totalXP.rounded(.down)))
        guard let outcome else { return .init(current: current, gain: 0, crossesLevel: false) }
        if outcome.levelAfter > outcome.levelBefore {
            return .init(current: current, gain: 1 - current, crossesLevel: true)
        }
        let after = LevelCurve.progressThroughLevel(fromXP: Int(outcome.totalXPAfter.rounded(.down)))
        return .init(current: current, gain: max(0, after - current), crossesLevel: false)
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampRitualBarTests`
Expected: 4 tests pass.

- [ ] **Step 5: Commit**

```bash
cd $W && git add Apps/Shared/Orchestration/LampRitualBar.swift Tests/IronroadAppOrchestrationTests/LampRitualBarTests.swift
git commit -m "Add the lamp ritual progress bar preview" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Copy, quantity chips and Watch ordering

**Files:**
- Create: `Apps/Shared/Orchestration/LampRitualCopy.swift`
- Test: `Tests/IronroadAppOrchestrationTests/LampRitualCopyTests.swift`

**Interfaces:**
- Consumes: `LampSpendPresentation.lampName(_:)`, `LampSpendPresentation.number(_:)` (internal, same module), `LampSpendPresentation.quantityRange(held:)`, `LampSpendPresentation.SkillOption` and `LampSpend.Outcome`.
- Produces, used by Tasks 4 to 8 and by the Watch plan:
  - `LampRitualCopy`, with static strings and the functions `promptDetail(quantity:)`, `drawerLine(grade:quantity:outcome:)`, `gain(_:)`, `resultHeadline(skill:levelBefore:levelAfter:)`, `rubAnother(left:)`, `watchCardDetail(_:)` and `watchReached(skill:xp:levelBefore:levelAfter:)`.
  - `LampRitualQuantity.chips(held:) -> [Int]` and `offersMore(held:) -> Bool`.
  - `LampRitualOrdering.watch(_:) -> [LampSpendPresentation.SkillOption]`.

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private func start(of level: Int) -> Double { Double(LevelCurve.xp(forLevel: level)) }

@Suite("Lamp ritual copy")
struct LampRitualCopyTests {
    @Test("The drawer states the exact gain and any level reached")
    func drawer() throws {
        let crossing = try LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: start(of: 28) - 1, rules: .default).get()
        #expect(LampRitualCopy.drawerLine(grade: .lesser, quantity: 1, outcome: crossing)
            == "One Lesser Lamp: +\(LampSpendPresentation.number(crossing.xp)) XP, enough to reach level 28")
        let small = try LampSpend.spend(grade: .lesser, quantity: 3, atTotalXP: start(of: 1), rules: .default).get()
        #expect(small.levelAfter == small.levelBefore)
        #expect(LampRitualCopy.drawerLine(grade: .lesser, quantity: 3, outcome: small)
            == "3 Lesser Lamps: +\(LampSpendPresentation.number(small.xp)) XP")
    }

    @Test("Prompt detail follows the quantity")
    func promptDetail() {
        #expect(LampRitualCopy.promptDetail(quantity: 1) == "Gold shows how far one lamp carries each skill")
        #expect(LampRitualCopy.promptDetail(quantity: 3) == "Gold shows how far 3 lamps carry each skill")
    }

    @Test("Result headline celebrates only a real level gain")
    func headline() {
        #expect(LampRitualCopy.resultHeadline(skill: .quads, levelBefore: 27, levelAfter: 28) == "Quads level 28!")
        #expect(LampRitualCopy.resultHeadline(skill: .flexibility, levelBefore: 1, levelAfter: 1) == "Flexibility")
        #expect(LampRitualCopy.gain(1_234) == "+1,234 XP")
        #expect(LampRitualCopy.rubAnother(left: 2) == "Rub another (2 left)")
    }

    @Test("Watch card and reward lines")
    func watchLines() throws {
        let crossing = try LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: start(of: 28) - 1, rules: .default).get()
        #expect(LampRitualCopy.watchCardDetail(crossing) == "+\(LampSpendPresentation.number(crossing.xp)) XP · level up!")
        #expect(LampRitualCopy.watchReached(skill: .quads, xp: 412, levelBefore: 27, levelAfter: 28) == "Quads reached level 28")
        #expect(LampRitualCopy.watchReached(skill: .quads, xp: 412, levelBefore: 27, levelAfter: 27) == "Quads +412 XP")
    }

    @Test("Chips never offer more lamps than are held")
    func chips() {
        #expect(LampRitualQuantity.chips(held: 0) == [])
        #expect(LampRitualQuantity.chips(held: 2) == [1, 2])
        #expect(LampRitualQuantity.chips(held: 3) == [1, 2, 3])
        #expect(LampRitualQuantity.chips(held: 40) == [1, 2, 3])
        #expect(!LampRitualQuantity.offersMore(held: 3))
        #expect(LampRitualQuantity.offersMore(held: 4))
    }

    @Test("The Watch puts level-ups first and keeps grid order within each group")
    func watchOrder() {
        let totals = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, start(of: 20)) })
            .merging([.quads: start(of: 28) - 1, .chest: start(of: 30) - 1]) { $1 }
        let ordered = LampRitualOrdering.watch(LampSpendPresentation.options(grade: .lesser, quantity: 1, totalXPBySkill: totals))
        #expect(ordered.prefix(2).map(\.skill) == [.chest, .quads])
        #expect(ordered.dropFirst(2).map(\.skill) == Skill.allCases.filter { $0 != .chest && $0 != .quads })
    }

    @Test("Every fixed line passes the display copy policy")
    func policy() {
        for text in LampRitualCopy.staticCopy {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
        }
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampRitualCopyTests`
Expected: the build fails with "cannot find 'LampRitualCopy' in scope".

- [ ] **Step 3: Write the implementation**

```swift
import IronroadCore

/// Every word the lamp ritual shows, on iPhone and Watch, so the copy
/// policy and the arithmetic in each line are tested once.
public enum LampRitualCopy {
    public static let prompt = "Where should the light go?"
    public static let holdToRub = "Hold to rub"
    public static let rubbing = "Rubbing…"
    public static let levelUpBadge = "LEVEL UP"
    public static let more = "More"
    public static let backToInventory = "Back to inventory"
    public static let checkResult = "Check result"
    public static let tryAgain = "Try again"
    public static let pending = "Waiting for the road to answer…"
    public static let notSent = "The light didn't reach the road. Your lamp is safe; try again."
    public static let unconfirmed = "The earlier rub is not confirmed. Check its result before rubbing more lamps."
    public static let recoveryBlocked = "Lamp recovery could not be saved or read. No new lamps will be rubbed. Try loading recovery again."
    public static let earlierRubConfirmed = "Your earlier rub had landed."
    public static let accessibleRub = "Rub"
    public static let watchPhoneAway = "Bring your iPhone closer."
    public static let watchPhoneAwayDetail = "Your lamp is safe and hasn't been rubbed."
    public static let staticCopy = [prompt, holdToRub, rubbing, levelUpBadge, more, backToInventory, checkResult,
                                    tryAgain, pending, notSent, unconfirmed, recoveryBlocked, earlierRubConfirmed,
                                    accessibleRub, watchPhoneAway, watchPhoneAwayDetail]

    public static func promptDetail(quantity: Int) -> String {
        quantity == 1 ? "Gold shows how far one lamp carries each skill"
            : "Gold shows how far \(quantity) lamps carry each skill"
    }

    public static func drawerLine(grade: LampGrade, quantity: Int, outcome: LampSpend.Outcome) -> String {
        let name = LampSpendPresentation.lampName(grade)
        let lamps = quantity == 1 ? "One \(name)" : "\(quantity) \(name)s"
        let line = "\(lamps): \(gain(outcome.xp))"
        return outcome.levelAfter > outcome.levelBefore ? "\(line), enough to reach level \(outcome.levelAfter)" : line
    }

    public static func gain(_ xp: Int) -> String { "+\(LampSpendPresentation.number(xp)) XP" }

    public static func resultHeadline(skill: Skill, levelBefore: Int, levelAfter: Int) -> String {
        levelAfter > levelBefore ? "\(skill.displayName) level \(levelAfter)!" : skill.displayName
    }

    public static func rubAnother(left: Int) -> String { "Rub another (\(left) left)" }

    public static func watchCardDetail(_ outcome: LampSpend.Outcome) -> String {
        outcome.levelAfter > outcome.levelBefore ? "\(gain(outcome.xp)) · level up!" : gain(outcome.xp)
    }

    public static func watchReached(skill: Skill, xp: Int, levelBefore: Int, levelAfter: Int) -> String {
        levelAfter > levelBefore ? "\(skill.displayName) reached level \(levelAfter)" : "\(skill.displayName) \(gain(xp))"
    }
}

public enum LampRitualQuantity {
    public static func chips(held: Int) -> [Int] {
        guard let range = LampSpendPresentation.quantityRange(held: held) else { return [] }
        return Array(1...min(3, range.upperBound))
    }

    public static func offersMore(held: Int) -> Bool { held > 3 }
}

public enum LampRitualOrdering {
    /// The Watch shows one skill at a time, so the ones this lamp would level
    /// up come first; within each group the fixed grid order holds.
    public static func watch(_ options: [LampSpendPresentation.SkillOption]) -> [LampSpendPresentation.SkillOption] {
        func levels(_ option: LampSpendPresentation.SkillOption) -> Bool {
            guard let preview = option.preview else { return false }
            return preview.levelAfter > preview.levelBefore
        }
        return options.filter(levels) + options.filter { !levels($0) }
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampRitualCopyTests`
Expected: 7 tests pass. If `watchOrder` fails because level 20 → 30 options differ, print `ordered.map(\.skill)` and fix the fixture totals, not the implementation.

- [ ] **Step 5: Commit**

```bash
cd $W && git add Apps/Shared/Orchestration/LampRitualCopy.swift Tests/IronroadAppOrchestrationTests/LampRitualCopyTests.swift
git commit -m "Add lamp ritual copy, quantity chips and Watch ordering" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: The hold gate (`LampHoldGate`)

**Files:**
- Create: `Apps/Shared/Orchestration/LampHoldGate.swift`
- Test: `Tests/IronroadAppOrchestrationTests/LampHoldGateTests.swift`

**Interfaces:**
- Produces: `public struct LampHoldGate: Sendable, Equatable`, used by Tasks 6 and 8 and the Watch plan. It has these members:
  - `static let duration: TimeInterval = 1.0`
  - `mutating func begin(at:)`
  - `func progress(at:) -> Double`
  - `mutating func cancel()`
  - `mutating func shouldSubmit(at:) -> Bool`
  - `mutating func reset()`
  - `var hasSubmitted: Bool`

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("Lamp hold gate")
struct LampHoldGateTests {
    @Test("Releasing early never submits and resets the fill")
    func early() {
        var gate = LampHoldGate()
        gate.begin(at: 10)
        #expect(abs(gate.progress(at: 10.4) - 0.4) < 1e-9)
        #expect(!gate.shouldSubmit(at: 10.4))
        gate.cancel()
        #expect(gate.progress(at: 12) == 0)
        #expect(!gate.shouldSubmit(at: 12))
    }

    @Test("Reaching the threshold submits exactly once")
    func once() {
        var gate = LampHoldGate()
        gate.begin(at: 0)
        #expect(gate.shouldSubmit(at: 1.0))
        #expect(!gate.shouldSubmit(at: 1.0))
        #expect(!gate.shouldSubmit(at: 5))
        gate.begin(at: 6)
        #expect(!gate.shouldSubmit(at: 8))
        #expect(gate.progress(at: 8) == 1)
    }

    @Test("Cancelling after submission cannot undo it; reset allows the next rub")
    func cancelAfterSubmit() {
        var gate = LampHoldGate()
        gate.begin(at: 0)
        #expect(gate.shouldSubmit(at: 1.2))
        gate.cancel()
        #expect(gate.hasSubmitted)
        gate.reset()
        #expect(!gate.hasSubmitted)
        gate.begin(at: 20)
        #expect(gate.shouldSubmit(at: 21))
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampHoldGateTests`
Expected: the build fails with "cannot find 'LampHoldGate' in scope".

- [ ] **Step 3: Write the implementation**

```swift
import Foundation

/// The press-and-hold that replaces the confirmation dialog. Times come from
/// a monotonic clock (`ProcessInfo.systemUptime`), so a clock change cannot
/// complete or stall a hold. Submission latches: a repeated gesture callback
/// or a finger still down cannot send a second request.
public struct LampHoldGate: Sendable, Equatable {
    public static let duration: TimeInterval = 1.0
    public private(set) var startedAt: TimeInterval?
    public private(set) var hasSubmitted = false

    public init() {}

    public mutating func begin(at time: TimeInterval) {
        guard !hasSubmitted, startedAt == nil else { return }
        startedAt = time
    }

    public func progress(at time: TimeInterval) -> Double {
        if hasSubmitted { return 1 }
        guard let startedAt else { return 0 }
        return min(1, max(0, (time - startedAt) / Self.duration))
    }

    public mutating func cancel() {
        guard !hasSubmitted else { return }
        startedAt = nil
    }

    public mutating func shouldSubmit(at time: TimeInterval) -> Bool {
        guard !hasSubmitted, let startedAt, time - startedAt >= Self.duration else { return false }
        hasSubmitted = true
        return true
    }

    public mutating func reset() {
        startedAt = nil
        hasSubmitted = false
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampHoldGateTests`
Expected: 3 tests pass.

- [ ] **Step 5: Commit**

```bash
cd $W && git add Apps/Shared/Orchestration/LampHoldGate.swift Tests/IronroadAppOrchestrationTests/LampHoldGateTests.swift
git commit -m "Add the one-second lamp hold gate" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Typed outcome and failure from the spend book

**Files:**
- Create: `Apps/Shared/Orchestration/LampRitualOutcome.swift`
- Modify: `Apps/iOS/PhoneLampSpendBook.swift`. The changes are around lines 70–88 (published state), 127–143 (`blockStorage`, `spend`) and 157–178 (`perform`).
- Modify: `AppsTests/iOS/PhoneLampSpendRecoveryTests.swift`. Make `LampRecoveryFixture` and `lampResponse(_:duplicate:)` internal (remove `private`) so the new suite can reuse them.
- Test: `Tests/IronroadAppOrchestrationTests/LampRitualOutcomeTests.swift` and `AppsTests/iOS/PhoneLampRitualBookTests.swift`

**Interfaces:**
- Consumes: `LampSpendResponse` and the existing `PhoneLampSpendBook` internals.
- Produces:
  - `public struct LampRitualOutcome: Sendable, Equatable, Identifiable`, with `requestID`, `skill`, `grade: LampGrade?`, `quantity`, `xp`, `levelBefore`, `levelAfter`, `duplicate`, `crossedLevel` and `init(response:)`.
  - `public enum LampRitualFailure: Sendable, Equatable { case writeKeyMissing, notSent, refused, unconfirmed, recoveryBlocked }`, with `var message: String` and `var needsCheckResult: Bool`.
  - On `PhoneLampSpendBook`: `var lastOutcome: LampRitualOutcome?` and `var lastFailure: LampRitualFailure?`, both scoped like `resultMessage`.

- [ ] **Step 1: Write the failing pure tests** (`Tests/IronroadAppOrchestrationTests/LampRitualOutcomeTests.swift`)

```swift
import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Lamp ritual outcome")
struct LampRitualOutcomeTests {
    @Test("The outcome carries what the server paid, including a duplicate replay")
    func fromResponse() {
        let response = LampSpendResponse(requestID: "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", itemID: "lamp_greater",
            skill: .quads, quantity: 2, xpByLamp: [400, 412], levelBefore: 27, levelAfter: 28, bag: .empty, duplicate: true)
        let outcome = LampRitualOutcome(response: response)
        #expect(outcome.grade == .greater)
        #expect(outcome.xp == 812)
        #expect(outcome.crossedLevel)
        #expect(outcome.duplicate)
        #expect(outcome.id == response.requestID)
    }

    @Test("Only an unknown result or blocked recovery demands Check result")
    func failures() {
        #expect(LampRitualFailure.unconfirmed.needsCheckResult)
        #expect(LampRitualFailure.recoveryBlocked.needsCheckResult)
        #expect(!LampRitualFailure.notSent.needsCheckResult)
        #expect(!LampRitualFailure.refused.needsCheckResult)
        #expect(LampRitualFailure.refused.message == LampSpendPresentation.failureNotApplied)
        #expect(LampRitualFailure.writeKeyMissing.message == LampSpendPresentation.failureWriteKey)
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampRitualOutcomeTests`
Expected: the build fails with "cannot find 'LampRitualOutcome' in scope".

- [ ] **Step 3: Implement `LampRitualOutcome.swift`**

```swift
import IronroadCore

/// What the server confirmed for one spend. The reveal, the result card and
/// the Watch reply all read this, never the preview and never a parsed string.
public struct LampRitualOutcome: Sendable, Equatable, Identifiable {
    public let requestID: String
    public let skill: Skill
    public let grade: LampGrade?
    public let quantity: Int
    public let xp: Int
    public let levelBefore: Int
    public let levelAfter: Int
    public let duplicate: Bool

    public var id: String { requestID }
    public var crossedLevel: Bool { levelAfter > levelBefore }

    public init(response: LampSpendResponse) {
        requestID = response.requestID
        skill = response.skill
        grade = LampGrade(itemID: ItemID(rawValue: response.itemID))
        quantity = response.quantity
        xp = response.xp
        levelBefore = response.levelBefore
        levelAfter = response.levelAfter
        duplicate = response.duplicate
    }
}

/// Why a spend did not produce an outcome, by what the app knows. Only the
/// first three prove nothing was spent.
public enum LampRitualFailure: Sendable, Equatable {
    case writeKeyMissing, notSent, refused, unconfirmed, recoveryBlocked

    public var message: String {
        switch self {
        case .writeKeyMissing: LampSpendPresentation.failureWriteKey
        case .notSent: LampRitualCopy.notSent
        case .refused: LampSpendPresentation.failureNotApplied
        case .unconfirmed: LampRitualCopy.unconfirmed
        case .recoveryBlocked: LampRitualCopy.recoveryBlocked
        }
    }

    public var needsCheckResult: Bool { self == .unconfirmed || self == .recoveryBlocked }
}
```

- [ ] **Step 4: Run the pure tests to verify they pass**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampRitualOutcomeTests`
Expected: 2 tests pass.

- [ ] **Step 5: Write the failing book tests** (`AppsTests/iOS/PhoneLampRitualBookTests.swift`)

First remove `private` from `struct LampRecoveryFixture` and `func lampResponse` in `AppsTests/iOS/PhoneLampSpendRecoveryTests.swift`.

```swift
import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Lamp ritual book", .serialized)
struct PhoneLampRitualBookTests {
    @Test("A confirmed spend publishes the server's outcome")
    func outcome() async throws {
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { request in lampResponse(request) }
        await book.spend(grade: .lesser, skill: .chest, quantity: 2)
        let outcome = try #require(book.lastOutcome)
        #expect(outcome.xp == 24)
        #expect(outcome.skill == .chest)
        #expect(book.lastFailure == nil)
        #expect(book.pendingRequest == nil)
    }

    @Test("A proven refusal is .refused and settles the request")
    func refusal() async throws {
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { _ in throw LampSpendRefusal.insufficientHeld }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(book.lastFailure == .refused)
        #expect(book.lastOutcome == nil)
        #expect(book.pendingRequest == nil)
    }

    @Test("An unknown result is .unconfirmed and keeps the request for Check result")
    func unknown() async throws {
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { _ in throw SkillsAPIError.transport }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(book.lastFailure == .unconfirmed)
        #expect(book.pendingRequest != nil)
    }

    @Test("A missing write key sends nothing")
    func writeKey() async throws {
        let fixture = try LampRecoveryFixture()
        fixture.settings.appWriteKey = ""
        var sent = 0
        let book = fixture.book { request in sent += 1; return lampResponse(request) }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(sent == 0)
        #expect(book.lastFailure == .writeKeyMissing)
    }

    @Test("A new spend clears the previous outcome before sending")
    func clears() async throws {
        let fixture = try LampRecoveryFixture()
        var calls = 0
        let book = fixture.book { request in
            calls += 1
            if calls == 2 { throw SkillsAPIError.transport }
            return lampResponse(request)
        }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(book.lastOutcome != nil)
        await book.spend(grade: .lesser, skill: .back, quantity: 1)
        #expect(book.lastOutcome == nil)
        #expect(book.lastFailure == .unconfirmed)
    }
}
```

If `appWriteKey = ""` does not clear `writeConfiguration`, read how `ConnectionSettings.writeConfiguration` treats blanks (around line 1068) and set it the way that makes `validWriteConnection` nil. Do not change `ConnectionSettings`.

- [ ] **Step 6: Run to verify failure**

Run the iOS unit command with `-only-testing:IronroadTests/PhoneLampRitualBookTests`.
Expected: the build fails with "value of type 'PhoneLampSpendBook' has no member 'lastOutcome'".

- [ ] **Step 7: Implement in `PhoneLampSpendBook.swift`**

Add the published state next to `storedResult`:

```swift
    @Published private var storedOutcome: LampRitualOutcome?
    @Published private var storedFailure: LampRitualFailure?
```

Add the accessors next to `resultMessage`:

```swift
    var lastOutcome: LampRitualOutcome? { isCurrent ? storedOutcome : nil }
    var lastFailure: LampRitualFailure? { isCurrent ? storedFailure : nil }
```

In `blockStorage()`, after the existing assignments, add `storedFailure = .recoveryBlocked`.

In `spend(grade:skill:quantity:)`, replace the write-key guard with:

```swift
        guard validWriteConnection != nil else {
            storedError = LampSpendPresentation.failureWriteKey
            storedFailure = .writeKeyMissing
            return
        }
```

In `perform(_:identity:)`, apply the same change to its write-key guard. After `storedResult = nil`, add `storedOutcome = nil` and `storedFailure = nil`. Then extend the three outcome branches:

```swift
            storedResult = LampSpendPresentation.resultMessage(response)
            storedOutcome = LampRitualOutcome(response: response)
        } catch is LampSpendRefusal {
            guard accepts(token, identity: identity), settle(identity.scope) else { return }
            storedError = LampSpendPresentation.failureNotApplied
            storedFailure = .refused
        } catch {
            guard accepts(token, identity: identity) else { return }
            storedError = LampRitualCopy.unconfirmed
            storedFailure = .unconfirmed
        }
```

Replace the literal string in `blockStorage()` with `LampRitualCopy.recoveryBlocked`, so the text has one source.

- [ ] **Step 8: Run the book tests and the existing recovery tests**

Run the iOS unit command with `-only-testing:IronroadTests/PhoneLampRitualBookTests -only-testing:IronroadTests/PhoneLampSpendRecoveryTests`.
Expected: all tests pass, and the existing recovery suite is unchanged in behaviour.

- [ ] **Step 9: Commit**

```bash
cd $W && git add Apps/Shared/Orchestration/LampRitualOutcome.swift Tests/IronroadAppOrchestrationTests/LampRitualOutcomeTests.swift Apps/iOS/PhoneLampSpendBook.swift AppsTests/iOS/PhoneLampSpendRecoveryTests.swift AppsTests/iOS/PhoneLampRitualBookTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Publish a typed lamp outcome and failure from the spend book" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: The ritual flow reducer (`LampRitualFlow`)

**Files:**
- Create: `Apps/Shared/Orchestration/LampRitualFlow.swift`
- Test: `Tests/IronroadAppOrchestrationTests/LampRitualFlowTests.swift`

**Interfaces:**
- Consumes: `LampRitualOutcome` and `LampRitualFailure` (Task 4).
- Produces:
  - `public enum LampRitualPhase: Equatable, Sendable { choosing, selected(Skill), submitting(Skill), revealing(LampRitualOutcome), result(LampRitualOutcome), failed(LampRitualFailure) }`
  - `public enum LampRitualEvent: Equatable, Sendable { select(Skill), deselect, holdCompleted, confirmed(LampRitualOutcome), failed(LampRitualFailure), revealFinished, rubAnother, dismissFailure }`
  - `LampRitualFlow.reduce(_:_:) -> LampRitualPhase`
  - `LampRitualFlow.initialPhase(hasPendingRequest:isStorageBlocked:) -> LampRitualPhase`
  - `LampRitualFlow.offersRubAnother(left:) -> Bool`

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private let outcome = LampRitualOutcome(response: LampSpendResponse(
    requestID: "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", itemID: "lamp_lesser", skill: .quads, quantity: 1,
    xpByLamp: [412], levelBefore: 27, levelAfter: 28, bag: .empty, duplicate: false))

@Suite("Lamp ritual flow")
struct LampRitualFlowTests {
    @Test("Choose, hold, confirm, reveal, result")
    func happyPath() {
        var phase = LampRitualPhase.choosing
        phase = LampRitualFlow.reduce(phase, .select(.quads))
        #expect(phase == .selected(.quads))
        phase = LampRitualFlow.reduce(phase, .holdCompleted)
        #expect(phase == .submitting(.quads))
        phase = LampRitualFlow.reduce(phase, .confirmed(outcome))
        #expect(phase == .revealing(outcome))
        phase = LampRitualFlow.reduce(phase, .revealFinished)
        #expect(phase == .result(outcome))
    }

    @Test("A second hold completion while submitting changes nothing")
    func doubleHold() {
        #expect(LampRitualFlow.reduce(.submitting(.quads), .holdCompleted) == .submitting(.quads))
        #expect(LampRitualFlow.reduce(.choosing, .holdCompleted) == .choosing)
        #expect(LampRitualFlow.reduce(.submitting(.quads), .select(.chest)) == .submitting(.quads))
    }

    @Test("Known failures return to choosing; unknown ones stay until checked")
    func failures() {
        #expect(LampRitualFlow.reduce(.submitting(.quads), .failed(.refused)) == .failed(.refused))
        #expect(LampRitualFlow.reduce(.failed(.refused), .dismissFailure) == .choosing)
        #expect(LampRitualFlow.reduce(.failed(.notSent), .dismissFailure) == .choosing)
        #expect(LampRitualFlow.reduce(.failed(.unconfirmed), .dismissFailure) == .failed(.unconfirmed))
        #expect(LampRitualFlow.reduce(.failed(.unconfirmed), .confirmed(outcome)) == .revealing(outcome))
    }

    @Test("Reopening after a lost reply starts at Check result")
    func initial() {
        #expect(LampRitualFlow.initialPhase(hasPendingRequest: true, isStorageBlocked: false) == .failed(.unconfirmed))
        #expect(LampRitualFlow.initialPhase(hasPendingRequest: false, isStorageBlocked: true) == .failed(.recoveryBlocked))
        #expect(LampRitualFlow.initialPhase(hasPendingRequest: false, isStorageBlocked: false) == .choosing)
    }

    @Test("Rub another needs a known, positive remaining count")
    func rubAnother() {
        #expect(LampRitualFlow.offersRubAnother(left: 2))
        #expect(!LampRitualFlow.offersRubAnother(left: 0))
        #expect(!LampRitualFlow.offersRubAnother(left: nil))
        #expect(LampRitualFlow.reduce(.result(outcome), .rubAnother) == .choosing)
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampRitualFlowTests`
Expected: the build fails with "cannot find 'LampRitualPhase' in scope".

- [ ] **Step 3: Implement**

```swift
import IronroadCore

public enum LampRitualPhase: Equatable, Sendable {
    case choosing
    case selected(Skill)
    case submitting(Skill)
    case revealing(LampRitualOutcome)
    case result(LampRitualOutcome)
    case failed(LampRitualFailure)
}

public enum LampRitualEvent: Equatable, Sendable {
    case select(Skill)
    case deselect
    case holdCompleted
    case confirmed(LampRitualOutcome)
    case failed(LampRitualFailure)
    case revealFinished
    case rubAnother
    case dismissFailure
}

/// The ritual's screen states. The spend itself lives in the book; this
/// only decides what the player sees, so a late or repeated event can never
/// move the screen somewhere that would invite a second spend.
public enum LampRitualFlow {
    public static func reduce(_ phase: LampRitualPhase, _ event: LampRitualEvent) -> LampRitualPhase {
        switch (phase, event) {
        case (.choosing, .select(let skill)), (.selected, .select(let skill)): .selected(skill)
        case (.selected, .deselect): .choosing
        case (.selected(let skill), .holdCompleted): .submitting(skill)
        case (.submitting, .confirmed(let outcome)), (.failed, .confirmed(let outcome)): .revealing(outcome)
        case (.submitting, .failed(let failure)), (.failed, .failed(let failure)): .failed(failure)
        case (.revealing(let outcome), .revealFinished): .result(outcome)
        case (.result, .rubAnother): .choosing
        case (.failed(let failure), .dismissFailure): failure.needsCheckResult ? phase : .choosing
        default: phase
        }
    }

    public static func initialPhase(hasPendingRequest: Bool, isStorageBlocked: Bool) -> LampRitualPhase {
        if isStorageBlocked { return .failed(.recoveryBlocked) }
        return hasPendingRequest ? .failed(.unconfirmed) : .choosing
    }

    public static func offersRubAnother(left: Int?) -> Bool { (left ?? 0) > 0 }
}
```

- [ ] **Step 4: Run to verify the tests pass**

Run: `cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch --filter LampRitualFlowTests`
Expected: 5 tests pass. Then run the whole suite with `./scripts/test.sh --scratch-path $S/swift-scratch`. Expected: exit 0.

- [ ] **Step 5: Commit**

```bash
cd $W && git add Apps/Shared/Orchestration/LampRitualFlow.swift Tests/IronroadAppOrchestrationTests/LampRitualFlowTests.swift
git commit -m "Add the lamp ritual flow reducer" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: Chooser, drawer and hold to rub on iPhone

**Files:**
- Create: `Apps/iOS/LampRitual/PhoneLampRitualScreen.swift`, the container. It owns the phase, quantity and hold gate, and reads the book and skills.
- Create: `Apps/iOS/LampRitual/PhoneLampRitualTile.swift`, with the skill tile and `PhoneLampRitualBarView`.
- Create: `Apps/iOS/LampRitual/PhoneLampRitualDrawer.swift`, with the drawer and `PhoneLampHoldButton`.
- Modify: `Apps/iOS/PhoneInventoryScreen.swift:172-178`. Replace `.sheet(item: $rubbingLamp)` with `.fullScreenCover(item: $rubbingLamp)` presenting `PhoneLampRitualScreen`.
- Modify: `Apps/iOS/PhoneLampSpendSheet.swift`. Delete `struct PhoneLampSpendSheet`, lines 1–136. Keep `PhoneLampRecoveryPanel`, which Inventory's recovery route still uses.
- Modify, DEBUG review mode only:
  - `Apps/Shared/SkillGridViewModel.swift`: add `#if DEBUG static func lampRitualReview() -> SkillGridViewModel`.
  - `Apps/iOS/IronroadApp.swift:90-96`: use it when `--ironroad-lamp-ritual-review` is present.
  - `Apps/iOS/PhoneRootScreen.swift:149` and `:159-171`: add the review book and review bag.
  - `Apps/iOS/PhoneLampSpendBook.swift`: add `#if DEBUG static func review(settings:)`.
- Test: `Tests/iOSUITests/IronroadLampRitualTests.swift` (XCTest)

**Interfaces:**
- Consumes:
  - `LampRitualBar.preview`, `LampRitualCopy`, `LampRitualQuantity`, `LampHoldGate` (including `confirm()`, added in Step 0 below), `LampRitualFlow`, `LampRitualPhase` and `LampRitualEvent`.
  - `PhoneLampSpendBook.spend(grade:skill:quantity:) async -> Bool` (true only when the spend was attempted; read `lastOutcome` / `lastFailure` only then), `lastOutcome` and `lastFailure`. `LampRitualFailure` also has `.checkNeedsWriteKey` (needs Check result; added after the first review).
  - `LampSpendPresentation.options` and `levelsAreLive`; `ItemArtwork(itemID:fit:)` from PR #280; `SkillIcon(skill:)`; `PhoneDestinationBackground`; `DiaryCelebrationHapticPlayer`.
- Produces: `PhoneLampRitualScreen(grade:held:skills:settings:book:onSpent:)`, the same parameters as the old sheet, so Inventory's call site changes by one modifier.
  - Accessibility identifiers:
    - `phone.lamp.ritual` (screen) and `phone.lamp.ritual.quantity.<n>` / `.more`
    - `phone.lamp.ritual.skill.<raw>` (tile) and `phone.lamp.ritual.drawer`
    - `phone.lamp.ritual.hold`, `phone.lamp.ritual.done` and `phone.lamp.loading` (kept)

- [ ] **Step 0: Add `LampHoldGate.confirm()` (amendment from the review of Tasks 1-5)**

The accessible Rub and the long-press gesture's own completion both need a latch that does not depend on the gate's clock. The gesture can report completion a few milliseconds before `systemUptime` reaches 1.0, and the accessible path has no hold at all. Add this to `Apps/Shared/Orchestration/LampHoldGate.swift`, with tests in `LampHoldGateTests`:

```swift
    /// Submission without a timed hold: the accessible Rub after its
    /// confirmation dialog, or the gesture system reporting a completed long
    /// press. Latches like `shouldSubmit`, so whichever path comes first wins.
    public mutating func confirm() -> Bool {
        guard !hasSubmitted else { return false }
        hasSubmitted = true
        return true
    }
```

```swift
    @Test("Confirming latches once and shares the latch with the timed hold")
    func confirm() {
        var gate = LampHoldGate()
        let first = gate.confirm()
        let second = gate.confirm()
        #expect(first)
        #expect(!second)
        gate.begin(at: 0)
        let timed = gate.shouldSubmit(at: 2)
        #expect(!timed)
        gate.reset()
        gate.begin(at: 0)
        let held = gate.shouldSubmit(at: 1)
        let late = gate.confirm()
        #expect(held)
        #expect(!late)
    }
```

Run `./scripts/test.sh --scratch-path $S/swift-scratch --filter LampHoldGateTests` (RED, then GREEN after adding `confirm()`), and commit it on its own before Step 1.

- [ ] **Step 1: Add the DEBUG review mode**

In `SkillGridViewModel.swift`, below `preview(kineticsBalance:)`:

```swift
    #if DEBUG
    /// The lamp ritual review: preview levels marked as freshly read, so the
    /// ritual's "levels are live" gate opens without a server.
    static func lampRitualReview() -> SkillGridViewModel {
        let model = preview(kineticsBalance: 8)
        model.lastSuccessfulReadStartedAt = .distantFuture
        return model
    }
    #endif
```

In `IronroadApp.swift`, inside the existing `#if DEBUG` block at lines 90–96, check first:

```swift
if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-lamp-ritual-review") {
    _viewModel = StateObject(wrappedValue: SkillGridViewModel.lampRitualReview())
} else if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-inventory-review") {
```

In `PhoneLampSpendBook.swift`, add the review factory at the end of the class. Its fake server pays 412 XP a lamp. Quads at level 27 crosses to 28; other skills stay at level 5.

```swift
    #if DEBUG
    static func review(settings: ConnectionSettings) -> PhoneLampSpendBook {
        settings.serverURLString = "https://lamp-review.invalid"
        settings.readKey = "review-read"
        settings.appWriteKey = "review-write"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lamp-review-\(UUID().uuidString)")
        return PhoneLampSpendBook(settings: settings, storage: .init(directory: directory)) { _, _, _, request in
            try await Task.sleep(for: .milliseconds(400))
            let crosses = request.skill == .quads
            return LampSpendResponse(requestID: request.requestID, itemID: request.itemID, skill: request.skill,
                quantity: request.quantity, xpByLamp: Array(repeating: 412, count: request.quantity),
                levelBefore: crosses ? 27 : 5, levelAfter: crosses ? 28 : 5,
                bag: .init(stacks: [], worn: [], coins: 0), duplicate: false)
        }
    }
    #endif
```

In `PhoneRootScreen.swift`, replace line 149:

```swift
        #if DEBUG
        if !runsLiveRefreshes, CommandLine.arguments.contains("--ironroad-lamp-ritual-review") {
            _lampSpends = StateObject(wrappedValue: PhoneLampSpendBook.review(settings: settings))
        } else {
            _lampSpends = StateObject(wrappedValue: PhoneLampSpendBook(settings: settings))
        }
        #else
        _lampSpends = StateObject(wrappedValue: PhoneLampSpendBook(settings: settings))
        #endif
```

In the same file, in the inventory-review branch at lines 159–171, give the review bag lamps:

```swift
            _bagStore = StateObject(wrappedValue: PhoneBagStore.preview(items:
                CommandLine.arguments.contains("--ironroad-lamp-ritual-review")
                    ? [ItemStack(itemID: LampGrade.lesser.itemID, quantity: 3),
                       ItemStack(itemID: LampGrade.greater.itemID, quantity: 5)] : []))
```

- [ ] **Step 2: Write the failing UI test**

```swift
import XCTest

final class IronroadLampRitualTests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-lamp-ritual-review",
                               "--ironroad-demo-inventory"]
        app.launch()
        return app
    }

    private func openRitual(_ app: XCUIApplication) {
        let slot = app.descendants(matching: .any).matching(identifier: "phone.inventory.slot.0").firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 10))
        slot.tap()
        app.buttons["phone.inventory.menu.rub"].tap()
        XCTAssertTrue(app.otherElements["phone.lamp.ritual"].waitForExistence(timeout: 5))
    }

    func testEarlyReleaseSpendsNothingAndAFullHoldShowsTheResult() {
        let app = launch()
        openRitual(app)
        let tile = app.buttons["phone.lamp.ritual.skill.quads"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        let hold = app.buttons["phone.lamp.ritual.hold"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        hold.press(forDuration: 0.3)
        XCTAssertFalse(app.otherElements["phone.lamp.ritual.result"].waitForExistence(timeout: 2))
        hold.press(forDuration: 1.4)
        XCTAssertTrue(app.otherElements["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
    }

    func testMenuKeepsRubExamineCancel() {
        let app = launch()
        let slot = app.descendants(matching: .any).matching(identifier: "phone.inventory.slot.0").firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 10))
        slot.tap()
        XCTAssertTrue(app.buttons["phone.inventory.menu.rub"].exists)
        XCTAssertTrue(app.buttons["phone.inventory.menu.examine"].exists)
        XCTAssertTrue(app.buttons["phone.inventory.menu.cancel"].exists)
        XCTAssertFalse(app.buttons["phone.inventory.menu.drop"].exists)
    }
}
```

If slot 0 is not the lamp under this fixture, find the lamp slot's index from the review layout (`InventoryArrangement`) and use that index. Do not add a new identifier for it.

- [ ] **Step 3: Run to verify the test fails**

```bash
cd $W && scripts/regenerate-project.sh && xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath $DD -clonedSourcePackagesDirPath $SPM -only-testing:IronroadUITests/IronroadLampRitualTests
```

Expected: `testEarlyRelease…` fails at `phone.lamp.ritual` (the old sheet is still presented). `testMenuKeepsRubExamineCancel` passes.

- [ ] **Step 4: Write `PhoneLampRitualTile.swift`**

```swift
import IronroadCore
import SwiftUI

/// Green progress, then the lamp's gold contribution ending in a glowing
/// marker. The marker is drawn at least 3 pt wide so a 2% gain is visible;
/// the slice's own width is never inflated.
struct PhoneLampRitualBarView: View {
    let bar: LampRitualBar
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(IronroadStyle.phoneBevelDark)
                Capsule().fill(Color(red: 0.43, green: 0.54, blue: 0.23)).frame(width: width * bar.current)
                if bar.gain > 0 {
                    Rectangle().fill(IronroadStyle.figure)
                        .frame(width: width * bar.gain)
                        .offset(x: width * bar.current)
                    Capsule().fill(IronroadStyle.figure)
                        .frame(width: 3, height: height + 4)
                        .shadow(color: IronroadStyle.figure, radius: 4)
                        .offset(x: min(width - 3, width * (bar.current + bar.gain) - 1.5))
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct PhoneLampRitualTile: View {
    let option: LampSpendPresentation.SkillOption
    let bar: LampRitualBar
    let isSelected: Bool
    let isDimmed: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: 4) {
                Text(option.skill.displayName).font(IronroadStyle.gameFont(size: 15)).lineLimit(1).minimumScaleFactor(0.7)
                HStack {
                    SkillIcon(skill: option.skill).frame(width: 30, height: 30)
                    Spacer(minLength: 2)
                    Text(option.level.map(String.init) ?? "–").font(IronroadStyle.gameFont(size: 22))
                        .foregroundStyle(IronroadStyle.figure)
                }
                PhoneLampRitualBarView(bar: bar)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(RoundedRectangle(cornerRadius: 8).fill(LinearGradient(
                colors: [Color(red: 0.16, green: 0.14, blue: 0.09), IronroadStyle.phoneBevelDark],
                startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? IronroadStyle.figure : IronroadStyle.phoneBronze,
                                                              lineWidth: isSelected ? 2 : 1))
            .overlay(alignment: .top) {
                if bar.crossesLevel {
                    Text(LampRitualCopy.levelUpBadge).font(IronroadStyle.gameFont(size: 11))
                        .padding(.horizontal, 5).background(IronroadStyle.figure, in: RoundedRectangle(cornerRadius: 3))
                        .foregroundStyle(IronroadStyle.background).offset(y: -7)
                }
            }
            .opacity(isDimmed ? 0.4 : (option.isAvailable ? 1 : 0.5))
        }
        .buttonStyle(.plain)
        .disabled(!option.isAvailable)
        .accessibilityLabel("\(option.skill.displayName), level \(option.level.map(String.init) ?? "unknown")")
        .accessibilityValue(option.preview.map { LampRitualCopy.gain($0.xp) + ($0.levelAfter > $0.levelBefore ? ", reaches level \($0.levelAfter)" : "") } ?? option.detail)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("phone.lamp.ritual.skill.\(option.skill.rawValue)")
    }
}
```

- [ ] **Step 5: Write `PhoneLampRitualDrawer.swift`**

```swift
import IronroadCore
import SwiftUI

/// Press and hold for one second. `onLongPressGesture` cancels on release or
/// drag-off; `LampHoldGate` latches so the spend is requested once.
struct PhoneLampHoldButton: View {
    let skillName: String
    let quantity: Int
    let onSubmit: () -> Void
    @State private var gate = LampHoldGate()
    @State private var pressing = false
    @State private var haptics: Task<Void, Never>?
    @State private var confirmsAccessibly = false
    private let player = DiaryCelebrationHapticPlayer()

    var body: some View {
        TimelineView(.animation(paused: !pressing)) { context in
            let progress = gate.progress(at: ProcessInfo.processInfo.systemUptime)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(red: 0.23, green: 0.18, blue: 0.10))
                GeometryReader { proxy in
                    Capsule().fill(LinearGradient(colors: [Color(red: 0.95, green: 0.66, blue: 0.23), IronroadStyle.figure],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(width: proxy.size.width * progress)
                }
                Text(LampRitualCopy.holdToRub).font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(progress > 0.5 ? IronroadStyle.background : IronroadStyle.cream)
                    .frame(maxWidth: .infinity)
            }
            .frame(height: 56)
            .clipShape(Capsule())
            .onChange(of: context.date) { _, _ in
                if gate.shouldSubmit(at: ProcessInfo.processInfo.systemUptime) { finish() }
            }
        }
        .contentShape(Capsule())
        .onLongPressGesture(minimumDuration: LampHoldGate.duration, maximumDistance: 24, perform: {
            if gate.confirm() { finish() }
        }, onPressingChanged: { isPressing in
            pressing = isPressing
            if isPressing {
                gate.begin(at: ProcessInfo.processInfo.systemUptime)
                player.start()
                haptics = Task { @MainActor in
                    for step in 1...3 {
                        try? await Task.sleep(for: .milliseconds(250))
                        guard !Task.isCancelled else { return }
                        player.playSingleTap(intensity: 0.3 + 0.2 * Float(step))
                    }
                }
            } else {
                haptics?.cancel()
                gate.cancel()
            }
        })
        .accessibilityElement()
        .accessibilityLabel(LampRitualCopy.holdToRub)
        .accessibilityHint("Rubs \(quantity == 1 ? "one lamp" : "\(quantity) lamps") on \(skillName)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { confirmsAccessibly = true }
        .accessibilityAction(named: LampRitualCopy.accessibleRub) { confirmsAccessibly = true }
        .confirmationDialog("\(LampRitualCopy.accessibleRub) \(quantity == 1 ? "one lamp" : "\(quantity) lamps") on \(skillName)?",
                            isPresented: $confirmsAccessibly, titleVisibility: .visible) {
            Button(LampRitualCopy.accessibleRub) { if gate.confirm() { finish() } }
            Button("Cancel", role: .cancel) {}
        }
        .accessibilityIdentifier("phone.lamp.ritual.hold")
        .onDisappear { haptics?.cancel(); gate.cancel(); player.shutdown() }
    }

    private func finish() {
        haptics?.cancel()
        pressing = false
        onSubmit()
    }
}

struct PhoneLampRitualDrawer: View {
    let option: LampSpendPresentation.SkillOption
    let bar: LampRitualBar
    let grade: LampGrade
    let quantity: Int
    let onSubmit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                SkillIcon(skill: option.skill).frame(width: 30, height: 30)
                Text(option.skill.displayName).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure)
            }
            if let preview = option.preview {
                Text(LampRitualCopy.drawerLine(grade: grade, quantity: quantity, outcome: preview)).font(.subheadline)
            }
            PhoneLampRitualBarView(bar: bar, height: 12)
            HStack {
                Text("Level \(option.level ?? 0)")
                Spacer()
                Text("Level \((option.level ?? 0) + 1)\(bar.crossesLevel ? " ✦" : "")")
                    .foregroundStyle(bar.crossesLevel ? IronroadStyle.figure : IronroadStyle.muted)
            }
            .font(.caption).foregroundStyle(IronroadStyle.muted)
            PhoneLampHoldButton(skillName: option.skill.displayName, quantity: quantity, onSubmit: onSubmit)
                .id("\(option.skill.rawValue)-\(quantity)")
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.13, green: 0.11, blue: 0.07).opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(IronroadStyle.phoneBronze))
        .accessibilityIdentifier("phone.lamp.ritual.drawer")
    }
}
```

`.id("\(skill)-\(quantity)")` rebuilds the hold button when the selection or the quantity changes, so any hold progress resets, as the spec requires.

- [ ] **Step 6: Write `PhoneLampRitualScreen.swift` (chooser and drawer; Task 7 fills in the reveal and result)**

```swift
import IronroadCore
import SwiftUI

struct PhoneLampRitualScreen: View {
    let grade: LampGrade
    let held: Int
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var book: PhoneLampSpendBook
    let onSpent: @MainActor () async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: LampRitualPhase = .choosing
    @State private var quantity = 1
    @State private var showsMore = false
    @State private var levelsNeededSince = Date()

    private var totals: [Skill: Double] {
        Dictionary(uniqueKeysWithValues: skills.snapshots.map { ($0.skill, $0.totalXP) })
    }
    private var levelsAreLive: Bool {
        LampSpendPresentation.levelsAreLive(lastReadStartedAt: skills.lastSuccessfulReadStartedAt, neededSince: levelsNeededSince)
    }
    private var options: [LampSpendPresentation.SkillOption] {
        guard levelsAreLive else { return [] }
        return LampSpendPresentation.options(grade: grade, quantity: quantity, totalXPBySkill: totals)
    }
    private func bar(_ option: LampSpendPresentation.SkillOption) -> LampRitualBar {
        LampRitualBar.preview(totalXP: totals[option.skill] ?? 0, outcome: option.preview)
    }
    private var selectedSkill: Skill? {
        if case .selected(let skill) = phase { return skill }
        return nil
    }

    var body: some View {
        ZStack {
            PhoneDestinationBackground()
            content
        }
        .overlay(alignment: .topTrailing) {
            Button("Done") { dismiss() }
                .font(.headline).padding(.horizontal, 14).frame(minWidth: 44, minHeight: 44)
                .background(Capsule().fill(Color(white: 0.17)))
                .padding(.trailing, 16).padding(.top, 8)
                .accessibilityIdentifier("phone.lamp.ritual.done")
        }
        .foregroundStyle(IronroadStyle.cream)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.lamp.ritual")
        .task {
            book.reload()
            phase = LampRitualFlow.initialPhase(hasPendingRequest: book.pendingRequest != nil,
                                                isStorageBlocked: book.isStorageBlocked)
            levelsNeededSince = Date()
            await skills.refresh()
        }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .choosing, .selected, .submitting:
            chooser
        case .revealing(let outcome), .result(let outcome):
            Text(LampRitualCopy.gain(outcome.xp)).accessibilityIdentifier("phone.lamp.ritual.result") // Task 7 replaces this
        case .failed(let failure):
            Text(failure.message).padding() // Task 8 replaces this
        }
    }

    private var chooser: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text(LampSpendPresentation.lampName(grade)).font(IronroadStyle.gameFont(size: 20))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
                ZStack {
                    Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.91, blue: 0.63).opacity(0.45), .clear],
                                                 center: .center, startRadius: 0, endRadius: 150))
                        .frame(width: 300, height: 300)
                    ItemArtwork(itemID: grade.itemID, fit: .slot)
                        .frame(width: 260, height: 170)
                        .rotationEffect(.degrees(selectedSkill == nil ? 0 : -6))
                }
                .frame(height: 210)
                quantityChips
                Text(LampRitualCopy.prompt).font(IronroadStyle.gameFont(size: 22))
                Text(LampRitualCopy.promptDetail(quantity: quantity)).font(.footnote).foregroundStyle(IronroadStyle.muted)
                grid
            }
            .padding(.horizontal, 16)
            .padding(.bottom, selectedSkill == nil ? 24 : 300)
        }
        .overlay(alignment: .bottom) {
            if let skill = selectedSkill, let option = options.first(where: { $0.skill == skill }) {
                PhoneLampRitualDrawer(option: option, bar: bar(option), grade: grade, quantity: quantity) {
                    submit(skill)
                }
                .padding(12)
                .transition(.move(edge: .bottom))
            }
        }
    }

    private var quantityChips: some View {
        HStack(spacing: 8) {
            ForEach(LampRitualQuantity.chips(held: held), id: \.self) { count in
                chip("×\(count)", selected: quantity == count && !showsMore) { quantity = count; showsMore = false }
                    .accessibilityIdentifier("phone.lamp.ritual.quantity.\(count)")
            }
            if LampRitualQuantity.offersMore(held: held), let range = LampSpendPresentation.quantityRange(held: held) {
                if showsMore {
                    Stepper(value: $quantity, in: 4...range.upperBound) { Text("×\(quantity)").monospacedDigit() }
                        .frame(maxWidth: 170)
                } else {
                    chip(LampRitualCopy.more, selected: false) { quantity = 4; showsMore = true }
                        .accessibilityIdentifier("phone.lamp.ritual.quantity.more")
                }
            }
        }
        .disabled(phase.isSubmitting)
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(IronroadStyle.gameFont(size: 17)).padding(.horizontal, 14).frame(minHeight: 44)
                .background(Capsule().fill(selected ? IronroadStyle.figure : Color(white: 0.1)))
                .foregroundStyle(selected ? IronroadStyle.background : IronroadStyle.muted)
                .overlay(Capsule().stroke(IronroadStyle.phoneBronze))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var grid: some View {
        if levelsAreLive {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(options) { option in
                    PhoneLampRitualTile(option: option, bar: bar(option), isSelected: selectedSkill == option.skill,
                                        isDimmed: selectedSkill != nil && selectedSkill != option.skill) {
                        phase = LampRitualFlow.reduce(phase, .select(option.skill))
                    }
                }
            }
        } else if skills.isLoading || skills.errorMessage == nil {
            ProgressView(LampSpendPresentation.levelsLoading).accessibilityIdentifier("phone.lamp.loading")
        } else {
            VStack {
                Text(LampSpendPresentation.levelsUnavailable)
                Button(LampSpendPresentation.retryLevels) { Task { await skills.refresh() } }.frame(minHeight: 44)
            }
        }
    }

    private func submit(_ skill: Skill) {
        let next = LampRitualFlow.reduce(phase, .holdCompleted)
        guard next != phase else { return }
        phase = next
        Task {
            guard await book.spend(grade: grade, skill: skill, quantity: quantity) else {
                phase = LampRitualFlow.initialPhase(hasPendingRequest: book.pendingRequest != nil,
                                                    isStorageBlocked: book.isStorageBlocked)
                return
            }
            if let outcome = book.lastOutcome {
                phase = LampRitualFlow.reduce(phase, .confirmed(outcome))
            } else {
                phase = LampRitualFlow.reduce(phase, .failed(book.lastFailure ?? .unconfirmed))
            }
            levelsNeededSince = Date()
            await onSpent()
        }
    }
}

private extension LampRitualPhase {
    var isSubmitting: Bool { if case .submitting = self { return true }; return false }
}
```

The `submit` task is owned by the view and continues if the view goes away. The spend itself lives in the book, which outlives the screen (it is owned by `PhoneRootScreen`), so a dismissed screen cannot lose the pending request. Reopening shows Check result through `initialPhase`.

In `PhoneInventoryScreen.swift`, replace lines 172–178:

```swift
        .fullScreenCover(item: $rubbingLamp) { selection in
            if let grade = LampGrade(itemID: selection.stack.itemID) {
                PhoneLampRitualScreen(grade: grade,
                                      held: bagItems.first { $0.itemID == grade.itemID }?.quantity ?? 0,
                                      skills: skills, settings: settings, book: lampSpends, onSpent: onBagChanged)
            }
        }
```

Delete `struct PhoneLampSpendSheet` from `Apps/iOS/PhoneLampSpendSheet.swift` and keep `PhoneLampRecoveryPanel`. Then run `grep -rn "PhoneLampSpendSheet(" Apps AppsTests Tests`. Expected: no matches.

- [ ] **Step 7: Run the UI test and the lamp unit suites**

Run the Step 3 command, then the iOS unit command with `-only-testing:IronroadTests/PhoneLampSpendRecoveryTests -only-testing:IronroadTests/PhoneLampRitualBookTests -only-testing:IronroadTests/PhoneBagItemMenuTests`.
Expected: both UI tests pass and all unit tests pass.

- [ ] **Step 8: Commit**

```bash
cd $W && git add Apps/iOS/LampRitual Apps/iOS/PhoneInventoryScreen.swift Apps/iOS/PhoneLampSpendSheet.swift Apps/iOS/PhoneLampSpendBook.swift Apps/iOS/PhoneRootScreen.swift Apps/iOS/IronroadApp.swift Apps/Shared/SkillGridViewModel.swift Tests/iOSUITests/IronroadLampRitualTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Replace the lamp sheet with the ritual chooser and hold to rub" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: Light reveal, result card and Rub another

**Files:**
- Create: `Apps/iOS/LampRitual/PhoneLampRitualReveal.swift`, with `PhoneLampRitualLight` (rays, motes, static Reduce Motion glow) and `PhoneLampRitualReveal`.
- Create: `Apps/iOS/LampRitual/PhoneLampRitualResult.swift`
- Modify: `Apps/iOS/LampRitual/PhoneLampRitualScreen.swift`, the `content` switch.
- Test: `Tests/iOSUITests/IronroadLampRitualTests.swift`, which gets a new test.

**Interfaces:**
- Consumes:
  - `LampRitualOutcome`, `LampRitualCopy`, `LampRitualFlow.offersRubAnother(left:)` and `LampRitualBar.preview(totalXP:outcome: nil)` for the fresh bar.
  - `PhoneLevelUpSequence.Gain(skill:before:after:).congratulations` for the established level-up wording.
  - `DiaryCelebrationHapticPlayer.playSingleTap(intensity:)`.
- Produces the accessibility identifiers `phone.lamp.ritual.reveal`, `phone.lamp.ritual.result`, `phone.lamp.ritual.rub-another` and `phone.lamp.ritual.back`.

- [ ] **Step 1: Write the failing UI test** (add to `IronroadLampRitualTests`)

```swift
    func testResultOffersRubAnotherWhichReturnsToTheChooserAtQuantityOne() {
        let app = launch()
        openRitual(app)
        app.buttons["phone.lamp.ritual.quantity.2"].tap()
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        app.buttons["phone.lamp.ritual.hold"].press(forDuration: 1.4)
        let reveal = app.descendants(matching: .any)["phone.lamp.ritual.reveal"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 8))
        reveal.tap()
        XCTAssertTrue(app.otherElements["phone.lamp.ritual.result"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Quads level 28!"].exists)
        let again = app.buttons["phone.lamp.ritual.rub-another"]
        XCTAssertTrue(again.waitForExistence(timeout: 4))
        again.tap()
        XCTAssertTrue(app.buttons["phone.lamp.ritual.quantity.1"].isSelected)
    }
```

The review bag is static, so the remaining count after a spend is still the preview's count. That is acceptable for this test. Live counts come from `onBagChanged` in real use.

- [ ] **Step 2: Run to verify failure**

Run the UI command with `-only-testing:IronroadUITests/IronroadLampRitualTests/testResultOffersRubAnotherWhichReturnsToTheChooserAtQuantityOne`.
Expected: FAIL at `phone.lamp.ritual.reveal`.

- [ ] **Step 3: Write `PhoneLampRitualReveal.swift`**

```swift
import IronroadCore
import SwiftUI

/// White-gold light with amber falloff, the colours of the approved casket
/// reveal. Reduce Motion gets a separate static glow, not a frozen frame of
/// the animated one.
struct PhoneLampRitualLight: View {
    let reduceMotion: Bool

    var body: some View {
        if reduceMotion {
            RadialGradient(colors: [Color(red: 1, green: 0.96, blue: 0.84), Color(red: 1, green: 0.84, blue: 0.42),
                                    Color(red: 0.69, green: 0.42, blue: 0.11), .clear],
                           center: UnitPoint(x: 0.5, y: 0.3), startRadius: 0, endRadius: 520)
        } else {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                Canvas { canvas, size in
                    let source = CGPoint(x: size.width / 2, y: size.height * 0.29)
                    let target = CGPoint(x: size.width / 2, y: size.height * 0.78)
                    canvas.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                        Gradient(colors: [Color(red: 1, green: 0.96, blue: 0.84), Color(red: 1, green: 0.84, blue: 0.42),
                                          Color(red: 0.69, green: 0.42, blue: 0.11).opacity(0.8), .clear]),
                        center: source, startRadius: 0, endRadius: size.height * 0.6))
                    for ray in 0..<14 {
                        let angle = Double(ray) / 14 * 2 * .pi + t * 0.15
                        var path = Path()
                        path.move(to: source)
                        path.addLine(to: CGPoint(x: source.x + cos(angle - 0.05) * 700, y: source.y + sin(angle - 0.05) * 700))
                        path.addLine(to: CGPoint(x: source.x + cos(angle + 0.05) * 700, y: source.y + sin(angle + 0.05) * 700))
                        canvas.fill(path, with: .color(Color(red: 1, green: 0.96, blue: 0.84).opacity(0.12)))
                    }
                    for mote in 0..<24 {
                        let phase = (t * 0.45 + Double(mote) / 24).truncatingRemainder(dividingBy: 1)
                        let sway = sin(Double(mote) * 1.7 + t) * 30 * (1 - phase)
                        let point = CGPoint(x: source.x + (target.x - source.x) * phase + sway,
                                            y: source.y + (target.y - source.y) * phase)
                        let radius = 4 * (1 - phase * 0.6)
                        canvas.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
                                    with: .color(Color(red: 1, green: 0.97, blue: 0.86).opacity(1 - phase * 0.7)))
                    }
                }
            }
        }
    }
}

struct PhoneLampRitualReveal: View {
    let outcome: LampRitualOutcome
    let grade: LampGrade
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shownXP = 0
    private let player = DiaryCelebrationHapticPlayer()

    var body: some View {
        ZStack {
            PhoneLampRitualLight(reduceMotion: reduceMotion).ignoresSafeArea()
            VStack(spacing: 24) {
                ItemArtwork(itemID: grade.itemID, fit: .slot).frame(width: 220, height: 150).padding(.top, 120)
                Text(LampRitualCopy.gain(reduceMotion ? outcome.xp : shownXP))
                    .font(IronroadStyle.gameFont(size: 48)).foregroundStyle(Color(red: 1, green: 0.97, blue: 0.86))
                    .shadow(color: IronroadStyle.figure, radius: 12)
                    .contentTransition(.numericText(value: Double(shownXP)))
                Spacer()
                SkillIcon(skill: outcome.skill).frame(width: 56, height: 56).padding(.bottom, 90)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(outcome.skill.displayName) \(LampRitualCopy.gain(outcome.xp))")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("phone.lamp.ritual.reveal")
        .task {
            player.start()
            player.playSingleTap(intensity: 1)
            if !reduceMotion { withAnimation(.easeOut(duration: 1.6)) { shownXP = outcome.xp } }
            try? await Task.sleep(for: .seconds(reduceMotion ? 1 : 2))
            finish()
        }
        .onDisappear { player.shutdown() }
    }
}
```

`finish` can be called twice, by the tap and by the timer. That is safe because `LampRitualFlow.reduce(.result, .revealFinished)` returns `.result` unchanged.

- [ ] **Step 4: Write `PhoneLampRitualResult.swift`**

```swift
import IronroadCore
import SwiftUI

struct PhoneLampRitualResult: View {
    let outcome: LampRitualOutcome
    let freshBar: LampRitualBar?
    let left: Int?
    let rubAnother: () -> Void
    let back: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            SkillIcon(skill: outcome.skill).frame(width: 84, height: 84)
                .shadow(color: IronroadStyle.figure.opacity(0.6), radius: 14).padding(.top, 110)
            if outcome.duplicate {
                Text(LampRitualCopy.earlierRubConfirmed).font(.subheadline).foregroundStyle(IronroadStyle.muted)
            }
            Text(LampRitualCopy.resultHeadline(skill: outcome.skill, levelBefore: outcome.levelBefore, levelAfter: outcome.levelAfter))
                .font(IronroadStyle.gameFont(size: 28)).foregroundStyle(IronroadStyle.figure)
            Text(LampRitualCopy.gain(outcome.xp)).font(IronroadStyle.gameFont(size: 44))
            if outcome.crossedLevel, !outcome.duplicate {
                Text(PhoneLevelUpSequence.Gain(skill: outcome.skill, before: outcome.levelBefore, after: outcome.levelAfter).congratulations)
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(IronroadStyle.muted)
            }
            if let freshBar {
                PhoneLampRitualBarView(bar: freshBar, height: 12).padding(.horizontal, 24)
                HStack { Text("Level \(outcome.levelAfter)"); Spacer(); Text("Level \(outcome.levelAfter + 1)") }
                    .font(.caption).foregroundStyle(IronroadStyle.muted).padding(.horizontal, 24)
            }
            Spacer()
            if LampRitualFlow.offersRubAnother(left: left), let left {
                Button(LampRitualCopy.rubAnother(left: left), action: rubAnother)
                    .buttonStyle(PhoneLampRitualPrimaryButtonStyle())
                    .accessibilityIdentifier("phone.lamp.ritual.rub-another")
            }
            Button(LampRitualCopy.backToInventory, action: back)
                .buttonStyle(PhoneLampRitualSecondaryButtonStyle())
                .accessibilityIdentifier("phone.lamp.ritual.back")
        }
        .padding(.horizontal, 16).padding(.bottom, 24)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.lamp.ritual.result")
    }
}

struct PhoneLampRitualPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(IronroadStyle.gameFont(size: 20)).frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(LinearGradient(colors: [Color(red: 0.95, green: 0.66, blue: 0.23), IronroadStyle.figure],
                                                      startPoint: .leading, endPoint: .trailing)))
            .foregroundStyle(IronroadStyle.background).opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct PhoneLampRitualSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(IronroadStyle.gameFont(size: 20)).frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(Color(white: 0.17))).foregroundStyle(IronroadStyle.cream)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
```

- [ ] **Step 5: Wire them into `PhoneLampRitualScreen.content`**

Replace the `.revealing` / `.result` case:

```swift
        case .revealing(let outcome):
            PhoneLampRitualReveal(outcome: outcome, grade: grade) {
                phase = LampRitualFlow.reduce(phase, .revealFinished)
            }
        case .result(let outcome):
            PhoneLampRitualResult(
                outcome: outcome,
                freshBar: levelsAreLive ? totals[outcome.skill].map { LampRitualBar.preview(totalXP: $0, outcome: nil) } : nil,
                left: held > 0 ? held : nil,
                rubAnother: {
                    quantity = 1
                    showsMore = false
                    phase = LampRitualFlow.reduce(phase, .rubAnother)
                    if options.first(where: { $0.skill == outcome.skill })?.isAvailable == true {
                        phase = LampRitualFlow.reduce(phase, .select(outcome.skill))
                    }
                },
                back: { dismiss() })
```

Inventory passes `held` from `bagItems`, which `onBagChanged` refreshes, so a re-rendered result shows the fresh remaining count. When that count is 0, `offersRubAnother` hides the button.

- [ ] **Step 6: Run the UI tests**

Run the UI command with `-only-testing:IronroadUITests/IronroadLampRitualTests`.
Expected: all 3 tests pass.

- [ ] **Step 7: Commit**

```bash
cd $W && git add Apps/iOS/LampRitual Tests/iOSUITests/IronroadLampRitualTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Add the lamp light reveal and result card" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 8: Failure, pending and recovery states inside the ritual

**Files:**
- Create: `Apps/iOS/LampRitual/PhoneLampRitualFailure.swift`
- Modify: `Apps/iOS/LampRitual/PhoneLampRitualScreen.swift`. Change the `.failed` case, and show a pending halo while `.submitting`.
- Modify: `Apps/iOS/PhoneLampSpendBook.swift`. Add `#if DEBUG` launch-environment control of the review server, to force a lost reply.
- Test: `Tests/iOSUITests/IronroadLampRitualTests.swift`

**Interfaces:**
- Consumes: `LampRitualFailure.message` and `needsCheckResult`; `PhoneLampSpendBook.retry()`, `reload()`, `lastOutcome` and `lastFailure`; `PhoneLampRecoveryPanel` is not reused here, by design.
- Produces the accessibility identifiers `phone.lamp.ritual.failure`, `phone.lamp.ritual.check-result`, `phone.lamp.ritual.try-again` and `phone.lamp.ritual.pending`.

- [ ] **Step 1: Make the review server able to lose its first reply**

In `PhoneLampSpendBook.review(settings:)`, before the closure, read the environment. Inside the closure, fail the first send once when it is set. The fake server keeps no stock, so the retried request returns the same response, as the real server's replay would.

```swift
        let losesFirstReply = ProcessInfo.processInfo.environment["IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY"] == "1"
        let lost = LockIsolated(false)
```

Inside the closure, before the `return`:

```swift
            if losesFirstReply, !lost.value { lost.setValue(true); throw SkillsAPIError.transport }
```

If `LockIsolated` does not exist in the project, use a small `final class LostReplyFlag: @unchecked Sendable { var value = false }`, declared `#if DEBUG` in the same file. The closure runs on the main actor, so no lock is needed.

- [ ] **Step 2: Write the failing UI test**

```swift
    func testALostReplyShowsCheckResultAndCheckingConfirmsTheSameRub() {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-lamp-ritual-review",
                               "--ironroad-demo-inventory"]
        app.launchEnvironment["IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY"] = "1"
        app.launch()
        openRitual(app)
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        app.buttons["phone.lamp.ritual.hold"].press(forDuration: 1.4)
        let check = app.buttons["phone.lamp.ritual.check-result"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["phone.lamp.ritual.skill.quads"].exists)
        app.buttons["phone.lamp.ritual.done"].tap()
        openRitual(app)
        XCTAssertTrue(check.waitForExistence(timeout: 5))
        check.tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.reveal"].waitForExistence(timeout: 8))
    }
```

- [ ] **Step 3: Run to verify failure**

Run the UI command with `-only-testing:IronroadUITests/IronroadLampRitualTests/testALostReplyShowsCheckResultAndCheckingConfirmsTheSameRub`.
Expected: FAIL at `phone.lamp.ritual.check-result`.

- [ ] **Step 4: Write `PhoneLampRitualFailure.swift`**

```swift
import IronroadCore
import SwiftUI

struct PhoneLampRitualFailureView: View {
    let failure: LampRitualFailure
    let isWorking: Bool
    let checkResult: () -> Void
    let reloadRecovery: () -> Void
    let tryAgain: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Text(failure.message).font(.body).multilineTextAlignment(.center)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 14).stroke(IronroadStyle.phoneBronze, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            switch failure {
            case .unconfirmed, .checkNeedsWriteKey:
                Button(LampRitualCopy.checkResult, action: checkResult)
                    .buttonStyle(PhoneLampRitualPrimaryButtonStyle()).disabled(isWorking)
                    .accessibilityIdentifier("phone.lamp.ritual.check-result")
            case .recoveryBlocked:
                Button(LampSpendPresentation.retryLevels, action: reloadRecovery)
                    .buttonStyle(PhoneLampRitualPrimaryButtonStyle())
                    .accessibilityIdentifier("phone.lamp.ritual.check-result")
            case .notSent, .refused, .writeKeyMissing:
                Button(LampRitualCopy.tryAgain, action: tryAgain)
                    .buttonStyle(PhoneLampRitualPrimaryButtonStyle())
                    .accessibilityIdentifier("phone.lamp.ritual.try-again")
            }
            if isWorking { ProgressView(LampRitualCopy.pending) }
        }
        .padding(.horizontal, 24).padding(.top, 160)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.lamp.ritual.failure")
    }
}
```

- [ ] **Step 5: Wire it in `PhoneLampRitualScreen`**

Replace the `.failed` case:

```swift
        case .failed(let failure):
            PhoneLampRitualFailureView(
                failure: failure, isWorking: book.isSpending,
                checkResult: {
                    Task {
                        guard await book.retry() else { return }
                        if let outcome = book.lastOutcome {
                            phase = LampRitualFlow.reduce(phase, .confirmed(outcome))
                        } else if let next = book.lastFailure {
                            phase = LampRitualFlow.reduce(phase, .failed(next))
                        }
                        levelsNeededSince = Date()
                        await onSpent()
                    }
                },
                reloadRecovery: {
                    book.reload()
                    phase = LampRitualFlow.initialPhase(hasPendingRequest: book.pendingRequest != nil,
                                                        isStorageBlocked: book.isStorageBlocked)
                },
                tryAgain: { phase = LampRitualFlow.reduce(phase, .dismissFailure) })
```

In `chooser`, while `phase` is `.submitting`, add a pending overlay above the grid. It is a gentle halo only. Success haptics and XP wait for confirmation.

```swift
        .overlay {
            if phase.isSubmitting {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    ProgressView(LampRitualCopy.pending).tint(IronroadStyle.figure)
                }
                .accessibilityIdentifier("phone.lamp.ritual.pending")
            }
        }
```

A refusal re-reads skills before the next choice: `submit` already sets `levelsNeededSince` and calls `onSpent()` after every attempt.

- [ ] **Step 6: Run the lamp UI and unit suites**

Run the UI command with `-only-testing:IronroadUITests/IronroadLampRitualTests` and the iOS unit command with `-only-testing:IronroadTests/PhoneLampSpendRecoveryTests -only-testing:IronroadTests/PhoneLampRitualBookTests`.
Expected: all pass.

- [ ] **Step 7: Commit**

```bash
cd $W && git add Apps/iOS/LampRitual Apps/iOS/PhoneLampSpendBook.swift Tests/iOSUITests/IronroadLampRitualTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Show pending, failure and Check result states in the lamp ritual" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 9: Release note, native captures and branch verification

**Files:**
- Modify: `Apps/Shared/releases.json`
- Create: `design/reviews/<London date>-lamp-ritual-native/README.md`, plus PNG captures. These go in `design/reviews/`, not `design/concepts/`, so no prompt sidecars are needed. Name the folder with the London date on which the captures are taken.

- [ ] **Step 1: Add the release note**

Read `Apps/Shared/releases.json` and the "Release log" rules in `CLAUDE.md`. Add the following to today's London-dated entry, creating the entry at the top if needed:

`"Rubbing a lamp is now a ritual: pick a skill, hold to rub and watch the light pour in."`

It must be 100 characters or fewer. Count them, and shorten the line if it is over.

- [ ] **Step 2: Capture every state natively**

Launch the review mode in the simulator. Capture the chooser, the selected drawer, the hold in progress, the pending state, the reveal, the result, the failure with Check result, and Reduce Motion (Settings → Accessibility → Motion) on the reveal. Save the PNGs and a README listing each one in the review folder.

```bash
xcrun simctl launch booted uk.co.ollie.ironroad --ironroad-ui-smoke --ironroad-inventory-review --ironroad-lamp-ritual-review --ironroad-demo-inventory
xcrun simctl io booted screenshot $W/design/reviews/<London date>-lamp-ritual-native/phone-chooser.png
```

Use an XCUITest-driven capture if timing the hold by hand is impractical. Compare the captures against `design/concepts/items/2026-10-03-lamp-ritual/lamp-ritual-board.png`. Check that the menu and skill order follow the spec, not the board, and that each gold slice has its visible marker. The captures are review evidence, not device acceptance.

- [ ] **Step 3: Check VoiceOver and the accessible Rub manually**

In the simulator, turn on VoiceOver with the Accessibility Inspector. Focus a tile and confirm it reads the skill, level and gain. Activate the hold button and confirm the confirmation dialog appears, and that Rub in it spends once. Record the result in the review README.

- [ ] **Step 4: Run all gates**

```bash
cd $W && ./scripts/test.sh --scratch-path $S/swift-scratch
python3 tools/art/validate_art.py
git diff --check origin/master...HEAD
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'generic/platform=watchOS Simulator' -derivedDataPath $DD -clonedSourcePackagesDirPath $SPM CODE_SIGNING_ALLOWED=NO build
```

Then run the iOS unit command and the UI command without `-only-testing`.
Expected:
- `test.sh` exits 0.
- The art validator prints "all rows pass".
- The Watch build prints `** BUILD SUCCEEDED **`. The shared Orchestration files compile there too.
- The iOS suites pass, except for any failure that also fails on unmodified `origin/master`. Prove that by running the same test there, and record it.

- [ ] **Step 5: Commit, update the roadmap note and push**

```bash
cd $W && git add Apps/Shared/releases.json design/reviews
git commit -m "Record the lamp ritual release note and native captures" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
python3 tools/roadmap/claim.py it-lamp-ritual "iPhone lamp ritual built and verified in the simulator; Watch relay next"
git add docs/roadmap && git commit -m "Roadmap: it-lamp-ritual iPhone ritual verified" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
git push
```

Do not run `--release`, `push_roadmap_to_master.sh`, `gh pr ready` or `gh pr merge`.

- [ ] **Step 6: Report**

Report:
- the files changed;
- each gate's command and its pass or fail lines;
- any baseline failures, with proof;
- the capture paths;
- internal and SSD free space before and after (`df -h / /Volumes/2TB_SSD_Storage`);
- anything that deviated from this plan, and why.
