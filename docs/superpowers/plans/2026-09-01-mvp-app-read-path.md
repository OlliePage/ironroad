# MVP App Read Path Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The iPhone and watch skill grids show real levels fetched from the server instead of preview data.

**Architecture:** The server owns the canonical store and exposes `GET /skills`. The app is a read-only client: it fetches `SkillsResponse`, maps it to the `SkillSnapshot` the existing grid already renders, and caches the last successful response so the grid is never blank. Fitness level moves out of the preview file into `FitnessXPCore`, because it is shared maths and must not diverge between server and app.

**Tech Stack:** Swift 6, SwiftUI, URLSession, Keychain, swift-testing.

**Spec:** `fitness-xp-app-spec.md` (headline numbers, screens) and `HANDOVER.md`. **Prerequisite:** `docs/superpowers/plans/2026-09-01-mvp-server-ingest.md` must be complete and deployed — this plan consumes the `GET /skills` endpoint it builds.

> **Execution status (2026-09-01):** Implemented; the iPhone and watch targets
> build cleanly. The server read path is live at `https://fitness-xp.fly.dev`,
> where production data reached `totalLevel` 96 in the real-workout
> verification. The app never pulls workouts from Hevy: Hevy
> calls the server webhook, the server fetches and scores the workout, and both
> grids read `/skills`. Remaining device setup is entering the Fly URL and
> `READ_API_KEY` from the ignored local `.env` if not already configured, plus a
> paired-watch WatchConnectivity check. The checkboxes below are retained as the
> original implementation trail, not live status.

## Global Constraints

- **Swift 6.1 or later.** App targets build via `xcodebuild`, not `swift build`; the iOS platform SDK must be installed (`xcodebuild -downloadPlatform iOS`).
- **UK English** in all user-facing copy.
- **Shared maths lives in `FitnessXPCore`.** Anything the server also computes must not be reimplemented in `Apps/`.
- **No sync button anywhere.** The app fetches on appear and on foreground, never behind a user-triggered "sync" control.
- **Fail loudly, but never blankly.** A failed fetch shows an error *and* the last known levels, because a grid that empties itself on a flaky connection reads as lost progress.
- **The read key is a credential.** It goes in the Keychain, never `UserDefaults`, never the repository.
- **No coaching.** Display only.
- Existing tests must stay green. Run `swift test` for the package targets and `xcodebuild ... build` for the app targets.

---

### Task 1: Move fitness level into shared maths

`PreviewSkillState.fitnessLevel` currently implements a spec formula inside a preview fixture. The server will need the same number, and two implementations of a shared formula is exactly the drift the one-language decision exists to prevent.

**Files:**
- Create: `Sources/FitnessXPCore/HeadlineNumbers.swift`
- Modify: `Apps/Shared/PreviewSkillState.swift`
- Test: `Tests/FitnessXPCoreTests/HeadlineNumbersTests.swift`

**Interfaces:**
- Consumes: `Skill`, `Skill.lifting`.
- Produces: `public enum HeadlineNumbers` with `static func totalLevel(levelsBySkill: [Skill: Int]) -> Int` and `static func fitnessLevel(levelsBySkill: [Skill: Int]) -> Int`.

- [ ] **Step 1: Write the failing test**

```swift
import Testing

@testable import FitnessXPCore

private func levels(_ value: Int) -> [Skill: Int] {
    Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, value) })
}

@Suite("Headline numbers")
struct HeadlineNumbersTests {

    @Test("Total level sums every skill")
    func totalLevel() {
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: levels(1)) == Skill.allCases.count)
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: levels(10)) == Skill.allCases.count * 10)
    }

    @Test("Maximum total level is 1,485")
    func maximumTotalLevel() {
        // Fifteen skills, not the spec's fourteen — forearms was added because
        // Hevy tags it as a primary muscle group.
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: levels(99)) == 1_485)
    }

    @Test("A missing skill counts as level 1, never zero")
    func missingSkillIsLevelOne() {
        // Level 1 is the floor of the curve; a skill absent from the map has
        // simply never been trained.
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: [:]) == Skill.allCases.count)
    }

    @Test("Fitness level applies the spec's weighting")
    func fitnessLevelWeighting() {
        // fitness = 0.5 x base + 0.4 x cardio + 0.1 x passive,
        // where base = (mean(lifting) + min(lifting)) / 2
        var levelsBySkill = levels(50)
        levelsBySkill[.endurance] = 60
        levelsBySkill[.conditioning] = 40
        levelsBySkill[.flexibility] = 30
        levelsBySkill[.prayer] = 30

        // lifting all 50 -> base = 50; cardio = 50; passive = 30
        // 0.5*50 + 0.4*50 + 0.1*30 = 25 + 20 + 3 = 48
        #expect(HeadlineNumbers.fitnessLevel(levelsBySkill: levelsBySkill) == 48)
    }

    @Test("The worst lifting skill drags fitness level down")
    func worstSkillDrags() {
        // The whole point of the weighting: balance matters.
        var balanced = levels(50)
        balanced[.endurance] = 50
        balanced[.conditioning] = 50

        var lopsided = balanced
        lopsided[.calves] = 10

        #expect(
            HeadlineNumbers.fitnessLevel(levelsBySkill: lopsided)
                < HeadlineNumbers.fitnessLevel(levelsBySkill: balanced)
        )
    }

    @Test("An all-99 profile reaches fitness level 99")
    func maximumFitnessLevel() {
        #expect(HeadlineNumbers.fitnessLevel(levelsBySkill: levels(99)) == 99)
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — `cannot find 'HeadlineNumbers' in scope`.

- [ ] **Step 3: Write the implementation**

```swift
import Foundation

/// The two numbers at the top of the skill grid.
///
/// In `FitnessXPCore` rather than in the app, because the server computes them
/// too and a second implementation of a shared formula is precisely the drift
/// that one-language-end-to-end exists to prevent.
public enum HeadlineNumbers {

    /// Sum of all fifteen skill levels. Maximum 1,485.
    ///
    /// A skill absent from the map counts as level 1 — the floor of the curve
    /// — because absence means untrained, not nonexistent.
    public static func totalLevel(levelsBySkill: [Skill: Int]) -> Int {
        Skill.allCases.reduce(0) { $0 + (levelsBySkill[$1] ?? LevelCurve.minimumLevel) }
    }

    /// The combat-level analogue.
    ///
    /// ```
    /// base    = (mean(lifting levels) + min(lifting levels)) / 2
    /// cardio  = (endurance + conditioning) / 2
    /// fitness = 0.5 × base + 0.4 × cardio + 0.1 × (flexibility + prayer) / 2
    /// ```
    ///
    /// Weighted so balance matters and the worst skill drags. Since forearms
    /// became a skill it is a candidate to bind the `min` term.
    public static func fitnessLevel(levelsBySkill: [Skill: Int]) -> Int {
        func level(_ skill: Skill) -> Double {
            Double(levelsBySkill[skill] ?? LevelCurve.minimumLevel)
        }

        let lifting = Skill.lifting.map(level)
        guard !lifting.isEmpty else { return LevelCurve.minimumLevel }

        let mean = lifting.reduce(0, +) / Double(lifting.count)
        let base = (mean + (lifting.min() ?? 1)) / 2
        let cardio = (level(.endurance) + level(.conditioning)) / 2
        let passive = (level(.flexibility) + level(.prayer)) / 2

        return Int((0.5 * base + 0.4 * cardio + 0.1 * passive).rounded(.down))
    }
}
```

- [ ] **Step 4: Point the preview file at it**

In `Apps/Shared/PreviewSkillState.swift`, replace the `totalLevel` and `fitnessLevel` definitions with:

```swift
private static var levelsBySkill: [Skill: Int] {
    Dictionary(uniqueKeysWithValues: skills.map { ($0.skill, $0.level) })
}

static let totalLevel = HeadlineNumbers.totalLevel(levelsBySkill: levelsBySkill)
static let fitnessLevel = HeadlineNumbers.fitnessLevel(levelsBySkill: levelsBySkill)
```

- [ ] **Step 5: Run tests and build the app**

```bash
swift test 2>&1 | tail -3
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' -quiet build
```

Expected: tests PASS, build exit 0.

- [ ] **Step 6: Commit**

```bash
git add Sources/FitnessXPCore/HeadlineNumbers.swift Tests/FitnessXPCoreTests/HeadlineNumbersTests.swift Apps/Shared/PreviewSkillState.swift
git commit -m "Move the headline numbers into shared maths"
```

---

### Task 2: Skills API client

**Files:**
- Create: `Sources/FitnessXPCore/SkillsPayload.swift`
- Create: `Apps/Shared/SkillsAPIClient.swift`
- Test: `Tests/FitnessXPCoreTests/SkillsPayloadTests.swift`

**Interfaces:**
- Consumes: `SkillsResponse` JSON from the server's `GET /skills`.
- Produces:
  - In `FitnessXPCore`: `public struct SkillPayload: Codable, Sendable, Equatable` (`skill`, `displayName`, `level`, `earnedXP`, `grantedXP`, `totalXP`, `xpToNextLevel`, `progress`) and `public struct SkillsPayload: Codable, Sendable, Equatable` (`skills`, `totalLevel`).
  - In `Apps/Shared`: `struct SkillsAPIClient` with `init(baseURL:readKey:session:)` and `func skills() async throws -> SkillsPayload`; `enum SkillsAPIError: Error, LocalizedError`.

**Note:** `SkillPayload` deliberately mirrors the server's `SkillResponse` but lives in `FitnessXPCore` so both sides share one definition of the wire format. When implementing, change the server's `SkillsResponse.swift` to typealias these rather than declaring its own copies.

- [ ] **Step 1: Write the failing test**

```swift
import Foundation
import Testing

@testable import FitnessXPCore

@Suite("Skills payload")
struct SkillsPayloadTests {

    private let json = """
        {
          "skills": [
            {
              "skill": "chest", "displayName": "Chest", "level": 40,
              "earnedXP": 37224.0, "grantedXP": 0.0, "totalXP": 37224.0,
              "xpToNextLevel": 4374, "progress": 0.0
            },
            {
              "skill": "prayer", "displayName": "Prayer", "level": 99,
              "earnedXP": 13034431.0, "grantedXP": 0.0, "totalXP": 13034431.0,
              "xpToNextLevel": null, "progress": 1.0
            }
          ],
          "totalLevel": 139
        }
        """

    @Test("The server's response decodes")
    func decodes() throws {
        let payload = try JSONDecoder().decode(SkillsPayload.self, from: Data(json.utf8))
        #expect(payload.totalLevel == 139)
        #expect(payload.skills.count == 2)
        #expect(payload.skills[0].skill == "chest")
        #expect(payload.skills[0].level == 40)
    }

    @Test("A null xpToNextLevel means level 99")
    func nullXPToNextLevel() throws {
        let payload = try JSONDecoder().decode(SkillsPayload.self, from: Data(json.utf8))
        #expect(payload.skills[1].xpToNextLevel == nil)
        #expect(payload.skills[1].level == 99)
    }

    @Test("A payload round-trips through encoding")
    func roundTrips() throws {
        let original = try JSONDecoder().decode(SkillsPayload.self, from: Data(json.utf8))
        let encoded = try JSONEncoder().encode(original)
        #expect(try JSONDecoder().decode(SkillsPayload.self, from: encoded) == original)
    }

    @Test("An unknown skill name does not fail the whole payload")
    func unknownSkillName() throws {
        // `skill` is a string rather than the enum on purpose: a server that
        // adds a sixteenth skill must not make the app unable to show the
        // fifteen it knows.
        let extended = """
            {"skills":[{"skill":"newthing","displayName":"New Thing","level":5,
            "earnedXP":1.0,"grantedXP":0.0,"totalXP":1.0,"xpToNextLevel":10,
            "progress":0.1}],"totalLevel":5}
            """
        let payload = try JSONDecoder().decode(SkillsPayload.self, from: Data(extended.utf8))
        #expect(payload.skills[0].skill == "newthing")
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — `cannot find 'SkillsPayload' in scope`.

- [ ] **Step 3: Write the shared payload**

```swift
import Foundation

/// The wire format of `GET /skills`.
///
/// Shared by the server and the app so there is one definition rather than two
/// that can drift.
public struct SkillPayload: Codable, Sendable, Equatable {
    public let skill: String
    public let displayName: String
    public let level: Int
    public let earnedXP: Double
    public let grantedXP: Double
    public let totalXP: Double
    /// Nil at 99.
    public let xpToNextLevel: Int?
    public let progress: Double

    public init(
        skill: String, displayName: String, level: Int,
        earnedXP: Double, grantedXP: Double, totalXP: Double,
        xpToNextLevel: Int?, progress: Double
    ) {
        self.skill = skill
        self.displayName = displayName
        self.level = level
        self.earnedXP = earnedXP
        self.grantedXP = grantedXP
        self.totalXP = totalXP
        self.xpToNextLevel = xpToNextLevel
        self.progress = progress
    }

    /// Nil when the server names a skill this build does not know. Not an
    /// error: the app shows the skills it understands rather than refusing the
    /// whole payload.
    public var resolvedSkill: Skill? { Skill(rawValue: skill) }
}

public struct SkillsPayload: Codable, Sendable, Equatable {
    public let skills: [SkillPayload]
    public let totalLevel: Int

    public init(skills: [SkillPayload], totalLevel: Int) {
        self.skills = skills
        self.totalLevel = totalLevel
    }
}
```

- [ ] **Step 4: Write the client**

```swift
import FitnessXPCore
import Foundation

enum SkillsAPIError: Error, LocalizedError, Equatable {
    case notConfigured
    case unauthorised
    case server(status: Int)
    case transport(String)
    case malformedResponse

    /// UK English, and specific enough to act on. "Something went wrong" would
    /// leave you unable to tell an expired key from a flat battery.
    var errorDescription: String? {
        switch self {
        case .notConfigured:
            "No server address is set. Add it in Settings."
        case .unauthorised:
            "The server rejected the access key. Check it in Settings."
        case .server(let status):
            "The server returned an error (HTTP \(status))."
        case .transport(let detail):
            "Couldn’t reach the server: \(detail)"
        case .malformedResponse:
            "The server’s response couldn’t be read."
        }
    }
}

struct SkillsAPIClient: Sendable {
    private let baseURL: URL
    private let readKey: String
    private let session: URLSession

    init(baseURL: URL, readKey: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.readKey = readKey
        self.session = session
    }

    func skills() async throws -> SkillsPayload {
        var request = URLRequest(url: baseURL.appendingPathComponent("skills"))
        request.setValue(readKey, forHTTPHeaderField: "Authorization")
        // Short: this runs on app open, and a spinner that hangs for a minute
        // is worse than a clear failure over the cached grid.
        request.timeoutInterval = 15

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SkillsAPIError.transport(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw SkillsAPIError.malformedResponse
        }
        switch http.statusCode {
        case 200..<300: break
        case 401, 403: throw SkillsAPIError.unauthorised
        default: throw SkillsAPIError.server(status: http.statusCode)
        }

        do {
            return try JSONDecoder().decode(SkillsPayload.self, from: data)
        } catch {
            throw SkillsAPIError.malformedResponse
        }
    }
}
```

- [ ] **Step 5: Point the server at the shared payload**

In `Sources/FitnessXPServer/SkillsResponse.swift`, delete the local `SkillResponse` and `SkillsResponse` declarations and replace with builders over the shared types:

```swift
import FitnessXPCore

extension SkillPayload {
    public init(totals: SkillTotals) {
        let total = Int(totals.total.rounded(.down))
        self.init(
            skill: totals.skill.rawValue,
            displayName: totals.skill.displayName,
            level: totals.level,
            earnedXP: totals.earned,
            grantedXP: totals.granted,
            totalXP: totals.total,
            xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: total),
            progress: LevelCurve.progressThroughLevel(fromXP: total)
        )
    }
}

extension SkillsPayload {
    public init(totals: [SkillTotals]) {
        self.init(
            skills: totals.map(SkillPayload.init(totals:)),
            totalLevel: totals.reduce(0) { $0 + $1.level }
        )
    }
}
```

Update `SkillsRouteTests` to decode `SkillsPayload` instead of `SkillsResponse`, and the route to build `SkillsPayload(totals:)`.

- [ ] **Step 6: Add the file to the Xcode project**

Add `Apps/Shared/SkillsAPIClient.swift` to both the `FitnessXP` and `FitnessXPWatch` targets in `FitnessXP.xcodeproj`, matching how `PixelIcon.swift` is registered.

- [ ] **Step 7: Run tests and build**

```bash
swift test 2>&1 | tail -3
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' -quiet build
```

- [ ] **Step 8: Commit**

```bash
git add Sources Apps Tests FitnessXP.xcodeproj
git commit -m "Share the skills wire format and add the app's API client"
```

---

### Task 3: Connection settings

**Files:**
- Create: `Apps/Shared/ConnectionSettings.swift`
- Create: `Apps/iOS/SettingsScreen.swift`
- Test: manual, via the simulator (Keychain access is not exercisable from the SwiftPM test targets).

**Interfaces:**
- Consumes: nothing.
- Produces: `final class ConnectionSettings: ObservableObject` with `@Published var serverURLString: String`, `var readKey: String`, `var configuration: (url: URL, key: String)?`, `func save()`.

- [ ] **Step 1: Write the settings store**

```swift
import Foundation
import Security

/// Where the app is pointed and how it authenticates.
///
/// The URL is ordinary preference data. The read key is a credential and goes
/// in the Keychain — it grants access to your whole training history, and
/// `UserDefaults` is a plist any backup can read.
@MainActor
final class ConnectionSettings: ObservableObject {
    private enum Keys {
        static let serverURL = "fitnessxp.serverURL"
        static let keychainAccount = "fitnessxp.readKey"
        static let keychainService = "fitnessxp"
    }

    @Published var serverURLString: String
    @Published var readKey: String

    init() {
        self.serverURLString = UserDefaults.standard.string(forKey: Keys.serverURL) ?? ""
        self.readKey = Self.loadKey() ?? ""
    }

    /// Nil until both halves are present and the URL parses.
    var configuration: (url: URL, key: String)? {
        guard !readKey.isEmpty,
              let url = URL(string: serverURLString),
              url.scheme != nil,
              url.host != nil
        else { return nil }
        return (url, readKey)
    }

    func save() {
        UserDefaults.standard.set(serverURLString, forKey: Keys.serverURL)
        Self.storeKey(readKey)
    }

    private static func loadKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keys.keychainService,
            kSecAttrAccount as String: Keys.keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func storeKey(_ key: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keys.keychainService,
            kSecAttrAccount as String: Keys.keychainAccount
        ]
        SecItemDelete(base as CFDictionary)
        guard !key.isEmpty else { return }

        var insert = base
        insert[kSecValueData as String] = Data(key.utf8)
        // The app refreshes in the background, so the key must be readable
        // without an unlock — but never leave the device.
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(insert as CFDictionary, nil)
    }
}
```

- [ ] **Step 2: Write the settings screen**

```swift
import SwiftUI

struct SettingsScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Server") {
                    TextField("https://fitness-xp.fly.dev", text: $settings.serverURLString)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)

                    SecureField("Access key", text: $settings.readKey)
                        .textContentType(.password)
                } footer: {
                    Text("The access key is the READ_API_KEY set on the server. It is stored in your keychain and never leaves this device.")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        settings.save()
                        dismiss()
                    }
                }
            }
        }
    }
}
```

- [ ] **Step 3: Add both files to the iOS target and build**

```bash
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' -quiet build
```

Expected: exit 0.

- [ ] **Step 4: Commit**

```bash
git add Apps FitnessXP.xcodeproj
git commit -m "Store the server address and access key"
```

---

### Task 4: Skill grid view model

**Files:**
- Create: `Apps/Shared/SkillGridViewModel.swift`
- Test: `Tests/FitnessXPCoreTests/SnapshotMappingTests.swift`

**Interfaces:**
- Consumes: `SkillsPayload`, `SkillsAPIClient`, `ConnectionSettings`, `HeadlineNumbers`.
- Produces:
  - In `FitnessXPCore`: `public struct SkillDisplayState: Sendable, Equatable` (`skill`, `level`, `progress`, `isLagging`) and `public static func displayStates(from payload: SkillsPayload, laggingThreshold: Int) -> [SkillDisplayState]` on `HeadlineNumbers`.
  - In `Apps/Shared`: `@MainActor final class SkillGridViewModel: ObservableObject` with `@Published private(set) var snapshots: [SkillSnapshot]`, `@Published private(set) var totalLevel: Int`, `@Published private(set) var fitnessLevel: Int`, `@Published private(set) var errorMessage: String?`, `@Published private(set) var isLoading: Bool`, `func refresh() async`.

- [ ] **Step 1: Write the failing test**

```swift
import Testing

@testable import FitnessXPCore

private func payload(_ levels: [(String, Int)]) -> SkillsPayload {
    SkillsPayload(
        skills: levels.map { name, level in
            SkillPayload(
                skill: name, displayName: name.capitalized, level: level,
                earnedXP: 0, grantedXP: 0, totalXP: 0,
                xpToNextLevel: 1, progress: 0.5
            )
        },
        totalLevel: levels.reduce(0) { $0 + $1.1 }
    )
}

@Suite("Snapshot mapping")
struct SnapshotMappingTests {

    @Test("Every known skill maps to a display state in grid order")
    func mapsInGridOrder() {
        let states = HeadlineNumbers.displayStates(
            from: payload(Skill.allCases.map { ($0.rawValue, 50) }),
            laggingThreshold: 10
        )
        #expect(states.map(\.skill) == Skill.allCases)
    }

    @Test("A skill missing from the payload appears at level 1")
    func missingSkillAppears() {
        // The grid is a fixed fifteen tiles that never re-sorts, so a gap in
        // the payload must not become a gap in the grid.
        let states = HeadlineNumbers.displayStates(
            from: payload([("chest", 50)]),
            laggingThreshold: 10
        )
        #expect(states.count == Skill.allCases.count)
        #expect(states.first { $0.skill == .back }?.level == 1)
    }

    @Test("A skill the app does not know is ignored rather than crashing")
    func unknownSkillIgnored() {
        let states = HeadlineNumbers.displayStates(
            from: payload([("chest", 50), ("newthing", 70)]),
            laggingThreshold: 10
        )
        #expect(states.count == Skill.allCases.count)
    }

    @Test("A lifting skill far below the lifting average is flagged as lagging")
    func laggingFlag() {
        var levels = Skill.lifting.map { ($0.rawValue, 50) }
        levels.append(("calves", 20))
        let states = HeadlineNumbers.displayStates(
            from: payload(levels.filter { $0.0 != "calves" } + [("calves", 20)]),
            laggingThreshold: 10
        )
        #expect(states.first { $0.skill == .calves }?.isLagging == true)
        #expect(states.first { $0.skill == .chest }?.isLagging == false)
    }

    @Test("Cardio and passive skills are never flagged as lagging")
    func onlyLiftingLags() {
        // The neglect comparison is against the *lifting* average; endurance
        // is not competing in that pool.
        let levels = Skill.allCases.map { ($0.rawValue, $0 == .prayer ? 5 : 60) }
        let states = HeadlineNumbers.displayStates(from: payload(levels), laggingThreshold: 10)
        #expect(states.first { $0.skill == .prayer }?.isLagging == false)
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — no member `displayStates`.

- [ ] **Step 3: Add the mapping to `HeadlineNumbers.swift`**

```swift
public struct SkillDisplayState: Sendable, Equatable {
    public let skill: Skill
    public let level: Int
    public let progress: Double
    /// More than `laggingThreshold` levels below the lifting average. Lifting
    /// only — the comparison is against that pool, not against cardio.
    public let isLagging: Bool

    public init(skill: Skill, level: Int, progress: Double, isLagging: Bool) {
        self.skill = skill
        self.level = level
        self.progress = progress
        self.isLagging = isLagging
    }
}

extension HeadlineNumbers {

    /// One state per skill, in fixed grid order.
    ///
    /// Skills absent from the payload appear at level 1 and skills the payload
    /// names but this build does not know are ignored — the grid is fifteen
    /// fixed tiles either way.
    public static func displayStates(
        from payload: SkillsPayload,
        laggingThreshold: Int = 10
    ) -> [SkillDisplayState] {
        var levels: [Skill: Int] = [:]
        var progress: [Skill: Double] = [:]
        for entry in payload.skills {
            guard let skill = entry.resolvedSkill else { continue }
            levels[skill] = entry.level
            progress[skill] = entry.progress
        }

        let liftingLevels = Skill.lifting.map { Double(levels[$0] ?? LevelCurve.minimumLevel) }
        let liftingAverage = liftingLevels.isEmpty
            ? 0
            : liftingLevels.reduce(0, +) / Double(liftingLevels.count)

        return Skill.allCases.map { skill in
            let level = levels[skill] ?? LevelCurve.minimumLevel
            return SkillDisplayState(
                skill: skill,
                level: level,
                progress: progress[skill] ?? 0,
                isLagging: skill.isLifting
                    && Double(level) < liftingAverage - Double(laggingThreshold)
            )
        }
    }
}
```

- [ ] **Step 4: Write the view model**

```swift
import FitnessXPCore
import Foundation

@MainActor
final class SkillGridViewModel: ObservableObject {
    @Published private(set) var snapshots: [SkillSnapshot] = []
    @Published private(set) var totalLevel = 0
    @Published private(set) var fitnessLevel = 0
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoadedOnce = false

    private let settings: ConnectionSettings
    private let cacheURL: URL = {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return directory.appendingPathComponent("skills.json")
    }()

    init(settings: ConnectionSettings) {
        self.settings = settings
        if let cached = loadCache() { apply(cached) }
    }

    /// Fetch. Never clears the grid on failure — an emptied grid reads as lost
    /// progress, which is exactly the wrong message on a flaky connection.
    func refresh() async {
        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let payload = try await SkillsAPIClient(
                baseURL: configuration.url,
                readKey: configuration.key
            ).skills()
            apply(payload)
            saveCache(payload)
            errorMessage = nil
        } catch {
            errorMessage = (error as? SkillsAPIError)?.errorDescription
                ?? error.localizedDescription
        }
    }

    private func apply(_ payload: SkillsPayload) {
        let states = HeadlineNumbers.displayStates(from: payload)
        snapshots = states.map {
            SkillSnapshot(
                skill: $0.skill,
                level: $0.level,
                progress: $0.progress,
                // Decay and pets are not in the MVP; both arrive with later work.
                decayDaysRemaining: nil,
                hasPet: false,
                isLagging: $0.isLagging
            )
        }
        let levels = Dictionary(uniqueKeysWithValues: states.map { ($0.skill, $0.level) })
        totalLevel = HeadlineNumbers.totalLevel(levelsBySkill: levels)
        fitnessLevel = HeadlineNumbers.fitnessLevel(levelsBySkill: levels)
        hasLoadedOnce = true
    }

    private func loadCache() -> SkillsPayload? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder().decode(SkillsPayload.self, from: data)
    }

    private func saveCache(_ payload: SkillsPayload) {
        guard let data = try? JSONEncoder().encode(payload) else { return }
        try? data.write(to: cacheURL, options: .atomic)
    }
}
```

- [ ] **Step 5: Run tests, add to targets, build**

```bash
swift test 2>&1 | tail -3
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' -quiet build
```

- [ ] **Step 6: Commit**

```bash
git add Sources Apps Tests FitnessXP.xcodeproj
git commit -m "Map server levels into the grid's display state"
```

---

### Task 5: Connect the grids

**Files:**
- Modify: `Apps/iOS/PhoneSkillGridScreen.swift`
- Modify: `Apps/iOS/FitnessXPApp.swift`
- Modify: `Apps/watchOS/WatchSkillGridScreen.swift`

**Interfaces:**
- Consumes: `SkillGridViewModel`, `ConnectionSettings`, `SettingsScreen`.
- Produces: no new types.

- [ ] **Step 1: Inject the view model at the app root**

```swift
import SwiftUI

@main
struct FitnessXPApp: App {
    @StateObject private var settings = ConnectionSettings()

    var body: some Scene {
        WindowGroup {
            PhoneSkillGridScreen(viewModel: SkillGridViewModel(settings: settings))
                .environmentObject(settings)
                .preferredColorScheme(.dark)
        }
    }
}
```

Note `SkillGridViewModel` is constructed inline here for simplicity; if SwiftUI warns about re-creation on redraw, hoist it into a second `@StateObject` initialised with the settings object.

- [ ] **Step 2: Replace preview data in `PhoneSkillGridScreen`**

Add the properties and lifecycle:

```swift
@ObservedObject var viewModel: SkillGridViewModel
@EnvironmentObject private var settings: ConnectionSettings
@State private var isShowingSettings = false
@Environment(\.scenePhase) private var scenePhase
```

Replace `PreviewSkillState.skills` in `skillPanel` with `viewModel.snapshots`, `PreviewSkillState.fitnessLevel` in `header` with `viewModel.fitnessLevel`, and the total-level banner's source with `viewModel.totalLevel`.

Replace the `PREVIEW DATA · STORE NOT CONNECTED` text with a status line:

```swift
private var statusLine: some View {
    Group {
        if let errorMessage = viewModel.errorMessage {
            // Loud, but over the cached grid rather than instead of it.
            Text(errorMessage.uppercased())
                .foregroundStyle(FitnessXPStyle.subdued)
        } else if viewModel.isLoading && !viewModel.hasLoadedOnce {
            Text("LOADING…").foregroundStyle(FitnessXPStyle.subdued)
        } else if !viewModel.hasLoadedOnce {
            Text("NOT CONNECTED · OPEN SETTINGS")
                .foregroundStyle(FitnessXPStyle.subdued)
        } else {
            EmptyView()
        }
    }
    .font(FitnessXPStyle.gameFont(size: 15))
    .padding(.top, 14)
    .padding(.bottom, 10)
}
```

Attach the fetch triggers to the outer `ZStack`. There is deliberately no sync button — a settled decision:

```swift
.task { await viewModel.refresh() }
.onChange(of: scenePhase) { _, phase in
    if phase == .active { Task { await viewModel.refresh() } }
}
.refreshable { await viewModel.refresh() }
.sheet(isPresented: $isShowingSettings) {
    SettingsScreen(settings: settings)
}
```

Add a settings affordance to `header` — a small gear button setting `isShowingSettings = true`.

Update the `#Preview` at the bottom of the file to keep working with sample data by constructing a view model seeded from `PreviewSkillState`; if that proves awkward, give `SkillGridViewModel` a `static func preview()` that applies `PreviewSkillState` directly and use it in the preview only.

- [ ] **Step 3: Do the same for the watch screen**

`WatchSkillGridScreen` takes the same `@ObservedObject var viewModel: SkillGridViewModel` and reads `viewModel.snapshots` and `viewModel.totalLevel`. The watch has no settings screen in the MVP. `ConnectionSettings` sends the phone's saved configuration through `WatchConnectivity`; the watch persists its own device-only Keychain copy and refreshes when that configuration changes.

- [ ] **Step 4: Build both targets**

```bash
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' -quiet build
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
    -destination 'generic/platform=watchOS Simulator' -quiet build
```

Expected: both exit 0.

- [ ] **Step 5: Verify against the live server**

Run the iOS app in the simulator. Enter the Fly URL and the `READ_API_KEY` in Settings. Expected: fifteen tiles showing real levels, total level matching `curl -H 'Authorization: <key>' https://fitness-xp.fly.dev/skills | jq '.totalLevel'`.

Then check the failure path: change the key to something wrong and reopen. Expected: the grid still shows the last known levels, with `THE SERVER REJECTED THE ACCESS KEY. CHECK IT IN SETTINGS.` beneath it.

- [ ] **Step 6: Commit**

```bash
git add Apps FitnessXP.xcodeproj
git commit -m "Show real levels in the phone and watch grids"
```

---

## Self-Review

**Spec coverage.** This plan covers the skill grid's headline numbers and tile
levels from real data, plus the settings needed to reach the server. Out of
scope and carried in `HANDOVER.md`: skill detail, workout log, bag, collection
log, pets, quests, diaries, widgets, the complication, decay markers, and pets
on tiles. `SkillSnapshot.decayDaysRemaining` and `hasPet` are populated with
`nil`/`false` because neither mechanic exists yet — the fields already exist on
the type and the tile already renders them, so wiring them later is additive.

**Known gaps.** `WatchConnectivity` is implemented, including immediate delivery
to a reachable watch and durable latest-context fallback, but end-to-end delivery
still needs a paired-device check; simulator compilation cannot prove the radio
transport. HealthKit-fed skills (endurance, conditioning, flexibility, prayer)
will show level 1 until the HealthKit adapter exists, because only lifting is
ingested — this is expected, not a bug, and worth remembering before concluding
the numbers are wrong.

**Type consistency.** `SkillsPayload`/`SkillPayload` (Task 2) are consumed by
`HeadlineNumbers.displayStates` (Task 4) and by the server's route, which is
migrated onto them in Task 2 Step 5. `SkillDisplayState` (Task 4) maps into the
existing `SkillSnapshot` (unchanged, in `PreviewSkillState.swift`).
`HeadlineNumbers.totalLevel`/`fitnessLevel` (Task 1) are used by the view model
in Task 4. `ConnectionSettings` (Task 3) is consumed in Tasks 4 and 5.
