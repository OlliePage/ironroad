# First Run and Truthful Screens Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A fresh install greets the player, connects them with one paste, offers alerts and Apple Health, and never leaves them on a wordless gate; every reachable screen claims only what the shipped build does.

**Architecture:** Pure rules (welcome steps, launch policy, Health type choice, Energy forecast by policy) live in `Apps/Shared/Orchestration` and `Sources/IronroadCore`, tested under SwiftPM. The welcome is one SwiftUI full-screen cover presented by `PhoneRootScreen`, reusing `SetupCode.decode` and `ConnectionSettings.save/remember` unchanged. A shared `PhoneConnectPrompt` replaces every unconnected dead end. Copy fixes are direct string edits with their pinning tests updated alongside.

**Tech Stack:** Swift 6.4, SwiftUI, Swift Testing, XCUITest, HealthKit, UserNotifications, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-10-03-first-run-and-truth-design.md`

## Global Constraints

- Work only in `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/sh-first-run-truth` on branch `claude/sh-first-run-truth`. Start every shell command with `cd /Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/sh-first-run-truth &&`. Never touch `/Users/olliepage/Developer/ironroad`.
- Build output goes to `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth/`: SwiftPM `--scratch-path .../swiftpm`, Xcode `-derivedDataPath .../DerivedData` and `-clonedSourcePackagesDirPath .../SourcePackages`.
- SwiftPM tests: `swift test --scratch-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth/swiftpm --filter <Suite>`.
- App unit tests: `xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth/DerivedData -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth/SourcePackages -only-testing:IronroadTests/<Suite>`. If that simulator name is absent, use any available iPhone from `xcrun simctl list devices available`.
- After adding or removing any file under `Apps/` or `AppsTests/` or `Tests/iOSUITests/`, run `xcodegen generate` and commit `Ironroad.xcodeproj/project.pbxproj` with it.
- Credentials: never change `SetupCode`'s format or validation, Keychain storage, `ConnectionSettings.save` semantics, `BundledWorlds`, the release scripts' credential refusals or anything server-side. Reuse them.
- Keep every existing accessibility identifier on the Settings connection screen (`phone.settings.setup-code`, `phone.settings.keys-disclosure`, `phone.settings.save`, `phone.settings.stored-keys`, and the message identifier).
- Welcome copy lives in `Sources/IronroadCore/FirstRunCopy.swift`, registered under context `firstRun`; it must not contain "workout", "workouts", "session", "sessions", "training", "train", "gym", "daily", "weekly", "sets", "reps", "kg".
- UK English. Copy exactly as the spec's tables give it.
- Commits: one per task, Milo Garth identity from local config, no Claude co-author trailer.
- The roadmap edit guard requires the active claim `sh-first-run-truth` on this branch; do not run `claim.py` yourself.

## Review Focus

1. **A setup code with surrounding whitespace or line breaks pasted into the welcome** must connect exactly as Settings accepts it (decode already tolerates it; the connector must not pre-trim differently). Pinned in Task 3.
2. **A read-only setup code (no app write key)** must connect, show the "cannot change anything" line, and disable the three Health switches that need writing. Pinned in Tasks 3 and 5.
3. **Already-connected installs upgrading to this version** must never see the welcome on launch. Pinned in Task 2.
4. **UI tests and development launches** must never be interrupted by the welcome unless `--ironroad-first-run` is passed. Pinned in Task 2.
5. **Energy forecast with no stored workouts** must make no XP claim at all. Pinned in Task 6.

---

### Task 1: Welcome copy, registered with the vocabulary scan

**Files:**
- Create: `Sources/IronroadCore/FirstRunCopy.swift`
- Modify: `Sources/IronroadCore/DisplayCopyRegistry.swift` (inside `registerCoreTables()`)
- Modify: `Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift:47-51` (required contexts)
- Test: `Tests/IronroadCoreTests/FirstRunCopyTests.swift`

**Interfaces:**
- Produces: `public enum FirstRunCopy` with static `String` members used verbatim by Task 4 and 5, and `static var all: [String]`.

- [ ] **Step 1: Write the failing test**

```swift
import Testing
@testable import IronroadCore

@Suite("First-run copy")
struct FirstRunCopyTests {
    @Test("Every welcome string passes the strict vocabulary policy")
    func vocabulary() {
        for text in FirstRunCopy.all {
            #expect(DisplayCopyPolicy.violations(in: text, context: "firstRun").isEmpty, "\(text)")
        }
    }

    @Test("The welcome is registered so the scan cannot miss it")
    func registered() {
        DisplayCopyRegistry.registerCoreTables()
        #expect(DisplayCopyRegistry.registeredContexts().contains("firstRun"))
    }

    @Test("The alerts step promises quiet hours, which are live")
    func alertsBodyPromisesQuietHours() {
        #expect(FirstRunCopy.alertsBody.contains("never between 10pm and 6am"))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --scratch-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth/swiftpm --filter FirstRunCopyTests`
Expected: FAIL, `FirstRunCopy` not found.

- [ ] **Step 3: Write the copy**

```swift
/// The welcome a fresh install shows (spec §1). Registered under
/// `firstRun` so the strict vocabulary scan holds every line to the rule
/// that no screen names a training action.
public enum FirstRunCopy {
    public static let welcomeTitle = "IRONROAD"
    public static let welcomeBody = "Every level here is earned in real life. Ironroad reads what you record in Hevy and Apple Health and turns it into fifteen skills, rewards and collections."
    public static let welcomeAction = "BEGIN"

    public static let connectTitle = "CONNECT YOUR WORLD"
    public static let connectBody = "Paste the setup code you were given. It starts with IRONROAD1."
    public static let connectPaste = "PASTE CODE"
    public static let connectFieldPlaceholder = "IRONROAD1…"
    public static let connectNoCode = "I don't have a code"
    public static let noCodeBody = "Ironroad is in private testing. The person who invited you can send a setup code. You can connect any time from Settings → Connection."
    public static let connectedProduction = "Connected to Ironroad."
    public static let connectedTest = "Connected to the test world."
    public static let connectedOther = "Connected to your server."
    public static let hevyLinked = "Lifting: Hevy is linked, so recorded lifts arrive by themselves."
    public static let hevyMissing = "Lifting: this world has no Hevy link yet, so lifting levels stay still until its owner adds one."
    public static let readOnlyCode = "This code can show your progress but cannot change anything, so lamps, drops and Health XP stay locked. Ask for a full setup code to unlock them."

    public static let alertsTitle = "LEVEL-UP ALERTS"
    public static let alertsBody = "May Ironroad tell you when a skill levels up? Never reminders, and never between 10pm and 6am."
    public static let alertsAllow = "ALLOW ALERTS"

    public static let healthTitle = "APPLE HEALTH"
    public static let healthBody = "Choose what Ironroad may read. Raw Health data stays on this iPhone."
    public static let healthAsk = "ASK APPLE HEALTH"
    public static let healthActivity = "Runs, rides, swims and other recorded activity earn Endurance and Conditioning XP."
    public static let healthMindful = "Mindful minutes earn Prayer XP."
    public static let healthSleep = "Sleep restores Energy. It never earns XP."
    public static let healthWeighIns = "Your recorded weight keeps strength fair to your size."
    public static let healthNeedsFullCode = "Needs a full setup code."

    public static let readyTitle = "YOU'RE READY"
    public static let readyBody = "Your levels arrive with your next recorded lift, run or mindful minute. Everything here can be changed in Settings."
    public static let readyAction = "ENTER"

    public static let notNow = "Not now"
    public static let continueAction = "CONTINUE"

    public static let promptTitle = "NOT CONNECTED YET"
    public static let promptBody = "Ironroad needs your setup code before it can show your progress."
    public static let promptAction = "CONNECT"
    public static let showAgain = "Show the welcome again"

    public static var all: [String] {
        [welcomeTitle, welcomeBody, welcomeAction, connectTitle, connectBody, connectPaste,
         connectNoCode, noCodeBody, connectedProduction, connectedTest, connectedOther,
         hevyLinked, hevyMissing, readOnlyCode, alertsTitle, alertsBody, alertsAllow,
         healthTitle, healthBody, healthAsk, healthActivity, healthMindful, healthSleep,
         healthWeighIns, healthNeedsFullCode, readyTitle, readyBody, readyAction, notNow,
         continueAction, promptTitle, promptBody, promptAction, showAgain]
    }
}
```

- [ ] **Step 4: Register and require the context**

In `DisplayCopyRegistry.registerCoreTables()`, beside the other `registerLocked` calls:

```swift
        registerLocked(context: "firstRun") { FirstRunCopy.all }
```

In `DisplayCopyRegistryTests.swift`, add `"firstRun"` to `requiredContexts`.

- [ ] **Step 5: Run the tests**

Run: `swift test --scratch-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth/swiftpm --filter "FirstRunCopyTests|DisplayCopyRegistryTests"`
Expected: PASS. If the policy flags a word, change the copy minimally, update the spec's table to match in the same commit, and report the change.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadCore/FirstRunCopy.swift Sources/IronroadCore/DisplayCopyRegistry.swift Tests/IronroadCoreTests/FirstRunCopyTests.swift Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift
git commit -m "Add the welcome's copy under the vocabulary scan"
```

---

### Task 2: Welcome steps and launch policy

**Files:**
- Create: `Apps/Shared/Orchestration/FirstRunFlow.swift`
- Test: `Tests/IronroadAppOrchestrationTests/FirstRunFlowTests.swift`

**Interfaces:**
- Produces:
  - `public enum FirstRunStep: CaseIterable, Sendable { case welcome, connect, alerts, health, ready }`
  - `public struct FirstRunFlow: Sendable, Equatable { public private(set) var step: FirstRunStep; public init(startingAt: FirstRunStep = .welcome); public mutating func advance(connected: Bool, alertsUndecided: Bool); public var pipIndex: Int }`
  - `public enum FirstRunLaunchPolicy { public static let completedKey = "ironroad.firstRun.completedVersion"; public static let currentVersion = 1; public static func shouldPresent(completedVersion: Int, isConnected: Bool, arguments: [String]) -> Decision }` with `public enum Decision: Equatable { case present, skip, markCompletedAndSkip }`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import IronroadAppOrchestration

@Suite("First-run flow")
struct FirstRunFlowTests {
    @Test("Connected with undecided alerts walks every step")
    func fullPath() {
        var flow = FirstRunFlow()
        var seen: [FirstRunStep] = [flow.step]
        for _ in 0..<4 { flow.advance(connected: true, alertsUndecided: true); seen.append(flow.step) }
        #expect(seen == [.welcome, .connect, .alerts, .health, .ready])
    }

    @Test("Leaving Connect unconnected skips Alerts and Health")
    func noCode() {
        var flow = FirstRunFlow(startingAt: .connect)
        flow.advance(connected: false, alertsUndecided: true)
        #expect(flow.step == .ready)
    }

    @Test("Alerts already decided are skipped")
    func alertsDecided() {
        var flow = FirstRunFlow(startingAt: .connect)
        flow.advance(connected: true, alertsUndecided: false)
        #expect(flow.step == .health)
    }

    @Test("Ready is the last step and stays put")
    func readyIsTerminal() {
        var flow = FirstRunFlow(startingAt: .ready)
        flow.advance(connected: true, alertsUndecided: true)
        #expect(flow.step == .ready)
        #expect(flow.pipIndex == 4)
    }

    @Test("A fresh, unconnected install sees the welcome")
    func freshInstall() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: false, arguments: ["Ironroad"]) == .present)
    }

    @Test("An install already connected when this version arrives is never interrupted")
    func upgradingInstall() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: true, arguments: ["Ironroad"]) == .markCompletedAndSkip)
    }

    @Test("A completed welcome is not shown again on launch")
    func completed() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 1, isConnected: false, arguments: ["Ironroad"]) == .skip)
    }

    @Test("Development and UI-test launches skip it", arguments: ["--ironroad-ui-smoke", "--ironroad-demo-skills", "--roadwarden-reduce-motion", "--pause-curtain-proof"])
    func developmentLaunch(argument: String) {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: false, arguments: ["Ironroad", argument]) == .skip)
    }

    @Test("Its own UI test forces it, even beside other arguments")
    func forced() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 1, isConnected: true, arguments: ["Ironroad", "--ironroad-ui-smoke", "--ironroad-first-run"]) == .present)
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --scratch-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth/swiftpm --filter FirstRunFlowTests`
Expected: FAIL, types not found.

- [ ] **Step 3: Implement**

```swift
import Foundation

/// The five plates of the welcome (spec §1). Alerts and Health are useless
/// without a connection, so leaving Connect unconnected goes straight to
/// Ready; Alerts is skipped once iOS has already recorded a decision.
public enum FirstRunStep: CaseIterable, Sendable {
    case welcome, connect, alerts, health, ready
}

public struct FirstRunFlow: Sendable, Equatable {
    public private(set) var step: FirstRunStep

    public init(startingAt step: FirstRunStep = .welcome) { self.step = step }

    public var pipIndex: Int { FirstRunStep.allCases.firstIndex(of: step) ?? 0 }

    public mutating func advance(connected: Bool, alertsUndecided: Bool) {
        switch step {
        case .welcome: step = .connect
        case .connect: step = !connected ? .ready : (alertsUndecided ? .alerts : .health)
        case .alerts: step = .health
        case .health, .ready: step = .ready
        }
    }
}

public enum FirstRunLaunchPolicy {
    public static let completedKey = "ironroad.firstRun.completedVersion"
    public static let currentVersion = 1
    public static let forceArgument = "--ironroad-first-run"
    private static let developmentPrefixes = ["--ironroad-", "--roadwarden-", "--pause-curtain"]

    public enum Decision: Equatable { case present, skip, markCompletedAndSkip }

    public static func shouldPresent(completedVersion: Int, isConnected: Bool, arguments: [String]) -> Decision {
        if arguments.contains(forceArgument) { return .present }
        if arguments.contains(where: { argument in developmentPrefixes.contains { argument.hasPrefix($0) } }) { return .skip }
        if completedVersion >= currentVersion { return .skip }
        // Someone already playing when this version arrives never needed a
        // welcome; recording it keeps a later disconnect from springing one.
        return isConnected ? .markCompletedAndSkip : .present
    }
}
```

- [ ] **Step 4: Run tests**

Run the Step 2 command. Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Apps/Shared/Orchestration/FirstRunFlow.swift Tests/IronroadAppOrchestrationTests/FirstRunFlowTests.swift
git commit -m "Add the welcome's step sequence and launch policy"
```

---

### Task 3: Connect with one paste

**Files:**
- Create: `Apps/Shared/SetupCodeConnector.swift`
- Test: `AppsTests/Shared/SetupCodeConnectorTests.swift`
- Then: `xcodegen generate`

**Interfaces:**
- Consumes: `SetupCode.decode(_:) throws -> ServerWorldCredentials`, `SetupCode.DecodingError.description`, `ConnectionSettings.save(serverURLString:readKey:appWriteKey:notificationWriteKey:) -> Bool`, `ConnectionSettings.remember(_:for:)`, `ConnectionSettings.persistenceErrorMessage`, `ServerWorld.world(matching:)`, `FirstRunCopy`.
- Produces:
  - `enum SetupCodeConnectOutcome: Equatable { case connected(summary: String, canWrite: Bool); case failed(message: String) }`
  - `@MainActor enum SetupCodeConnector { static func connect(_ pasted: String, settings: ConnectionSettings) -> SetupCodeConnectOutcome }`

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import Testing
@testable import Ironroad

@MainActor
@Suite("Setup code connector")
struct SetupCodeConnectorTests {
    private func makeSettings() throws -> (ConnectionSettings, UserDefaults, String) {
        let suite = "SetupCodeConnectorTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        return (settings, defaults, suite)
    }

    private let full = ServerWorldCredentials(urlString: "https://ironroad-dev.fly.dev",
        readKey: "5b7e2f04ca91e08c34a715bd71d69fb2", appWriteKey: "e08c34a715bd5b7e2f04ca9171d69fb2",
        notificationWriteKey: "71d69fb2408e5b7e2f04ca91e08c34a7")

    @Test("A full code connects in one step and says which world")
    func fullCode() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        let outcome = SetupCodeConnector.connect(try SetupCode.encode(full), settings: settings)
        #expect(outcome == .connected(summary: FirstRunCopy.connectedTest, canWrite: true))
        #expect(settings.configuration != nil)
        #expect(settings.writeConfiguration != nil)
    }

    @Test("A code pasted with whitespace and line breaks still connects")
    func messyPaste() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        let code = try SetupCode.encode(full)
        let mid = code.index(code.startIndex, offsetBy: 20)
        let outcome = SetupCodeConnector.connect("  \n\(code[..<mid])\n\(code[mid...])  ", settings: settings)
        #expect(outcome == .connected(summary: FirstRunCopy.connectedTest, canWrite: true))
    }

    @Test("A read-only code connects and reports it cannot write")
    func readOnly() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        let readOnly = ServerWorldCredentials(urlString: full.urlString, readKey: full.readKey,
            appWriteKey: "", notificationWriteKey: "")
        let outcome = SetupCodeConnector.connect(try SetupCode.encode(readOnly), settings: settings)
        #expect(outcome == .connected(summary: FirstRunCopy.connectedTest, canWrite: false))
        #expect(settings.writeConfiguration == nil)
    }

    @Test("A bad code fails with the decoder's own words and saves nothing")
    func badCode() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        let outcome = SetupCodeConnector.connect("hello", settings: settings)
        guard case .failed(let message) = outcome else { Issue.record("expected failure"); return }
        #expect(message.contains("IRONROAD1"))
        #expect(settings.configuration == nil)
    }
}
```

If `ServerWorldCredentials`'s initialiser or `SetupCode.encode` differ in labels, match `AppsTests/Shared/SetupCodeTests.swift`, which already builds both.

- [ ] **Step 2: Run to verify failure**

Run the app unit-test command with `-only-testing:IronroadTests/SetupCodeConnectorTests` (after `xcodegen generate`).
Expected: build failure, `SetupCodeConnector` not found.

- [ ] **Step 3: Implement**

```swift
import Foundation
import IronroadCore

enum SetupCodeConnectOutcome: Equatable {
    case connected(summary: String, canWrite: Bool)
    case failed(message: String)
}

/// The welcome's one-paste connect. It decodes and saves exactly as the
/// Settings screen does (`applySetupCode` then `saveConnection`), only
/// without the separate Save step; the credential format, its checks and
/// the Keychain are untouched.
@MainActor
enum SetupCodeConnector {
    static func connect(_ pasted: String, settings: ConnectionSettings) -> SetupCodeConnectOutcome {
        let credentials: ServerWorldCredentials
        do {
            credentials = try SetupCode.decode(pasted)
        } catch let error as SetupCode.DecodingError {
            return .failed(message: error.description)
        } catch {
            return .failed(message: "That setup code could not be read.")
        }
        guard settings.save(serverURLString: credentials.urlString, readKey: credentials.readKey,
                            appWriteKey: credentials.appWriteKey,
                            notificationWriteKey: credentials.notificationWriteKey) else {
            return .failed(message: settings.persistenceErrorMessage ?? "That setup code could not be saved.")
        }
        let world = ServerWorld.world(matching: credentials.urlString)
        if let world { settings.remember(credentials, for: world) }
        let summary: String = switch world?.id {
        case "prod": FirstRunCopy.connectedProduction
        case "dev": FirstRunCopy.connectedTest
        default: FirstRunCopy.connectedOther
        }
        return .connected(summary: summary, canWrite: settings.writeConfiguration != nil)
    }
}
```

Check `ServerWorld`'s id values and `persistenceErrorMessage`'s optionality in `Apps/Shared/ServerWorld.swift` and `ConnectionSettings.swift`; adapt the switch to the real ids and the fallback to the property's real type. Check `remember`'s exact signature at `ConnectionSettings.swift:1986`.

- [ ] **Step 4: Run tests**

Expected: PASS for all four.

- [ ] **Step 5: Commit**

```bash
git add Apps/Shared/SetupCodeConnector.swift AppsTests/Shared/SetupCodeConnectorTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Connect from a setup code in one step, reusing the Settings save path"
```

---

### Task 4: The welcome screen, Home-first launch and "Show the welcome again"

**Files:**
- Create: `Apps/iOS/PhoneFirstRunScreen.swift`
- Modify: `Apps/iOS/PhoneRootScreen.swift` (init around `:204`; a `fullScreenCover` beside the diary celebration cover at `:511-530`; `canPresentDiaryCelebration` and `canPresentRandomEvent` must return false while the welcome shows)
- Modify: `Apps/iOS/SettingsScreen.swift` (a row in the CONNECTION & SUPPORT section)
- Test: `AppsTests/iOS/PhoneFirstRunPresentationTests.swift`
- Then: `xcodegen generate`

**Interfaces:**
- Consumes: `FirstRunFlow`, `FirstRunStep`, `FirstRunLaunchPolicy` (Task 2); `FirstRunCopy` (Task 1); `SetupCodeConnector.connect` (Task 3); `PhoneNotificationCoordinator.requestPermissionFromUser()`; the existing source-status read used by `PhoneWorkoutSyncStatusViewModel`; `PhoneFirstRunHealthStep` (Task 5, added there; until then Health shows the title, body and Not now only).
- Produces:
  - `struct PhoneFirstRunScreen: View { init(startingAt: FirstRunStep, settings: ConnectionSettings, notifications: PhoneNotificationCoordinator, onFinish: @escaping () -> Void) }`
  - `struct PhoneFirstRunPresentation { var isPresented: Bool; var startingStep: FirstRunStep; static func launch(defaults: UserDefaults, isConnected: Bool, arguments: [String]) -> PhoneFirstRunPresentation; static func finish(defaults: UserDefaults) }`
  - Environment value `\.openConnectWelcome: () -> Void`, set by `PhoneRootScreen` to present the welcome at `.connect` (used by Task 7's prompt).

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import Testing
@testable import Ironroad

@Suite("First-run presentation")
struct PhoneFirstRunPresentationTests {
    private func defaults() throws -> (UserDefaults, String) {
        let suite = "PhoneFirstRunPresentationTests." + UUID().uuidString
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    @Test("A fresh install presents from the first plate")
    func fresh() throws {
        let (defaults, suite) = try defaults(); defer { defaults.removePersistentDomain(forName: suite) }
        let p = PhoneFirstRunPresentation.launch(defaults: defaults, isConnected: false, arguments: ["Ironroad"])
        #expect(p.isPresented && p.startingStep == .welcome)
    }

    @Test("An upgrading, connected install is marked done and not shown")
    func upgrade() throws {
        let (defaults, suite) = try defaults(); defer { defaults.removePersistentDomain(forName: suite) }
        let p = PhoneFirstRunPresentation.launch(defaults: defaults, isConnected: true, arguments: ["Ironroad"])
        #expect(!p.isPresented)
        #expect(defaults.integer(forKey: FirstRunLaunchPolicy.completedKey) == FirstRunLaunchPolicy.currentVersion)
    }

    @Test("Finishing records the version so the next launch skips it")
    func finishing() throws {
        let (defaults, suite) = try defaults(); defer { defaults.removePersistentDomain(forName: suite) }
        PhoneFirstRunPresentation.finish(defaults: defaults)
        #expect(!PhoneFirstRunPresentation.launch(defaults: defaults, isConnected: false, arguments: ["Ironroad"]).isPresented)
    }
}
```

- [ ] **Step 2: Run to verify failure** (app unit-test command, `-only-testing:IronroadTests/PhoneFirstRunPresentationTests`). Expected: build failure.

- [ ] **Step 3: Implement the presentation helper** at the top of `PhoneFirstRunScreen.swift`:

```swift
import IronroadCore
import SwiftUI

struct PhoneFirstRunPresentation {
    var isPresented: Bool
    var startingStep: FirstRunStep

    static func launch(defaults: UserDefaults, isConnected: Bool, arguments: [String]) -> PhoneFirstRunPresentation {
        switch FirstRunLaunchPolicy.shouldPresent(
            completedVersion: defaults.integer(forKey: FirstRunLaunchPolicy.completedKey),
            isConnected: isConnected, arguments: arguments) {
        case .present: return .init(isPresented: true, startingStep: .welcome)
        case .skip: return .init(isPresented: false, startingStep: .welcome)
        case .markCompletedAndSkip:
            finish(defaults: defaults)
            return .init(isPresented: false, startingStep: .welcome)
        }
    }

    static func finish(defaults: UserDefaults) {
        defaults.set(FirstRunLaunchPolicy.currentVersion, forKey: FirstRunLaunchPolicy.completedKey)
    }
}
```

- [ ] **Step 4: Run the tests.** Expected: PASS.

- [ ] **Step 5: Build the screen.** `PhoneFirstRunScreen` draws the `WorldClosedGate` image full-bleed, dimmed with `Color.black.opacity(0.55)`, and one plate per step in the shell's style: reuse the stone/bronze panel styling already used for parchment and panels in `IronroadStyle` (`IronroadStyle.inset`, `IronroadStyle.cream`, `IronroadStyle.gameFont(size:)`), titles in `gameFont(size: 22)`, bodies in `gameFont(size: 15)` (which scales with Dynamic Type), primary buttons in the existing bronze button style used by Settings' save button, and five pips at the bottom, the current one gold (`IronroadStyle.progress`). Layout per step, all strings from `FirstRunCopy`:

  - **welcome**: title, body, primary `welcomeAction` → `flow.advance`.
  - **connect**: title, body; a `TextField(FirstRunCopy.connectFieldPlaceholder, text: $code)` with `.textInputAutocapitalization(.never)`, `.autocorrectionDisabled()`, `.submitLabel(.go)`, `.onSubmit(connect)`; a `PasteButton(payloadType: String.self) { strings in code = strings.first ?? ""; connect() }` labelled `connectPaste`; after a result, the summary line, then the Hevy line, then `readOnlyCode` when `canWrite == false`, then primary `continueAction` → `flow.advance(connected: true, alertsUndecided:)`. Failure shows the message in `IronroadStyle.decayText` colour under the field. Secondary `connectNoCode` swaps the body for `noCodeBody` and shows `continueAction` → `flow.advance(connected: false, …)`.
  - **Hevy line**: after a successful connect, run the same request `PhoneWorkoutSyncStatusViewModel` makes (read its `refresh` to find the client call); show `hevyLinked` when the status reports Hevy configured, `hevyMissing` when it reports not configured, nothing on any error.
  - **alerts**: title, body, primary `alertsAllow` → `await notifications.requestPermissionFromUser()` then advance; secondary `notNow` → advance. `alertsUndecided` is `notifications.authorizationStatus == .notDetermined` (use the coordinator's existing published status property).
  - **health**: title, body, `notNow` → advance (Task 5 adds the switches and `healthAsk`).
  - **ready**: title, body, primary `readyAction` → `onFinish()`.

  Accessibility: the cover is `.accessibilityAddTraits(.isModal)`; give each plate's title `.accessibilityAddTraits(.isHeader)`; identifiers `phone.firstRun.<step>` on each plate, `phone.firstRun.code` on the field, `phone.firstRun.primary` and `phone.firstRun.secondary` on the buttons, `phone.firstRun.result` on the connected summary. Under Reduce Motion, plates swap without a transition; otherwise `.transition(.opacity)` with `.easeOut(duration: 0.25)`.

- [ ] **Step 6: Present it from the root.** In `PhoneRootScreen`:
  - add `@State private var firstRun: PhoneFirstRunPresentation`, initialised in `init` with `.launch(defaults: .standard, isConnected: settings.configuration != nil, arguments: ProcessInfo.processInfo.arguments)` (use whatever `settings`/`ConnectionSettings` instance the root already holds);
  - add `.fullScreenCover(isPresented: $firstRun.isPresented) { PhoneFirstRunScreen(startingAt: firstRun.startingStep, settings: …, notifications: …, onFinish: { PhoneFirstRunPresentation.finish(defaults: .standard); firstRun.isPresented = false; shell.select(.home) if shell.openDestination != .home }) }`;
  - make `canPresentDiaryCelebration` and the random-event gate return `false` while `firstRun.isPresented`;
  - set `.environment(\.openConnectWelcome, { firstRun = .init(isPresented: true, startingStep: .connect) })` on the shell content. Declare the key in `PhoneFirstRunScreen.swift`:

```swift
private struct OpenConnectWelcomeKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

extension EnvironmentValues {
    var openConnectWelcome: @MainActor @Sendable () -> Void {
        get { self[OpenConnectWelcomeKey.self] }
        set { self[OpenConnectWelcomeKey.self] = newValue }
    }
}
```

- [ ] **Step 7: Home-first launch.** In `PhoneRootScreen.init` after `var initialShell = ShellOverlayPresentation()`, replace the `if let initialDestination …` line with:

```swift
        if let initialDestination, initialDestination != .map || Self.previewsWorld {
            initialShell.select(initialDestination)
        } else if initialDestination == nil {
            // Open on Home rather than the bare gate, so the first thing a
            // player sees says something (spec §2). The DEBUG demo arguments
            // below still override it.
            initialShell.select(.home)
        }
```

- [ ] **Step 8: Settings row.** In `SettingsScreen`'s CONNECTION & SUPPORT section, add a plain button row titled `FirstRunCopy.showAgain`, identifier `phone.settings.show-welcome`, that calls the `openConnectWelcome` environment action's sibling: present the welcome from `.welcome`. Add a second environment value `\.openWelcome` alongside `openConnectWelcome`, set by the root to `{ firstRun = .init(isPresented: true, startingStep: .welcome) }`.

- [ ] **Step 9: Build and run the app unit tests** (`-only-testing:IronroadTests`). Expected: PASS. Fix any test that assumed the launch opens with no panel; keep its intent.

- [ ] **Step 10: Commit**

```bash
git add Apps/iOS/PhoneFirstRunScreen.swift Apps/iOS/PhoneRootScreen.swift Apps/iOS/SettingsScreen.swift AppsTests/iOS/PhoneFirstRunPresentationTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Add the welcome for a fresh install and open on Home"
```

---

### Task 5: Apple Health in one sheet

**Files:**
- Create: `Apps/Shared/Orchestration/FirstRunHealthChoice.swift`
- Create: `Apps/iOS/HealthKitFirstRunAuthorizer.swift`
- Modify: `Apps/iOS/PhoneFirstRunScreen.swift` (the health plate)
- Test: `Tests/IronroadAppOrchestrationTests/FirstRunHealthChoiceTests.swift`

**Interfaces:**
- Produces:
  - `public enum FirstRunHealthSource: CaseIterable, Sendable { case activity, mindful, sleep, weighIns; public var needsWriteAccess: Bool }`
  - `public struct FirstRunHealthChoice: Sendable, Equatable { public init(canWrite: Bool); public private(set) var chosen: Set<FirstRunHealthSource>; public func isAvailable(_:) -> Bool; public mutating func set(_:on:) ; public var orderedChosen: [FirstRunHealthSource] }`
  - `enum HealthKitFirstRunAuthorizer { static func readTypes(for sources: [FirstRunHealthSource]) -> Set<HKObjectType>; static func requestRead(for sources: [FirstRunHealthSource]) async throws }`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import IronroadAppOrchestration

@Suite("First-run Health choice")
struct FirstRunHealthChoiceTests {
    @Test("With a full code, all four start on, in the order they are enabled")
    func full() {
        let choice = FirstRunHealthChoice(canWrite: true)
        #expect(choice.orderedChosen == [.activity, .mindful, .sleep, .weighIns])
    }

    @Test("A read-only code offers only sleep, which needs no write")
    func readOnly() {
        var choice = FirstRunHealthChoice(canWrite: false)
        #expect(choice.orderedChosen == [.sleep])
        #expect(!choice.isAvailable(.activity))
        choice.set(.activity, on: true)
        #expect(choice.orderedChosen == [.sleep])
    }

    @Test("Switching one off removes only that one")
    func toggle() {
        var choice = FirstRunHealthChoice(canWrite: true)
        choice.set(.mindful, on: false)
        #expect(choice.orderedChosen == [.activity, .sleep, .weighIns])
    }
}
```

- [ ] **Step 2: Run to verify failure** (`swift test … --filter FirstRunHealthChoiceTests`). Expected: FAIL.

- [ ] **Step 3: Implement the choice**

```swift
/// The Apple Health plate's four switches (spec §1). Sleep only restores
/// Energy on the phone; the other three record XP or weight on the server,
/// so they need the app write key a read-only setup code lacks.
public enum FirstRunHealthSource: CaseIterable, Sendable {
    case activity, mindful, sleep, weighIns

    public var needsWriteAccess: Bool { self != .sleep }
}

public struct FirstRunHealthChoice: Sendable, Equatable {
    private let canWrite: Bool
    public private(set) var chosen: Set<FirstRunHealthSource>

    public init(canWrite: Bool) {
        self.canWrite = canWrite
        chosen = Set(FirstRunHealthSource.allCases.filter { canWrite || !$0.needsWriteAccess })
    }

    public func isAvailable(_ source: FirstRunHealthSource) -> Bool {
        canWrite || !source.needsWriteAccess
    }

    public mutating func set(_ source: FirstRunHealthSource, on: Bool) {
        guard isAvailable(source) else { return }
        if on { chosen.insert(source) } else { chosen.remove(source) }
    }

    public var orderedChosen: [FirstRunHealthSource] {
        FirstRunHealthSource.allCases.filter(chosen.contains)
    }
}
```

- [ ] **Step 4: Run tests.** Expected: PASS.

- [ ] **Step 5: Implement the authoriser.** Build the union of the types each store already requests, copying the exact type lists from `HealthKitWorkoutClient.swift:90-115` (workout, heart rate, active energy, resting heart rate, date of birth, and cycling power when `ScoringVersion.current.activity != nil`), `HealthKitMindfulClient.swift:60-70` (mindful session), `HealthKitSleepClient.swift:43-51` (sleep analysis) and `HealthKitBodyMassClient.swift:76-80` (body mass). Then:

```swift
import HealthKit
import IronroadAppOrchestration

/// One Apple permission sheet for everything the welcome asks for. Each
/// store still makes its own request afterwards, which HealthKit answers
/// without a second sheet because the types are already decided.
enum HealthKitFirstRunAuthorizer {
    static func requestRead(for sources: [FirstRunHealthSource]) async throws {
        let types = readTypes(for: sources)
        guard HKHealthStore.isHealthDataAvailable(), !types.isEmpty else { return }
        try await HKHealthStore().requestAuthorization(toShare: [], read: types)
    }
}
```

with `readTypes(for:)` returning the union described above (a `switch` per source).

- [ ] **Step 6: The health plate.** Four rows, each a `Toggle` bound through `choice.set`, labelled with `FirstRunCopy.healthActivity`, `.healthMindful`, `.healthSleep`, `.healthWeighIns`, disabled with caption `healthNeedsFullCode` when `!choice.isAvailable`. Primary `healthAsk`:

```swift
        Task {
            try? await HealthKitFirstRunAuthorizer.requestRead(for: choice.orderedChosen)
            for source in choice.orderedChosen {
                switch source {
                case .activity: await cardioAwards.setEnabled(true)
                case .mindful: await prayerAwards.enable()
                case .sleep: await recoveryEnergy.setSleepRecoveryEnabled(true)
                case .weighIns: await bodyMassSync.setEnabled(true)
                }
            }
            advance()
        }
```

Pass the four stores into `PhoneFirstRunScreen` from `PhoneRootScreen`, which already owns them; match each method's real signature and actor (some may not be `async`; drop `await` where so). Secondary `notNow` advances.

- [ ] **Step 7: Build and run app unit tests** (`-only-testing:IronroadTests`). Expected: PASS.

- [ ] **Step 8: Commit**

```bash
git add Apps/Shared/Orchestration/FirstRunHealthChoice.swift Apps/iOS/HealthKitFirstRunAuthorizer.swift Apps/iOS/PhoneFirstRunScreen.swift Apps/iOS/PhoneRootScreen.swift Tests/IronroadAppOrchestrationTests/FirstRunHealthChoiceTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Ask Apple Health once from the welcome"
```

---

### Task 6: The Energy forecast follows what the server does

**Files:**
- Modify: `Apps/Shared/RecoveryEnergyPresentation.swift:157-166`
- Modify: `Apps/iOS/PhoneEnergyCard.swift:51, :117, :136-138`
- Modify: `Apps/iOS/PhoneEnergyDetailScreen.swift:78, :94, :175`
- Modify: `Apps/iOS/PhoneHomeScreen.swift:55` (pass the newest workout's policy)
- Test: `AppsTests/Shared/EnergyForecastTests.swift`

**Interfaces:**
- Consumes: `WorkoutXPFinalizationPolicy` (`Sources/IronroadCore/RecoveryEnergyXP.swift:504-510`), `RecoveryEnergyXPTier`.
- Produces: `extension RecoveryEnergyXPTier { func nextWorkoutHeadline(policy: WorkoutXPFinalizationPolicy?) -> String? }`, `enum EnergyExplainer { static func howItWorks(policy: WorkoutXPFinalizationPolicy?) -> String }`, and `PhoneEnergyCard(store:latestPolicy:)`.

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import Ironroad
import IronroadCore

@Suite("Energy forecast")
struct EnergyForecastTests {
    @Test("With bonuses off, every balance forecasts full XP", arguments: [RecoveryEnergyXPTier.freshLegs, .normal, .lowEnergy, .exhausted])
    func neutral(tier: RecoveryEnergyXPTier) {
        #expect(tier.nextWorkoutHeadline(policy: .immediateNeutral) == "NEXT WORKOUT · FULL XP")
    }

    @Test("With bonuses on, the tiers keep their multipliers")
    func evidence() {
        #expect(RecoveryEnergyXPTier.freshLegs.nextWorkoutHeadline(policy: .energyEvidence) == "FRESH LEGS · 1.10× XP")
        #expect(RecoveryEnergyXPTier.exhausted.nextWorkoutHeadline(policy: .energyEvidence) == "EXHAUSTED · 0.25× XP")
    }

    @Test("Before any workout is stored, nothing is promised")
    func unknown() {
        #expect(RecoveryEnergyXPTier.freshLegs.nextWorkoutHeadline(policy: nil) == nil)
        #expect(EnergyExplainer.howItWorks(policy: nil).hasPrefix("When Energy bonuses are on:"))
    }

    @Test("The explainer says bonuses are off when they are")
    func explainerNeutral() {
        let text = EnergyExplainer.howItWorks(policy: .immediateNeutral)
        #expect(text.contains("Energy bonuses are switched off, so every workout earns full XP."))
        #expect(!text.contains("1.10"))
    }
}
```

- [ ] **Step 2: Run to verify failure.** Expected: build failure on the new signatures.

- [ ] **Step 3: Implement.** Replace the `nextWorkoutHeadline` computed property with:

```swift
extension RecoveryEnergyXPTier {
    /// The forecast for the next workout. The phone cannot read the
    /// server's policy ahead of time, so it follows the newest stored
    /// workout's own policy; with none stored it promises nothing.
    func nextWorkoutHeadline(policy: WorkoutXPFinalizationPolicy?) -> String? {
        switch policy {
        case .none: nil
        case .immediateNeutral: "NEXT WORKOUT · FULL XP"
        case .energyEvidence:
            switch self {
            case .freshLegs: "FRESH LEGS · 1.10× XP"
            case .normal: "NEXT WORKOUT · FULL XP"
            case .lowEnergy: "LOW ENERGY · 0.75× XP"
            case .exhausted: "EXHAUSTED · 0.25× XP"
            }
        }
    }
}

enum EnergyExplainer {
    static func howItWorks(policy: WorkoutXPFinalizationPolicy?) -> String {
        switch policy {
        case .immediateNeutral:
            "Energy is your recovery reserve. Workouts spend it; rest and sleep restore it. Energy bonuses are switched off, so every workout earns full XP. Energy never blocks a workout."
        case .energyEvidence:
            evidenceParagraph
        case .none:
            "When Energy bonuses are on: " + evidenceParagraph
        }
    }
}
```

Set `evidenceParagraph` to the exact current text at `PhoneEnergyDetailScreen.swift:175` (move it, do not reword it). If `WorkoutXPFinalizationPolicy` has further cases, add them to the switch mapping to the nearest truthful line and report them.

- [ ] **Step 4: Wire the surfaces.** `PhoneEnergyCard` and `PhoneEnergyDetailScreen` take `latestPolicy: WorkoutXPFinalizationPolicy?`; hide the forecast `Text` (and its accessibility fragment) when the headline is nil; the detail's paragraph uses `EnergyExplainer.howItWorks(policy:)`. `PhoneHomeScreen` passes the newest workout's `recoveryEnergyXP?.finalizationPolicy` from the same list the latest-workout card reads (around `:486`). Update the two previews in `PhoneEnergyCard.swift:151, :175` to pass `latestPolicy: .energyEvidence`.

- [ ] **Step 5: Run app unit tests** (`-only-testing:IronroadTests`). Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add Apps/Shared/RecoveryEnergyPresentation.swift Apps/iOS/PhoneEnergyCard.swift Apps/iOS/PhoneEnergyDetailScreen.swift Apps/iOS/PhoneHomeScreen.swift AppsTests/Shared/EnergyForecastTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Make the Energy forecast follow the server's real XP policy"
```

---

### Task 7: One "not connected" prompt everywhere

**Files:**
- Create: `Apps/iOS/PhoneConnectPrompt.swift`
- Modify: `Apps/Shared/SkillsAPIClient.swift:24-25`
- Modify: `Apps/iOS/PhoneHomeScreen.swift:213-218`, `Apps/iOS/PhoneSkillGridScreen.swift` (top of the grid), `Apps/iOS/PhoneAdventureLogScreen.swift:274-309`, `Apps/iOS/PhoneInventoryScreen.swift:84-86`, `Apps/iOS/PhoneEquipmentScreen.swift:57-58, :107`, `Apps/iOS/PhoneDiaryViews.swift:127`, `Sources/IronroadCore/Diaries/DiaryCopy.swift:191`, `Apps/iOS/PhoneStrengthStandardsView.swift:16`
- Test: `AppsTests/iOS/PhoneConnectPromptTests.swift`

**Interfaces:**
- Consumes: `\.openConnectWelcome` (Task 4), `FirstRunCopy.promptTitle/promptBody/promptAction` (Task 1).
- Produces: `struct PhoneConnectPrompt: View` (no parameters) with identifier `phone.connect-prompt` and button identifier `phone.connect-prompt.action`; `extension SkillsAPIError { var isNotConfigured: Bool }`.

- [ ] **Step 1: Write the failing test**

```swift
import Testing
@testable import Ironroad

@Suite("Connect prompt")
struct PhoneConnectPromptTests {
    @Test("The not-configured message is plain words, not an HTTPS instruction")
    func message() {
        let text = SkillsAPIError.notConfigured.errorDescription ?? ""
        #expect(text == "Ironroad isn't connected yet. Add your setup code in Settings → Connection.")
        #expect(!text.contains("HTTPS"))
        #expect(SkillsAPIError.notConfigured.isNotConfigured)
        #expect(!SkillsAPIError.transport.isNotConfigured)
    }
}
```

- [ ] **Step 2: Run to verify failure.** Expected: FAIL.

- [ ] **Step 3: Implement.** Change the `.notConfigured` description to the tested sentence and add `var isNotConfigured: Bool { self == .notConfigured }`. Create:

```swift
import IronroadCore
import SwiftUI

/// The one thing an unconnected screen says (spec §3): what is missing and
/// a button that opens the welcome at its Connect plate.
struct PhoneConnectPrompt: View {
    @Environment(\.openConnectWelcome) private var openConnectWelcome

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(FirstRunCopy.promptTitle)
                .font(IronroadStyle.gameFont(size: 14))
                .foregroundStyle(IronroadStyle.cream)
            Text(FirstRunCopy.promptBody)
                .font(IronroadStyle.gameFont(size: 13))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button(FirstRunCopy.promptAction) { openConnectWelcome() }
                .buttonStyle(.borderedProminent)
                .tint(IronroadStyle.progress)
                .accessibilityIdentifier("phone.connect-prompt.action")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IronroadStyle.inset, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.connect-prompt")
    }
}
```

If the project has a bronze game-button style (search `ButtonStyle` in `Apps/iOS`), use it in place of `.borderedProminent`.

- [ ] **Step 4: Place it.** Show `PhoneConnectPrompt()` instead of the existing text when the screen's error is `.notConfigured` (or the screen's view model reports no configuration):
  - Home: replace the `PhoneHomeStatePanel(title: "CONNECT IRONROAD", …)` branch.
  - Skills grid: above the tiles when `viewModel.errorMessage` corresponds to not configured (store the error enum, or compare against `SkillsAPIError.notConfigured.errorDescription`).
  - Adventure Log: when the load error is not configured, the prompt replaces "LOG UNAVAILABLE"/TRY AGAIN; other errors unchanged.
  - Inventory and Equipment: replace the bare error `Text` when not configured.
  - Challenges: change `DiaryCopy.notConnected` to "Connect Ironroad to see your diaries." and show the prompt beneath it; change the strength-standards line to "Connect Ironroad to see your strength standards."
  Run `swift test … --filter DisplayCopyRegistryTests` after the `DiaryCopy` change; it is a registered table.

- [ ] **Step 5: Run app unit tests and the SwiftPM filter above.** Expected: PASS. Update any test pinning the old not-configured sentence to the new one.

- [ ] **Step 6: Commit**

```bash
git add Apps/iOS/PhoneConnectPrompt.swift Apps/Shared/SkillsAPIClient.swift Apps/iOS/PhoneHomeScreen.swift Apps/iOS/PhoneSkillGridScreen.swift Apps/iOS/PhoneAdventureLogScreen.swift Apps/iOS/PhoneInventoryScreen.swift Apps/iOS/PhoneEquipmentScreen.swift Apps/iOS/PhoneDiaryViews.swift Apps/iOS/PhoneStrengthStandardsView.swift Sources/IronroadCore/Diaries/DiaryCopy.swift AppsTests/iOS/PhoneConnectPromptTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Replace unconnected dead ends with one connect prompt"
```

---

### Task 8: Copy that tells the truth

**Files:** each row of spec §5 T1–T24 except those already done in Tasks 6 and 7. Exact sites are in the spec table; the "on this server" and "app write key" lists are:
- "on this server" (T15): `Apps/iOS/PhoneItemLogScreen.swift:90`, `Apps/iOS/PhoneStrengthStandardsStore.swift:72`, `Apps/iOS/PhoneWorkoutSyncStatusViewModel.swift:12`, `Apps/Shared/BodyMassClient.swift:15`, `Apps/Shared/DecayPauseClient.swift:14`, `Apps/Shared/EquipmentDiscoveryClient.swift:101`, `Apps/watchOS/WatchResourceIsland.swift:116`, `Apps/watchOS/WatchWorkoutsRootScreen.swift:216`, `Apps/Shared/SkillsAPIClient.swift:42`, `Sources/IronroadCore/Diaries/DiaryCopy.swift:190`. Remove the words "on this server" / "for this server" and keep the rest of each sentence, e.g. "Your item log isn't available yet.", "Hevy import isn't set up yet.", "The diaries are not switched on yet."
- "app write key" (T20): `BodyMassHealthSyncStore.swift:296`, `CardioAwardStore.swift:768`, `PhoneAdventureLogScreen.swift:1004`, `PhoneAdventureLogViewModel.swift:229`, `PrayerAwardStore.swift:376`, `BodyMassClient.swift:11`, `EquipmentDiscoveryClient.swift:98`, `DecayPauseClient.swift:11`, `SkillsAPIClient.swift:27`, `WorkoutOutcomeClient.swift:24`, `LampSpendPresentation.swift:33`, `JourneyWalk.swift:330`. Create `Apps/Shared/Orchestration/ConnectionCopy.swift`:

```swift
/// One sentence for every action a read-only setup code cannot take, in
/// place of a dozen variations naming the "app write key" (spec §5 T20).
public enum ConnectionCopy {
    public static func needsFullAccess(to action: String) -> String {
        "To \(action), reconnect with a full setup code in Settings → Connection."
    }
}
```

and replace each message with `ConnectionCopy.needsFullAccess(to: "<action>")`, where the action is the verb phrase already in the old message ("rub lamps", "open drops", "record cardio XP", "record Prayer XP", "record Health weigh-ins", "record your weight", "equip or keep this find", "pause decay", "use Energy and equipment actions", "update notification preferences", "answer this question", "walk"). Files outside the orchestration target that cannot import it (check each target) inline the same sentence shape.

**Test:** `Tests/IronroadAppOrchestrationTests/ConnectionCopyTests.swift`:

```swift
import Testing
@testable import IronroadAppOrchestration

@Suite("Connection copy")
struct ConnectionCopyTests {
    @Test("No action message names a key")
    func noKeys() {
        let text = ConnectionCopy.needsFullAccess(to: "rub lamps")
        #expect(text == "To rub lamps, reconnect with a full setup code in Settings → Connection.")
        #expect(!text.lowercased().contains("key"))
    }
}
```

- [ ] **Step 1:** Write `ConnectionCopyTests`, run `swift test … --filter ConnectionCopyTests`, see it fail.
- [ ] **Step 2:** Create `ConnectionCopy.swift`; run; PASS.
- [ ] **Step 3:** Apply T1–T4: delete the four `releases.json` notes; confirm each of the four entries keeps at least one note; add today's line to the 2026-10-03 entry (create it at the top if absent): "New players get a welcome that connects them, and screens no longer promise locked features."
- [ ] **Step 4:** Apply T5–T6 (Wiki): filter the Move Points topic out of the topic list unless the same `previewsWorld` condition as `PhoneRootScreen` holds (expose it as `static var previewsWorld` on a small shared helper, or pass a `showsWorldTopics: Bool` into the Wiki screen from the root); edit the Energy paragraph.
- [ ] **Step 5:** Apply T7: remove the first `.accessibilityHint` on the nav button and make the remaining one `mapLocked && item == .map ? "Locked. The road is not open yet." : (selected == item ? "Closes this panel" : "Opens \(item.title)")`.
- [ ] **Step 6:** Apply T8–T14, T16–T19, T21–T22 exactly as the spec table gives them.
- [ ] **Step 7:** Apply T15 and T20 as listed above.
- [ ] **Step 8:** Apply T23: delete `PhoneLockedDestinationScreen` (`PhoneRootScreen.swift:1601-1657` region; confirm with a search that nothing references it). Apply T24 in `docs/operations/dev-server.md`.
- [ ] **Step 9:** Search the test trees for every old string you replaced (`grep -rn` each distinctive phrase in `Tests/`, `AppsTests/`) and update the pinning tests to the new wording, keeping each test's intent.
- [ ] **Step 10:** Run `swift test --scratch-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth/swiftpm` (full SwiftPM suite) and the app unit tests (`-only-testing:IronroadTests`). Expected: PASS.
- [ ] **Step 11: Commit**

```bash
git add -A Apps Sources Tests AppsTests docs/operations/dev-server.md Ironroad.xcodeproj/project.pbxproj
git commit -m "Make every reachable screen claim only what the build does"
```

---

### Task 9: UI tests, the full gate and review captures

**Files:**
- Create: `Tests/iOSUITests/IronroadFirstRunUITests.swift`
- Modify: UI tests that assumed the bare-gate launch (`IronroadUISmokeTests.swift:651-696`, `IronroadNativeReviewTests.swift:55, :84, :188`)

- [ ] **Step 1: Write the welcome UI test.** Launch with `["--ironroad-first-run"]` plus the same test-server environment the existing connection UI tests use (read `IronroadUISmokeTests.swift:335-437` for how they obtain and inject a setup code; reuse that helper). Steps: expect `phone.firstRun.welcome`; tap `phone.firstRun.primary`; expect `phone.firstRun.connect`; type the code into `phone.firstRun.code` and submit; expect `phone.firstRun.result` to exist; tap primary; on `phone.firstRun.alerts` (if shown) tap secondary; on `phone.firstRun.health` tap secondary; on `phone.firstRun.ready` tap primary; expect the Home panel (`phone.home.fitness`) to exist. A second test taps `phone.firstRun.secondary` on Connect ("I don't have a code"), then primary, and expects `phone.firstRun.ready` directly.
- [ ] **Step 2: Update launch-gate tests.** Where a test asserted the gate with no panel at launch, first close Home by tapping the Home tab, then assert the gate and the locked Map tab as before. Assert the Map tab's hint is "Locked. The road is not open yet." where the test reads hints.
- [ ] **Step 3: Run the UI tests touched**: `xcodebuild test … -only-testing:IronroadUITests/IronroadFirstRunUITests -only-testing:IronroadUITests/IronroadUISmokeTests -only-testing:IronroadUITests/IronroadNativeReviewTests`. Expected: PASS. Measure host load before blaming a hittability flake (see the project memory on UI tests on a shared Mac).
- [ ] **Step 4: Full gate**: `./scripts/test.sh` (it runs the brand check and `swift test`) and `python3 tools/art/validate_art.py`. Expected: PASS.
- [ ] **Step 5: Review captures.** On the iPhone 17 Pro simulator, capture each welcome plate, the Home prompt unconnected, the Energy card under a stored neutral workout, and What's New, into `design/reviews/2026-10-03-first-run-truth/` with a `README.md` listing what each shows. `validate_art.py` must still pass (captures under `design/reviews/` are evidence, not concepts).
- [ ] **Step 6: Commit**

```bash
git add Tests/iOSUITests design/reviews/2026-10-03-first-run-truth Ironroad.xcodeproj/project.pbxproj
git commit -m "Prove the welcome end to end and update launch tests"
```
