# Celebration Haptics (Phase 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every existing reward moment on the iPhone gives a haptic sized to the reward (small, medium, large), with the same Reduce Motion and sound rules the diary celebration already follows.

**Architecture:** A pure `CelebrationSize` and `CelebrationHaptics.beats(for:)` in the orchestration target reuse the diary's `DiaryCelebrationHapticBeat`. One iOS `CelebrationFeedback` object wraps the existing `DiaryCelebrationHapticPlayer` and the existing opt-in sound switch. Each reward moment calls `CelebrationFeedback.shared.celebrate(_:)` once, at the instant the reward is confirmed (never before the server answers).

**Tech Stack:** Swift 6.4, SwiftUI, Core Haptics (through the existing player), AudioToolbox system sounds, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-10-03-celebrations-design.md` (sections "The three sizes" and "Phases")

## Global Constraints

- Work only in `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/sh-celebrations` on branch `claude/sh-celebrations`. Start every shell command with `cd /Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/sh-celebrations &&`. Never touch `/Users/olliepage/Developer/ironroad` and never switch branches.
- Build output under `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-celebrations/`: SwiftPM `--scratch-path .../swiftpm`; Xcode `-derivedDataPath .../DerivedData -clonedSourcePackagesDirPath .../SourcePackages`.
- SwiftPM tests: `swift test --scratch-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-celebrations/swiftpm --filter <Suite>`.
- App tests: `xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-celebrations/DerivedData -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-celebrations/SourcePackages -only-testing:IronroadTests/<Suite>`.
- After adding a file under `Apps/` or `AppsTests/`, run `xcodegen generate` and commit `Ironroad.xcodeproj/project.pbxproj`.
- Haptic values exactly as the spec's table: small one tap 0.4/0.6; medium 0.6 then 0.9 at +120 ms (sharpness 0.5, 0.4); large five taps 0.3→0.8 every 70 ms, a 1.0/0.3 hit at 420 ms, a 1.4 s continuous rumble at 0.4 from 440 ms.
- Reduce Motion (or an accessibility text size): exactly one success tap, no sound, whatever the size. This matches the diary rule.
- Sound only when the existing `diaryCelebrationSoundsEnabled` switch is on (default off); system sounds only (no new audio assets): small none, medium 1057, large 1025.
- A celebration fires once per reward, at the moment the server has confirmed it. A replayed or "already opened" result is not celebrated again.
- No change to the diary celebration's own patterns, the Kinetics forge haptics, or the Watch.
- One commit per task; local Milo Garth identity; no co-author trailer. Do not run `tools/roadmap/claim.py`; node `nt-celebrations` is claimed on this branch.

## Review Focus

1. **An "already opened" casket or a lamp rub replayed after a lost reply** must not buzz a second time. Pinned in Task 3 by passing `isReplay`/`alreadyOpened` through the sites that know it.
2. **Reduce Motion on** must give one success tap for a large celebration, not five taps and a rumble. Pinned in Task 1.
3. **A phone without Core Haptics** (older devices, simulator) must not crash; the existing player's fallback covers it. Pinned by reusing the player unchanged.
4. **Two level-up banners in a row** (two skills) give one medium haptic each, when each appears, not both at once. Pinned in Task 3.
5. **Celebration sound switch off** (the default) must stay silent everywhere. Pinned in Task 2.

---

### Task 1: Sizes and their haptic patterns

**Files:**
- Create: `Apps/Shared/Orchestration/CelebrationHaptics.swift`
- Test: `Tests/IronroadAppOrchestrationTests/CelebrationHapticsTests.swift`

**Interfaces:**
- Produces: `public enum CelebrationSize: Sendable, CaseIterable { case small, medium, large }`; `public enum CelebrationHaptics { public static func beats(for size: CelebrationSize, reduceMotion: Bool) -> [DiaryCelebrationHapticBeat]; public static func systemSoundID(for size: CelebrationSize) -> UInt32? }`; `extension CelebrationSize { public static func forLamp(_ grade: LampGrade) -> CelebrationSize }` (Lesser/Standard small, Greater medium, Radiant large). If `LampGrade` is not visible from the orchestration target, put `forLamp` in Task 2's iOS file instead.

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import IronroadAppOrchestration

@Suite("Celebration haptics")
struct CelebrationHapticsTests {
    @Test("Small is one light tap")
    func small() {
        #expect(CelebrationHaptics.beats(for: .small, reduceMotion: false) == [.init(atMS: 0, intensity: 0.4, sharpness: 0.6)])
    }

    @Test("Medium is a rising pair")
    func medium() {
        #expect(CelebrationHaptics.beats(for: .medium, reduceMotion: false) == [
            .init(atMS: 0, intensity: 0.6, sharpness: 0.5),
            .init(atMS: 120, intensity: 0.9, sharpness: 0.4),
        ])
    }

    @Test("Large builds, hits, then rumbles")
    func large() {
        let beats = CelebrationHaptics.beats(for: .large, reduceMotion: false)
        #expect(beats.count == 7)
        #expect(beats.prefix(5).map(\.atMS) == [0, 70, 140, 210, 280])
        #expect(beats[0].intensity == 0.3 && beats[4].intensity == 0.8)
        #expect(beats[5] == .init(atMS: 420, intensity: 1.0, sharpness: 0.3))
        #expect(beats[6] == .init(atMS: 440, intensity: 0.4, sharpness: 0.2, kind: .continuous(durationMS: 1400)))
    }

    @Test("Reduce Motion is one success tap at every size", arguments: CelebrationSize.allCases)
    func reduced(size: CelebrationSize) {
        #expect(CelebrationHaptics.beats(for: size, reduceMotion: true) == [.init(atMS: 0, intensity: 0.7, sharpness: 0.5)])
    }

    @Test("Only medium and large make a sound")
    func sounds() {
        #expect(CelebrationHaptics.systemSoundID(for: .small) == nil)
        #expect(CelebrationHaptics.systemSoundID(for: .medium) == 1057)
        #expect(CelebrationHaptics.systemSoundID(for: .large) == 1025)
    }
}
```

- [ ] **Step 2: Run to verify failure.** `swift test … --filter CelebrationHapticsTests` → FAIL, types missing.

- [ ] **Step 3: Implement**

```swift
import Foundation

/// The three sizes every reward celebrates at (celebrations spec). The
/// beats reuse the diary's type so the one Core Haptics player plays both.
public enum CelebrationSize: Sendable, CaseIterable {
    case small, medium, large
}

public enum CelebrationHaptics {
    public static func beats(for size: CelebrationSize, reduceMotion: Bool) -> [DiaryCelebrationHapticBeat] {
        // Reduce Motion keeps one confirming tap and nothing else, as the
        // diary celebration already does.
        if reduceMotion { return [.init(atMS: 0, intensity: 0.7, sharpness: 0.5)] }
        switch size {
        case .small:
            return [.init(atMS: 0, intensity: 0.4, sharpness: 0.6)]
        case .medium:
            return [.init(atMS: 0, intensity: 0.6, sharpness: 0.5), .init(atMS: 120, intensity: 0.9, sharpness: 0.4)]
        case .large:
            let build: [DiaryCelebrationHapticBeat] = (0..<5).map { tap in
                .init(atMS: tap * 70, intensity: 0.3 + Double(tap) * 0.125, sharpness: 0.6)
            }
            return build + [
                .init(atMS: 420, intensity: 1.0, sharpness: 0.3),
                .init(atMS: 440, intensity: 0.4, sharpness: 0.2, kind: .continuous(durationMS: 1400)),
            ]
        }
    }

    public static func systemSoundID(for size: CelebrationSize) -> UInt32? {
        switch size {
        case .small: nil
        case .medium: 1057
        case .large: 1025
        }
    }
}
```

- [ ] **Step 4: Run tests** → PASS. If the floating-point build intensities compare unequal, compute them in the test the same way rather than loosening the check.

- [ ] **Step 5: Commit**

```bash
git add Apps/Shared/Orchestration/CelebrationHaptics.swift Tests/IronroadAppOrchestrationTests/CelebrationHapticsTests.swift
git commit -m "Add the three celebration sizes and their haptic patterns"
```

---

### Task 2: One feedback object for the phone

**Files:**
- Create: `Apps/iOS/CelebrationFeedback.swift`
- Modify: `Sources/IronroadCore/Diaries/DiaryCopy.swift:80` (the sound switch's subtitle)
- Test: `AppsTests/iOS/CelebrationFeedbackTests.swift`

**Interfaces:**
- Consumes: `CelebrationHaptics` (Task 1); `DiaryCelebrationHapticPlayer` (`Apps/iOS/DiaryCelebrationHapticPlayer.swift`: `start()`, `play(_:fromElapsedMS:)`, `stop()`).
- Produces: `@MainActor protocol CelebrationFeedbackPlaying { func celebrate(_ size: CelebrationSize) }`; `@MainActor final class CelebrationFeedback: CelebrationFeedbackPlaying { static let shared: CelebrationFeedback; init(haptics: HapticBeatPlaying, sounds: SystemSoundPlaying, defaults: UserDefaults, reduceMotion: @escaping () -> Bool) }`; an environment value `\.celebrationFeedback: CelebrationFeedbackPlaying` defaulting to `.shared`.

- [ ] **Step 1: Write the failing tests** with recording fakes:

```swift
import Foundation
import Testing
@testable import Ironroad

@MainActor
@Suite("Celebration feedback")
struct CelebrationFeedbackTests {
    final class Haptics: HapticBeatPlaying { var played: [[DiaryCelebrationHapticBeat]] = []; func play(_ beats: [DiaryCelebrationHapticBeat]) { played.append(beats) } }
    final class Sounds: SystemSoundPlaying { var played: [UInt32] = []; func play(_ id: UInt32) { played.append(id) } }

    private func make(soundOn: Bool, reduceMotion: Bool) throws -> (CelebrationFeedback, Haptics, Sounds) {
        let defaults = try #require(UserDefaults(suiteName: "CelebrationFeedbackTests." + UUID().uuidString))
        defaults.set(soundOn, forKey: "diaryCelebrationSoundsEnabled")
        let haptics = Haptics(), sounds = Sounds()
        return (CelebrationFeedback(haptics: haptics, sounds: sounds, defaults: defaults, reduceMotion: { reduceMotion }), haptics, sounds)
    }

    @Test("Sound off by default: haptic only")
    func silent() throws {
        let (feedback, haptics, sounds) = try make(soundOn: false, reduceMotion: false)
        feedback.celebrate(.large)
        #expect(haptics.played == [CelebrationHaptics.beats(for: .large, reduceMotion: false)])
        #expect(sounds.played.isEmpty)
    }

    @Test("Sound on: medium plays its cue")
    func withSound() throws {
        let (feedback, _, sounds) = try make(soundOn: true, reduceMotion: false)
        feedback.celebrate(.medium)
        #expect(sounds.played == [1057])
    }

    @Test("Reduce Motion: one tap and no sound even with sound on")
    func reduced() throws {
        let (feedback, haptics, sounds) = try make(soundOn: true, reduceMotion: true)
        feedback.celebrate(.large)
        #expect(haptics.played == [CelebrationHaptics.beats(for: .large, reduceMotion: true)])
        #expect(sounds.played.isEmpty)
    }
}
```

- [ ] **Step 2: Run to verify failure** (app tests, `-only-testing:IronroadTests/CelebrationFeedbackTests`, after `xcodegen generate`).

- [ ] **Step 3: Implement**

```swift
import AudioToolbox
import IronroadAppOrchestration
import SwiftUI
import UIKit

@MainActor protocol HapticBeatPlaying { func play(_ beats: [DiaryCelebrationHapticBeat]) }
@MainActor protocol SystemSoundPlaying { func play(_ id: UInt32) }
@MainActor protocol CelebrationFeedbackPlaying { func celebrate(_ size: CelebrationSize) }

/// The haptic, and optional sound, that marks a confirmed reward
/// (celebrations spec, phase 1). It reuses the diary's Core Haptics player
/// and its opt-in sound switch rather than adding a second of either.
@MainActor
final class CelebrationFeedback: CelebrationFeedbackPlaying {
    static let shared = CelebrationFeedback(
        haptics: DiaryHapticPlayerAdapter(), sounds: SystemSoundPlayer(), defaults: .standard,
        reduceMotion: { UIAccessibility.isReduceMotionEnabled || UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory })

    private let haptics: HapticBeatPlaying
    private let sounds: SystemSoundPlaying
    private let defaults: UserDefaults
    private let reduceMotion: () -> Bool

    init(haptics: HapticBeatPlaying, sounds: SystemSoundPlaying, defaults: UserDefaults, reduceMotion: @escaping () -> Bool) {
        self.haptics = haptics
        self.sounds = sounds
        self.defaults = defaults
        self.reduceMotion = reduceMotion
    }

    func celebrate(_ size: CelebrationSize) {
        let reduced = reduceMotion()
        haptics.play(CelebrationHaptics.beats(for: size, reduceMotion: reduced))
        guard !reduced, defaults.bool(forKey: "diaryCelebrationSoundsEnabled"),
              let id = CelebrationHaptics.systemSoundID(for: size) else { return }
        sounds.play(id)
    }
}

@MainActor
private final class DiaryHapticPlayerAdapter: HapticBeatPlaying {
    private let player = DiaryCelebrationHapticPlayer()
    func play(_ beats: [DiaryCelebrationHapticBeat]) {
        player.start()
        player.play(beats)
    }
}

@MainActor
private final class SystemSoundPlayer: SystemSoundPlaying {
    func play(_ id: UInt32) { AudioServicesPlaySystemSound(SystemSoundID(id)) }
}

private struct CelebrationFeedbackKey: EnvironmentKey {
    @MainActor static var defaultValue: CelebrationFeedbackPlaying { CelebrationFeedback.shared }
}

extension EnvironmentValues {
    var celebrationFeedback: CelebrationFeedbackPlaying {
        get { self[CelebrationFeedbackKey.self] }
        set { self[CelebrationFeedbackKey.self] = newValue }
    }
}
```

Match `DiaryCelebrationHapticPlayer`'s real initialiser and whether `start()` must precede each `play`; read the file. If Swift 6 isolation rejects the environment key's `defaultValue`, use `nonisolated(unsafe) static let defaultValue: CelebrationFeedbackPlaying = …` constructed lazily, or pass the object explicitly instead of through the environment, and report which.

- [ ] **Step 4: Sound switch wording.** Change `DiaryCopy`'s celebration-sounds subtitle from "Firework sound on a diary tick, tier or diary" to "A short sound with level-ups, caskets and diaries". It is a registered table: run `swift test … --filter DisplayCopyRegistryTests`.

- [ ] **Step 5: Run tests** → PASS. **Step 6: Commit**

```bash
git add Apps/iOS/CelebrationFeedback.swift AppsTests/iOS/CelebrationFeedbackTests.swift Sources/IronroadCore/Diaries/DiaryCopy.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Add one celebration feedback object for haptics and opt-in sound"
```

---

### Task 3: Wire every existing reward moment

**Files and the call to add** (each exactly once, at the confirmed moment; read each site first):

| Moment | File | Where | Size |
|---|---|---|---|
| Level-up banner appears | `Apps/iOS/PhoneOutcomeBanner.swift` | when a `LevelUpNotice` becomes the visible subject (the banner's `.task(id:)` around `:100`, keyed by the current subject so each skill fires once) | medium |
| Sealed reward opened | `Apps/iOS/PhoneWorkoutOutcomeScreen.swift` `openReward` (`:341-367`) | after the server answers with items, not on "already opened" | medium |
| Drop opened from the log | `Apps/iOS/PhoneAdventureLogScreen.swift` `PhoneWorkoutDropResultSheet` (`:~1990-2075`) | when the result is newly opened, not "ALREADY OPENED" | medium |
| Equipment found | `Apps/iOS/PhoneEquipmentDiscovery.swift` | when the item art finishes its reveal (or at once under Reduce Motion) | medium |
| Item equipped | `Apps/iOS/PhoneEquipmentViewModel.swift` `equip(copyID:)` (`:130`) | after the server confirms | small |
| Lamp rubbed | `Apps/iOS/PhoneLampSpendSheet.swift` | when `LampSpendPresentation.resultMessage` is first shown for a fresh (not replayed) spend | `CelebrationSize.forLamp(grade)` |
| Roadwarden casket | `Apps/iOS/PhoneRandomEventViews.swift` (`:204-330`) | the "opening" stage start (lid) → medium; the lamp stage → `forLamp(grade)` | medium / lamp |
| Fight won | `Apps/iOS/Fight/FightEndingView.swift` | when the SPOILS banner appears for a win | medium |

Inject through `@Environment(\.celebrationFeedback)` in views; view models take a `CelebrationFeedbackPlaying` parameter defaulting to `CelebrationFeedback.shared`.

**Test:** `AppsTests/iOS/CelebrationWiringTests.swift` for the two view-model sites that can be driven without UI: equipping (a fake client that confirms → the recorder sees `[.small]`; a failing client → nothing) and the lamp spend presentation (fresh result → one celebration at the grade's size; a replayed result, whose message begins "Your earlier rub had landed.", → none). Use the recording fake from Task 2's tests (move it to a shared test helper file `AppsTests/iOS/CelebrationFeedbackRecorder.swift`). If the lamp sheet holds its state in the view, extract the "fresh vs replay" decision into a small pure function in `LampSpendPresentation` and test that instead.

- [ ] **Step 1:** Write the wiring tests; run; see them fail.
- [ ] **Step 2:** Add the calls in the table; run the wiring tests → PASS.
- [ ] **Step 3:** Run all app unit tests (`-only-testing:IronroadTests`) and `swift test --scratch-path …/swiftpm` → PASS.
- [ ] **Step 4:** Add one line to the 2026-10-03 entry of `Apps/Shared/releases.json` (create the entry at the top if absent): "Level-ups, caskets, finds and lamps now give a tap you can feel." (≤100 characters).
- [ ] **Step 5: Commit**

```bash
git add -A Apps AppsTests Ironroad.xcodeproj/project.pbxproj
git commit -m "Give every reward moment a haptic sized to the reward"
```
