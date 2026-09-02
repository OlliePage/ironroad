# World Map Shell Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the phone app's destination-switching shell with a persistent world map base layer, over which every existing destination is drawn as a retractable overlay.

**Architecture:** All decision logic — which overlay is open, how deep it is, where the camera sits, which nodes are revealed — lives as pure `Sendable` structs in the existing `FitnessXPAppOrchestration` target and is tested with `swift test`. SwiftUI reads those structs and renders. `PhoneRootScreen` keeps its stone chrome (top bar, side pillars, bottom bar) exactly as-is; only the content well between them changes, from a switch over destinations into a `ZStack` of map plus overlay.

**Tech Stack:** Swift 6.0 strict concurrency, SwiftUI, iOS 18.0 minimum, XcodeGen 2.46.0, swift-testing (`@Test`/`#expect`), XCTest for UI smoke tests.

**Spec:** `docs/product/2026-09-02-world-map-and-journey-progression.md`

## Global Constraints

- **UK English in all user-facing copy.** Non-negotiable, per `HANDOVER.md`.
- **Every constant is configurable, never inlined.** Reveal radius, camera easing, overlay inset and coverage thresholds are named static properties, not magic numbers at call sites.
- **`Apps/Shared/Orchestration` is compiled twice.** It is the SPM target `FitnessXPAppOrchestration` *and* it is swept into both app targets by `sources: - path: Apps/Shared` in `project.yml`. Consequences, all mandatory:
  - Files there may import only `Foundation` and `FitnessXPCore`. **Never `SwiftUI`, `UIKit` or `CoreGraphics`.**
  - Use `Double` for all geometry. Convert to `CGFloat` at the SwiftUI boundary.
  - App-target code uses these types **without an `import FitnessXPAppOrchestration`** — they are compiled in directly. Adding that import breaks the app build.
  - Everything must be `public` for the SPM tests, and `Sendable` for Swift 6.
- **The map is never dismissed.** There is no application state in which no map exists beneath the content. Spec invariant: the map is the base layer.
- **This plan ships no game mechanics.** No Move Points, no spending, no bosses, no death, no combat statistics. The avatar's position is a settable value with a debug-only source. Wiring it to earned progress is a separate plan.
- **No XP, level, award or ledger code is touched.** Spec invariant 14: the map is a projection and never writes XP.
- **Accessibility identifiers follow the established convention:** `phone.<area>.<element>`, matching `phone.navigation.home` and `phone.skills.screen` in `Tests/iOSUITests/FitnessXPUISmokeTests.swift`.
- **State is never conveyed by colour alone**, and overlays must remain legible with Reduce Transparency enabled.

## Verification commands

```sh
# Pure logic (Tasks 1-5). Fast, no simulator.
swift test --filter FitnessXPAppOrchestrationTests

# Whole package.
swift test

# iOS compile gate after any SwiftUI change (Tasks 6-9).
xcodegen generate
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

# watchOS compile gate. Apps/Shared is shared, so Orchestration changes
# must not break the Watch target.
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build

# UI smoke tests (Task 10). Needs a booted simulator, not a generic destination.
xcodebuild test -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'platform=iOS Simulator,name=iPhone 16'
```

If `swift test` fails to build every test file with `no such module '_Testing_Foundation'`, the machine has Command Line Tools without full Xcode. Use `./scripts/test.sh` instead; it detects that case and passes straight through to `swift test` otherwise.

## File Structure

**Create — pure logic, `FitnessXPAppOrchestration` target:**

| File | Responsibility |
|---|---|
| `Apps/Shared/Orchestration/ShellDestination.swift` | The destination enum, moved out of `PhoneRootScreen.swift` so both the app and its tests can see it. Titles, asset names, row membership. |
| `Apps/Shared/Orchestration/ShellOverlayPresentation.swift` | The overlay state machine. Which overlay is open, its remembered depth, whether the map stays visible, toggle semantics. |
| `Apps/Shared/Orchestration/WorldMapGeometry.swift` | Dependency-free `MapSize` and `MapPoint` value types. Exists so nothing else needs CoreGraphics. |
| `Apps/Shared/Orchestration/WorldMapCamera.swift` | Camera offset maths: centre the focus point in the unobscured area, clamped to the map's edges. |
| `Apps/Shared/Orchestration/WorldMapRegion.swift` | Region and node models, validation, and the authored Region 01 value. |
| `Apps/Shared/Orchestration/WorldMapReveal.swift` | Which nodes are revealed at a given position, and the guard that reveal always exceeds a single spend. |

**Create — SwiftUI, `FitnessXP` app target:**

| File | Responsibility |
|---|---|
| `Apps/iOS/WorldMap/WorldMapView.swift` | Renders the map plate, revealed nodes and the avatar, positioned by the camera. |
| `Apps/iOS/WorldMap/WorldMapNodeMarker.swift` | One node's pixel-art marker, in reached and unreached states. |
| `Apps/iOS/WorldMap/WorldMapAvatarMarker.swift` | The player figure and its glow. |
| `Apps/iOS/WorldMap/PhoneShellOverlay.swift` | The overlay container: scrim, partial-height inset, drag-to-dismiss, Reduce Transparency handling. |

**Create — tests:**

| File |
|---|
| `Tests/FitnessXPAppOrchestrationTests/ShellOverlayPresentationTests.swift` |
| `Tests/FitnessXPAppOrchestrationTests/WorldMapCameraTests.swift` |
| `Tests/FitnessXPAppOrchestrationTests/WorldMapRegionTests.swift` |
| `Tests/FitnessXPAppOrchestrationTests/WorldMapRevealTests.swift` |

**Modify:**

| File | Change |
|---|---|
| `Apps/iOS/PhoneRootScreen.swift` | Delete the private `PhoneDestination` enum and the `destinationContent` switch. Restructure the content well into a `ZStack` of map plus overlay. Drive navigation from `ShellOverlayPresentation`. |
| `Tests/iOSUITests/FitnessXPUISmokeTests.swift` | Add coverage for toggle-to-dismiss and for the map surviving beneath an open overlay. |
| `Apps/Shared/SkillAssets.xcassets/` | Add `WorldMapRegion01.imageset` and `WorldMapAvatar.imageset`. |

**No `project.yml` change is required.** Both `Apps/iOS` and `Apps/Shared` are already swept recursively, so new subdirectories are picked up. Run `xcodegen generate` anyway after adding files, because the checked-in `.pbxproj` lists sources explicitly.

---

### Task 1: Move the destination enum into the orchestration target

`PhoneDestination` is currently `private` inside `PhoneRootScreen.swift`, which makes the shell untestable. Move it first so every later task can refer to it.

**Files:**
- Create: `Apps/Shared/Orchestration/ShellDestination.swift`
- Modify: `Apps/iOS/PhoneRootScreen.swift` (delete the private `enum PhoneDestination` and its two `private extension` blocks; replace every `PhoneDestination` reference with `ShellDestination`)
- Test: `Tests/FitnessXPAppOrchestrationTests/ShellOverlayPresentationTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces: `ShellDestination` — a `public enum` with cases `map`, `home`, `skills`, `adventureLog`, `quests`, `inventory`, `wornEquipment`; properties `title: String`, `compactTitle: String`, `navigationAssetName: String`, `accessibilityIDComponent: String`, `seed: UInt64`; statics `topRow: [ShellDestination]`, `bottomRow: [ShellDestination]`.

- [ ] **Step 1: Write the failing test**

Create `Tests/FitnessXPAppOrchestrationTests/ShellOverlayPresentationTests.swift`:

```swift
@testable import FitnessXPAppOrchestration
import Foundation
import Testing

@Suite("Shell destinations")
struct ShellDestinationTests {
    @Test("Map is present and sits in the bottom row")
    func mapIsInTheBottomRow() {
        #expect(ShellDestination.allCases.contains(.map))
        #expect(ShellDestination.bottomRow.contains(.map))
    }

    @Test("Every destination except map appears in exactly one row")
    func rowsPartitionTheOverlayDestinations() {
        let rows = ShellDestination.topRow + ShellDestination.bottomRow
        for destination in ShellDestination.allCases {
            let appearances = rows.filter { $0 == destination }.count
            #expect(appearances == 1, "\(destination) appeared \(appearances) times")
        }
    }

    @Test("Accessibility identifiers match the existing UI test convention")
    func accessibilityComponentsAreStable() {
        #expect(ShellDestination.adventureLog.accessibilityIDComponent == "adventure-log")
        #expect(ShellDestination.wornEquipment.accessibilityIDComponent == "worn-equipment")
        #expect(ShellDestination.map.accessibilityIDComponent == "map")
    }

    @Test("Seeds are unique so stone textures do not repeat between buttons")
    func seedsAreUnique() {
        let seeds = ShellDestination.allCases.map(\.seed)
        #expect(Set(seeds).count == seeds.count)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter ShellDestinationTests`
Expected: FAIL — `cannot find 'ShellDestination' in scope`.

- [ ] **Step 3: Write the implementation**

Create `Apps/Shared/Orchestration/ShellDestination.swift`:

```swift
import Foundation

/// Every place the phone shell can show.
///
/// `map` is not an overlay. It is the base layer that is always beneath
/// everything else, so selecting it means "dismiss whatever is open" rather
/// than "navigate somewhere new".
public enum ShellDestination: String, CaseIterable, Identifiable, Sendable {
    case map
    case home
    case skills
    case adventureLog
    case quests
    case inventory
    case wornEquipment

    public var id: Self { self }

    public var title: String {
        switch self {
        case .map: "Map"
        case .home: "Home"
        case .skills: "Skills"
        case .adventureLog: "Adventure Log"
        case .quests: "Quests"
        case .inventory: "Inventory"
        case .wornEquipment: "Worn Equipment"
        }
    }

    public var compactTitle: String {
        switch self {
        case .adventureLog: "LOG"
        case .wornEquipment: "EQUIPMENT"
        default: title.uppercased()
        }
    }

    public var navigationAssetName: String {
        switch self {
        case .map: "NavMap"
        case .home: "NavHome"
        case .skills: "NavSkills"
        case .adventureLog: "NavLog"
        case .quests: "NavQuests"
        case .inventory: "NavInventory"
        case .wornEquipment: "NavEquipment"
        }
    }

    public var accessibilityIDComponent: String {
        switch self {
        case .map: "map"
        case .home: "home"
        case .skills: "skills"
        case .adventureLog: "adventure-log"
        case .quests: "quests"
        case .inventory: "inventory"
        case .wornEquipment: "worn-equipment"
        }
    }

    /// Deterministic seed for the stone texture on this destination's button.
    public var seed: UInt64 {
        UInt64(Self.allCases.firstIndex(of: self) ?? 0) + 2_000
    }

    public static let topRow: [ShellDestination] = [
        .skills, .quests, .inventory, .wornEquipment
    ]

    public static let bottomRow: [ShellDestination] = [
        .map, .home, .adventureLog
    ]
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter ShellDestinationTests`
Expected: PASS, 4 tests.

- [ ] **Step 5: Update `PhoneRootScreen.swift` to use the moved type**

In `Apps/iOS/PhoneRootScreen.swift`:
- Delete `private enum PhoneDestination: String, CaseIterable, Identifiable { ... }` entirely.
- Delete `private extension PhoneDestination { var accessibilityIDComponent ... }` entirely.
- Replace every remaining occurrence of `PhoneDestination` with `ShellDestination`.
- Do **not** add an import. `ShellDestination` is compiled into the app target directly.

`.map` is now in `bottomRow` and has no screen yet, so add a temporary case to the `destinationContent` switch to keep the file compiling. It is deleted in Task 9:

```swift
case .map:
    Color.clear
```

- [ ] **Step 6: Add the `NavMap` navigation asset**

Create `Apps/Shared/SkillAssets.xcassets/Navigation/NavMap.imageset/` with 1x, 2x and 3x PNGs, matching the structure of the existing `NavHome.imageset`. Use a folded-map pixel-art glyph in the same palette. Copy `Contents.json` from `NavHome.imageset` and change only the filenames.

- [ ] **Step 7: Verify both apps still build**

```sh
xcodegen generate
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Expected: both succeed. Xcode may print a benign AppIntents metadata message; that is not a failure.

- [ ] **Step 8: Commit**

```bash
git add Apps/Shared/Orchestration/ShellDestination.swift \
        Tests/FitnessXPAppOrchestrationTests/ShellOverlayPresentationTests.swift \
        Apps/iOS/PhoneRootScreen.swift \
        Apps/Shared/SkillAssets.xcassets/Navigation/NavMap.imageset \
        FitnessXP.xcodeproj/project.pbxproj
git commit -m "Move the shell destination enum into the orchestration target"
```

---

### Task 2: The overlay state machine

**Files:**
- Create: `Apps/Shared/Orchestration/ShellOverlayPresentation.swift`
- Test: `Tests/FitnessXPAppOrchestrationTests/ShellOverlayPresentationTests.swift` (append a suite)

**Interfaces:**
- Consumes: `ShellDestination` from Task 1.
- Produces: `ShellOverlayPresentation` — `init()`, `openDestination: ShellDestination?`, `isShowingMap: Bool`, `depth: Int`, `coverage: Coverage` (`.partial` / `.full`), `mapIsVisible: Bool`, `selectedButton: ShellDestination`, and mutating `select(_:)`, `dismiss()`, `push()`, `pop()`.

- [ ] **Step 1: Write the failing test**

Append to `Tests/FitnessXPAppOrchestrationTests/ShellOverlayPresentationTests.swift`:

```swift
@Suite("Shell overlay presentation")
struct ShellOverlayPresentationTests {
    @Test("The shell starts on the map with nothing open")
    func startsOnMap() {
        let shell = ShellOverlayPresentation()
        #expect(shell.isShowingMap)
        #expect(shell.openDestination == nil)
        #expect(shell.depth == 0)
        #expect(shell.selectedButton == .map)
    }

    @Test("Selecting a closed destination opens it over the map")
    func selectingOpensAnOverlay() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        #expect(shell.openDestination == .skills)
        #expect(!shell.isShowingMap)
        #expect(shell.depth == 1)
        #expect(shell.selectedButton == .skills)
    }

    @Test("Selecting the open destination again dismisses to the map")
    func theButtonIsAToggle() {
        var shell = ShellOverlayPresentation()
        shell.select(.inventory)
        shell.select(.inventory)
        #expect(shell.isShowingMap)
        #expect(shell.selectedButton == .map)
    }

    @Test("Selecting a different destination swaps directly without a map flash")
    func selectingAnotherSwapsDirectly() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.select(.quests)
        #expect(shell.openDestination == .quests)
        #expect(!shell.isShowingMap)
    }

    @Test("Selecting map dismisses whatever is open")
    func mapAlwaysDismisses() {
        var shell = ShellOverlayPresentation()
        shell.select(.wornEquipment)
        shell.select(.map)
        #expect(shell.isShowingMap)
    }

    @Test("Selecting map while already on the map is a no-op")
    func mapOnMapIsHarmless() {
        var shell = ShellOverlayPresentation()
        shell.select(.map)
        #expect(shell.isShowingMap)
        #expect(shell.depth == 0)
    }

    @Test("An overlay at its first level leaves a strip of map visible")
    func firstLevelIsPartial() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        #expect(shell.coverage == .partial)
        #expect(shell.mapIsVisible)
    }

    @Test("Pushing past the first level covers the map entirely")
    func secondLevelIsFullScreen() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        #expect(shell.depth == 2)
        #expect(shell.coverage == .full)
        #expect(!shell.mapIsVisible)
    }

    @Test("Popping back returns the map strip")
    func poppingRestoresPartial() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        shell.pop()
        #expect(shell.depth == 1)
        #expect(shell.coverage == .partial)
    }

    @Test("Popping never falls below the overlay's own first level")
    func popIsFloored() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.pop()
        shell.pop()
        #expect(shell.depth == 1)
        #expect(shell.openDestination == .skills)
    }

    @Test("The toggle dismisses from any depth, not just the first")
    func toggleDismissesFromDepth() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        shell.push()
        shell.select(.skills)
        #expect(shell.isShowingMap)
    }

    @Test("Reopening an overlay restores the depth it was left at")
    func depthIsRemembered() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        shell.select(.skills)      // dismiss to map
        shell.select(.quests)      // somewhere else entirely
        shell.select(.skills)      // back again
        #expect(shell.depth == 2)
        #expect(shell.coverage == .full)
    }

    @Test("Depths are remembered per destination and do not leak between them")
    func depthsAreIndependent() {
        var shell = ShellOverlayPresentation()
        shell.select(.skills)
        shell.push()
        shell.select(.quests)
        #expect(shell.depth == 1)
    }

    @Test("Push and pop on the map are ignored")
    func depthChangesNeedAnOpenOverlay() {
        var shell = ShellOverlayPresentation()
        shell.push()
        shell.pop()
        #expect(shell.isShowingMap)
        #expect(shell.depth == 0)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter ShellOverlayPresentationTests`
Expected: FAIL — `cannot find 'ShellOverlayPresentation' in scope`.

- [ ] **Step 3: Write the implementation**

Create `Apps/Shared/Orchestration/ShellOverlayPresentation.swift`:

```swift
import Foundation

/// Pure presentation state for the map-first phone shell.
///
/// The world map is the base layer and is never dismissed, so this type models
/// what is drawn *over* it rather than where the user is. Selecting the
/// destination that is already open dismisses back to the map, which makes each
/// navigation button a toggle rather than a separate place to be.
///
/// Depth is remembered per destination so that leaving a screen and returning
/// to it later lands where the user left off rather than resetting.
public struct ShellOverlayPresentation: Sendable, Equatable {
    /// How much of the map an open overlay is allowed to cover.
    public enum Coverage: Sendable, Equatable {
        /// A strip of map stays visible above the overlay and keeps animating.
        case partial
        /// The overlay has been pushed past its first level and covers the map.
        case full
    }

    /// Depth at which an overlay stops leaving a strip of map showing.
    /// One level deep is a sheet; anything deeper is a full-screen push with a
    /// conventional back button.
    public static let fullScreenDepth = 2

    public private(set) var openDestination: ShellDestination?
    private var rememberedDepth: [ShellDestination: Int] = [:]

    public init() {}

    public var isShowingMap: Bool { openDestination == nil }

    /// Zero on the map; at least one whenever an overlay is open.
    public var depth: Int {
        guard let openDestination else { return 0 }
        return rememberedDepth[openDestination] ?? 1
    }

    public var coverage: Coverage {
        depth >= Self.fullScreenDepth ? .full : .partial
    }

    public var mapIsVisible: Bool { coverage == .partial }

    /// Which navigation button should render as selected.
    public var selectedButton: ShellDestination { openDestination ?? .map }

    public mutating func select(_ destination: ShellDestination) {
        guard destination != .map, destination != openDestination else {
            dismiss()
            return
        }
        openDestination = destination
        if rememberedDepth[destination] == nil {
            rememberedDepth[destination] = 1
        }
    }

    public mutating func dismiss() {
        openDestination = nil
    }

    public mutating func push() {
        guard let openDestination else { return }
        rememberedDepth[openDestination] = depth + 1
    }

    public mutating func pop() {
        guard let openDestination else { return }
        rememberedDepth[openDestination] = max(1, depth - 1)
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter ShellOverlayPresentationTests`
Expected: PASS, 14 tests.

- [ ] **Step 5: Commit**

```bash
git add Apps/Shared/Orchestration/ShellOverlayPresentation.swift \
        Tests/FitnessXPAppOrchestrationTests/ShellOverlayPresentationTests.swift
git commit -m "Add the shell overlay presentation state machine"
```

---

### Task 3: Camera geometry

**Files:**
- Create: `Apps/Shared/Orchestration/WorldMapGeometry.swift`
- Create: `Apps/Shared/Orchestration/WorldMapCamera.swift`
- Test: `Tests/FitnessXPAppOrchestrationTests/WorldMapCameraTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces: `MapSize(width:height:)`, `MapPoint(x:y:)` (both `public`, `Sendable`, `Equatable`, `Codable`); `WorldMapCamera(content:viewport:obscuredBottomFraction:)` with `func offset(focusing: MapPoint) -> MapPoint`.

**Why the obscured fraction matters:** when an overlay covers the bottom of the screen, the avatar must sit in the middle of what is still *visible*, not the middle of the screen. Without this the player is hidden behind the overlay whenever one is open, which is the whole point of keeping a map strip.

- [ ] **Step 1: Write the failing test**

Create `Tests/FitnessXPAppOrchestrationTests/WorldMapCameraTests.swift`:

```swift
@testable import FitnessXPAppOrchestration
import Foundation
import Testing

@Suite("World map camera")
struct WorldMapCameraTests {
    private let content = MapSize(width: 1_024, height: 4_096)
    private let viewport = MapSize(width: 390, height: 700)

    @Test("A focus point in open country is centred in the viewport")
    func centresTheFocus() {
        let camera = WorldMapCamera(content: content, viewport: viewport)
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 2_000))
        #expect(offset.x == 195 - 512)
        #expect(offset.y == 350 - 2_000)
    }

    @Test("The camera never scrolls past the top of the map")
    func clampsAtTheTop() {
        let camera = WorldMapCamera(content: content, viewport: viewport)
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 10))
        #expect(offset.y == 0)
    }

    @Test("The camera never scrolls past the bottom of the map")
    func clampsAtTheBottom() {
        let camera = WorldMapCamera(content: content, viewport: viewport)
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 4_090))
        #expect(offset.y == viewport.height - content.height)
    }

    @Test("The camera never scrolls past the left or right edge")
    func clampsHorizontally() {
        let camera = WorldMapCamera(content: content, viewport: viewport)
        #expect(camera.offset(focusing: MapPoint(x: 0, y: 2_000)).x == 0)
        #expect(
            camera.offset(focusing: MapPoint(x: 1_024, y: 2_000)).x
                == viewport.width - content.width
        )
    }

    @Test("Content narrower than the viewport is pinned rather than floated")
    func smallContentIsPinned() {
        let camera = WorldMapCamera(
            content: MapSize(width: 200, height: 300),
            viewport: viewport
        )
        let offset = camera.offset(focusing: MapPoint(x: 100, y: 150))
        #expect(offset.x == 0)
        #expect(offset.y == 0)
    }

    @Test("An open overlay lifts the focus into the visible strip")
    func obscuredBottomLiftsTheFocus() {
        let camera = WorldMapCamera(
            content: content,
            viewport: viewport,
            obscuredBottomFraction: 0.6
        )
        // 40% of 700 is 280 visible, so the focus centres at y = 140.
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 2_000))
        #expect(offset.y == 140 - 2_000)
    }

    @Test("A fully obscured viewport does not divide by zero")
    func fullyObscuredIsSafe() {
        let camera = WorldMapCamera(
            content: content,
            viewport: viewport,
            obscuredBottomFraction: 1.0
        )
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 2_000))
        #expect(offset.y.isFinite)
    }

    @Test("The obscured fraction is clamped to a sane range")
    func obscuredFractionIsClamped() {
        let over = WorldMapCamera(
            content: content, viewport: viewport, obscuredBottomFraction: 4.0
        )
        let under = WorldMapCamera(
            content: content, viewport: viewport, obscuredBottomFraction: -2.0
        )
        #expect(over.obscuredBottomFraction == 1.0)
        #expect(under.obscuredBottomFraction == 0.0)
    }

    @Test("A zero-sized viewport produces a finite offset")
    func zeroViewportIsSafe() {
        let camera = WorldMapCamera(
            content: content,
            viewport: MapSize(width: 0, height: 0)
        )
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 2_000))
        #expect(offset.x.isFinite)
        #expect(offset.y.isFinite)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter WorldMapCameraTests`
Expected: FAIL — `cannot find 'MapSize' in scope`.

- [ ] **Step 3: Write the geometry types**

Create `Apps/Shared/Orchestration/WorldMapGeometry.swift`:

```swift
import Foundation

/// Dependency-free geometry for the world map.
///
/// These exist rather than `CGSize`/`CGPoint` because this target is shared
/// with the server-side package and must not import CoreGraphics. Conversion
/// to CoreGraphics happens at the SwiftUI boundary and nowhere else.
public struct MapSize: Sendable, Equatable, Codable {
    public let width: Double
    public let height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct MapPoint: Sendable, Equatable, Codable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = MapPoint(x: 0, y: 0)
}
```

- [ ] **Step 4: Write the camera**

Create `Apps/Shared/Orchestration/WorldMapCamera.swift`:

```swift
import Foundation

/// Where to draw the map so that a chosen point sits in view.
///
/// The camera follows the avatar rather than the avatar moving within a fixed
/// map, so there is always travelled ground behind and unrevealed route ahead.
/// Offsets are clamped to the map's edges so the viewport never shows past it.
public struct WorldMapCamera: Sendable, Equatable {
    public let content: MapSize
    public let viewport: MapSize

    /// Fraction of the viewport's height hidden behind an open overlay, `0...1`.
    /// The focus point is centred in what remains visible.
    public let obscuredBottomFraction: Double

    public init(
        content: MapSize,
        viewport: MapSize,
        obscuredBottomFraction: Double = 0
    ) {
        self.content = content
        self.viewport = viewport
        self.obscuredBottomFraction = min(1, max(0, obscuredBottomFraction))
    }

    /// Height of the strip of viewport not covered by an overlay.
    public var visibleHeight: Double {
        viewport.height * (1 - obscuredBottomFraction)
    }

    public func offset(focusing focus: MapPoint) -> MapPoint {
        MapPoint(
            x: clamp(
                viewport.width / 2 - focus.x,
                span: viewport.width,
                content: content.width
            ),
            y: clamp(
                visibleHeight / 2 - focus.y,
                span: viewport.height,
                content: content.height
            )
        )
    }

    /// Content is drawn at `offset`. To keep the viewport covered the offset
    /// must be at most zero and at least `span - content`. When the content is
    /// smaller than the viewport that range inverts, so pin it to zero.
    private func clamp(_ proposed: Double, span: Double, content: Double) -> Double {
        guard content > span else { return 0 }
        return min(0, max(span - content, proposed))
    }
}
```

- [ ] **Step 5: Run test to verify it passes**

Run: `swift test --filter WorldMapCameraTests`
Expected: PASS, 9 tests.

- [ ] **Step 6: Commit**

```bash
git add Apps/Shared/Orchestration/WorldMapGeometry.swift \
        Apps/Shared/Orchestration/WorldMapCamera.swift \
        Tests/FitnessXPAppOrchestrationTests/WorldMapCameraTests.swift
git commit -m "Add clamped world map camera geometry"
```

---

### Task 4: The region model and its validation

**Files:**
- Create: `Apps/Shared/Orchestration/WorldMapRegion.swift`
- Test: `Tests/FitnessXPAppOrchestrationTests/WorldMapRegionTests.swift`

**Interfaces:**
- Consumes: `MapSize`, `MapPoint` from Task 3.
- Produces: `WorldMapNode` (`id`, `kind`, `legIndex`, `position`), `WorldMapNode.Kind` (`waypoint`, `campfire`, `merchant`, `treasure`, `event`, `boss`), `WorldMapRegion` (`id`, `name`, `contentSize`, `nodes`), `WorldMapRegion.ValidationError`, `func validate() throws`, `func node(atLegIndex:) -> WorldMapNode?`, `var legCount: Int`, and the authored `WorldMapRegion.lowlands`.

**Why validation is a task rather than a nicety:** regions are authored by hand. A node placed off the map, a duplicate identifier, or a boss that is not last would otherwise fail silently and render a map that quietly does not work. The validation runs in a test against the shipped region, so an authoring mistake fails the build rather than the app.

- [ ] **Step 1: Write the failing test**

Create `Tests/FitnessXPAppOrchestrationTests/WorldMapRegionTests.swift`:

```swift
@testable import FitnessXPAppOrchestration
import Foundation
import Testing

@Suite("World map region")
struct WorldMapRegionTests {
    private func node(
        _ id: String,
        _ kind: WorldMapNode.Kind,
        leg: Int,
        x: Double = 500,
        y: Double = 500
    ) -> WorldMapNode {
        WorldMapNode(id: id, kind: kind, legIndex: leg, position: MapPoint(x: x, y: y))
    }

    private func region(_ nodes: [WorldMapNode]) -> WorldMapRegion {
        WorldMapRegion(
            id: "test",
            name: "Test",
            contentSize: MapSize(width: 1_024, height: 4_096),
            nodes: nodes
        )
    }

    @Test("A well-formed region validates")
    func wellFormedRegionValidates() throws {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1),
            node("anvil", .boss, leg: 2)
        ])
        try subject.validate()
    }

    @Test("Duplicate node identifiers are rejected")
    func duplicateIDsAreRejected() {
        let subject = region([
            node("same", .waypoint, leg: 0),
            node("same", .campfire, leg: 1),
            node("anvil", .boss, leg: 2)
        ])
        #expect(throws: WorldMapRegion.ValidationError.duplicateNodeID("same")) {
            try subject.validate()
        }
    }

    @Test("A node positioned off the map is rejected")
    func offMapNodesAreRejected() {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1, x: 2_000),
            node("anvil", .boss, leg: 2)
        ])
        #expect(throws: WorldMapRegion.ValidationError.nodeOutsideContent("fire")) {
            try subject.validate()
        }
    }

    @Test("A negative leg index is rejected")
    func negativeLegIndexIsRejected() {
        let subject = region([
            node("start", .waypoint, leg: -1),
            node("anvil", .boss, leg: 0)
        ])
        #expect(throws: WorldMapRegion.ValidationError.negativeLegIndex("start")) {
            try subject.validate()
        }
    }

    @Test("A region with no boss is rejected")
    func missingBossIsRejected() {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1)
        ])
        #expect(throws: WorldMapRegion.ValidationError.missingBoss) {
            try subject.validate()
        }
    }

    @Test("A boss that is not the furthest node is rejected")
    func bossMustBeLast() {
        let subject = region([
            node("anvil", .boss, leg: 0),
            node("fire", .campfire, leg: 1)
        ])
        #expect(throws: WorldMapRegion.ValidationError.bossIsNotFurthest("anvil")) {
            try subject.validate()
        }
    }

    @Test("A region with no campfire is rejected because death needs a respawn")
    func campfireIsRequired() {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("anvil", .boss, leg: 1)
        ])
        #expect(throws: WorldMapRegion.ValidationError.noCampfire) {
            try subject.validate()
        }
    }

    @Test("Leg indexes must be contiguous from zero")
    func legIndexesAreContiguous() {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1),
            node("anvil", .boss, leg: 4)
        ])
        #expect(throws: WorldMapRegion.ValidationError.legIndexGap(2)) {
            try subject.validate()
        }
    }

    @Test("A node can be found by its leg index")
    func lookupByLegIndex() {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1),
            node("anvil", .boss, leg: 2)
        ])
        #expect(subject.node(atLegIndex: 1)?.id == "fire")
        #expect(subject.node(atLegIndex: 99) == nil)
    }

    @Test("Leg count is the number of legs, not the number of nodes")
    func legCountIsDerived() {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1),
            node("anvil", .boss, leg: 2)
        ])
        #expect(subject.legCount == 3)
    }

    @Test("A region round-trips through JSON unchanged")
    func regionIsCodable() throws {
        let subject = WorldMapRegion.lowlands
        let data = try JSONEncoder().encode(subject)
        let restored = try JSONDecoder().decode(WorldMapRegion.self, from: data)
        #expect(restored == subject)
    }

    @Test("The shipped Lowlands region is valid")
    func shippedRegionIsValid() throws {
        try WorldMapRegion.lowlands.validate()
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter WorldMapRegionTests`
Expected: FAIL — `cannot find 'WorldMapNode' in scope`.

- [ ] **Step 3: Write the implementation**

Create `Apps/Shared/Orchestration/WorldMapRegion.swift`:

```swift
import Foundation

/// One landmark on a region's route.
///
/// Landmarks sit *on* the trail rather than beside it: the route runs up to a
/// node and away from it, because a node is a place the avatar lands rather
/// than scenery it passes.
public struct WorldMapNode: Sendable, Equatable, Codable, Identifiable {
    public enum Kind: String, Sendable, Equatable, Codable, CaseIterable {
        case waypoint
        case campfire
        case merchant
        case treasure
        case event
        case boss
    }

    public let id: String
    public let kind: Kind
    /// Distance along the route, counted in legs from the region's entrance.
    public let legIndex: Int
    /// Position in the map plate's own coordinate space, origin top-left.
    public let position: MapPoint

    public init(id: String, kind: Kind, legIndex: Int, position: MapPoint) {
        self.id = id
        self.kind = kind
        self.legIndex = legIndex
        self.position = position
    }
}

/// An authored stretch of the world with one boss at its end.
///
/// Procedural regions later emit this same structure, so authored regions are
/// hand-written instances of what a generator will produce rather than a
/// separate representation.
public struct WorldMapRegion: Sendable, Equatable, Codable, Identifiable {
    public enum ValidationError: Error, Equatable {
        case duplicateNodeID(String)
        case nodeOutsideContent(String)
        case negativeLegIndex(String)
        case legIndexGap(Int)
        case missingBoss
        case bossIsNotFurthest(String)
        case noCampfire
    }

    public let id: String
    public let name: String
    public let contentSize: MapSize
    public let nodes: [WorldMapNode]

    public init(id: String, name: String, contentSize: MapSize, nodes: [WorldMapNode]) {
        self.id = id
        self.name = name
        self.contentSize = contentSize
        self.nodes = nodes
    }

    public var legCount: Int {
        (nodes.map(\.legIndex).max() ?? -1) + 1
    }

    public func node(atLegIndex index: Int) -> WorldMapNode? {
        nodes.first { $0.legIndex == index }
    }

    /// Regions are authored by hand, so a mistake must fail a test rather than
    /// render a map that quietly does not work.
    public func validate() throws {
        var seen = Set<String>()
        for node in nodes {
            guard seen.insert(node.id).inserted else {
                throw ValidationError.duplicateNodeID(node.id)
            }
            guard node.legIndex >= 0 else {
                throw ValidationError.negativeLegIndex(node.id)
            }
            let inside = node.position.x >= 0
                && node.position.y >= 0
                && node.position.x <= contentSize.width
                && node.position.y <= contentSize.height
            guard inside else {
                throw ValidationError.nodeOutsideContent(node.id)
            }
        }

        let occupied = Set(nodes.map(\.legIndex))
        for leg in 0..<legCount where !occupied.contains(leg) {
            throw ValidationError.legIndexGap(leg)
        }

        guard let boss = nodes.first(where: { $0.kind == .boss }) else {
            throw ValidationError.missingBoss
        }
        guard boss.legIndex == legCount - 1 else {
            throw ValidationError.bossIsNotFurthest(boss.id)
        }
        guard nodes.contains(where: { $0.kind == .campfire }) else {
            throw ValidationError.noCampfire
        }
    }
}

public extension WorldMapRegion {
    /// The first authored region. Positions are in the coordinate space of the
    /// `WorldMapRegion01` plate and must be re-measured if that art is replaced.
    static let lowlands = WorldMapRegion(
        id: "lowlands",
        name: "The Lowlands",
        contentSize: MapSize(width: 1_024, height: 3_072),
        nodes: [
            WorldMapNode(id: "gate",     kind: .waypoint,  legIndex: 0, position: MapPoint(x: 512, y: 2_880)),
            WorldMapNode(id: "banner",   kind: .waypoint,  legIndex: 1, position: MapPoint(x: 512, y: 2_640)),
            WorldMapNode(id: "hearth",   kind: .campfire,  legIndex: 2, position: MapPoint(x: 486, y: 2_390)),
            WorldMapNode(id: "pedlar",   kind: .merchant,  legIndex: 3, position: MapPoint(x: 548, y: 2_140)),
            WorldMapNode(id: "crossing", kind: .waypoint,  legIndex: 4, position: MapPoint(x: 512, y: 1_900)),
            WorldMapNode(id: "cache",    kind: .treasure,  legIndex: 5, position: MapPoint(x: 470, y: 1_660)),
            WorldMapNode(id: "cairn",    kind: .event,     legIndex: 6, position: MapPoint(x: 524, y: 1_410)),
            WorldMapNode(id: "scarp",    kind: .waypoint,  legIndex: 7, position: MapPoint(x: 512, y: 1_160)),
            WorldMapNode(id: "moor",     kind: .waypoint,  legIndex: 8, position: MapPoint(x: 500, y: 900)),
            WorldMapNode(id: "shallows", kind: .campfire,  legIndex: 9, position: MapPoint(x: 512, y: 660)),
            WorldMapNode(id: "causeway", kind: .waypoint,  legIndex: 10, position: MapPoint(x: 512, y: 420)),
            WorldMapNode(id: "anvil",    kind: .boss,      legIndex: 11, position: MapPoint(x: 512, y: 190))
        ]
    )
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter WorldMapRegionTests`
Expected: PASS, 12 tests.

- [ ] **Step 5: Commit**

```bash
git add Apps/Shared/Orchestration/WorldMapRegion.swift \
        Tests/FitnessXPAppOrchestrationTests/WorldMapRegionTests.swift
git commit -m "Add the world map region model and authored Lowlands region"
```

---

### Task 5: Progressive reveal

**Files:**
- Create: `Apps/Shared/Orchestration/WorldMapReveal.swift`
- Test: `Tests/FitnessXPAppOrchestrationTests/WorldMapRevealTests.swift`

**Interfaces:**
- Consumes: `WorldMapRegion`, `WorldMapNode` from Task 4.
- Produces: `WorldMapReveal.defaultRevealLegs: Int`, `static func revealedNodes(in:atLegIndex:revealLegs:) -> [WorldMapNode]`, `static func isSufficient(revealLegs:largestSingleSpend:legCost:) -> Bool`.

**Why the sufficiency check exists:** spec invariant 15 says the reveal radius must always exceed the largest plausible single spend, because otherwise the player is choosing where to move without being able to see the options — a fake choice. Encoding it as a testable function means the movement plan cannot later set a reveal radius that breaks it without a test failing.

- [ ] **Step 1: Write the failing test**

Create `Tests/FitnessXPAppOrchestrationTests/WorldMapRevealTests.swift`:

```swift
@testable import FitnessXPAppOrchestration
import Foundation
import Testing

@Suite("World map reveal")
struct WorldMapRevealTests {
    private let region = WorldMapRegion.lowlands

    @Test("Nodes already passed stay revealed")
    func passedNodesRemainVisible() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region, atLegIndex: 5, revealLegs: 3
        )
        #expect(revealed.contains { $0.legIndex == 0 })
        #expect(revealed.contains { $0.legIndex == 5 })
    }

    @Test("Nodes within the reveal radius ahead are visible")
    func nodesAheadWithinRadiusAreVisible() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region, atLegIndex: 5, revealLegs: 3
        )
        #expect(revealed.contains { $0.legIndex == 8 })
    }

    @Test("Nodes beyond the reveal radius stay hidden")
    func nodesBeyondRadiusAreHidden() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region, atLegIndex: 5, revealLegs: 3
        )
        #expect(!revealed.contains { $0.legIndex == 9 })
    }

    @Test("The boss is not visible from the region entrance")
    func bossIsHiddenAtTheStart() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region, atLegIndex: 0, revealLegs: WorldMapReveal.defaultRevealLegs
        )
        #expect(!revealed.contains { $0.kind == .boss })
    }

    @Test("The boss becomes visible on the final approach")
    func bossAppearsNearTheEnd() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region,
            atLegIndex: region.legCount - 2,
            revealLegs: WorldMapReveal.defaultRevealLegs
        )
        #expect(revealed.contains { $0.kind == .boss })
    }

    @Test("Revealed nodes come back ordered by distance")
    func revealedNodesAreOrdered() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region, atLegIndex: 4, revealLegs: 3
        )
        #expect(revealed.map(\.legIndex) == revealed.map(\.legIndex).sorted())
    }

    @Test("A reveal radius wider than the region does not overrun")
    func hugeRadiusIsSafe() {
        let revealed = WorldMapReveal.revealedNodes(
            in: region, atLegIndex: 0, revealLegs: 9_999
        )
        #expect(revealed.count == region.nodes.count)
    }

    @Test("A reveal radius is sufficient when it outruns the largest spend")
    func sufficientRadiusPasses() {
        #expect(
            WorldMapReveal.isSufficient(
                revealLegs: 3, largestSingleSpend: 18, legCost: 10
            )
        )
    }

    @Test("A reveal radius that a single big session could outrun is insufficient")
    func insufficientRadiusFails() {
        // 18 points at 5 per leg is 3 legs of travel, so revealing 3 is not enough.
        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: 3, largestSingleSpend: 18, legCost: 5
            )
        )
    }

    @Test("A zero leg cost cannot claim sufficiency by dividing by zero")
    func zeroLegCostIsInsufficient() {
        #expect(
            !WorldMapReveal.isSufficient(
                revealLegs: 3, largestSingleSpend: 18, legCost: 0
            )
        )
    }

    @Test("The default reveal radius is at least three legs")
    func defaultRadiusMeetsTheSpec() {
        #expect(WorldMapReveal.defaultRevealLegs >= 3)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter WorldMapRevealTests`
Expected: FAIL — `cannot find 'WorldMapReveal' in scope`.

- [ ] **Step 3: Write the implementation**

Create `Apps/Shared/Orchestration/WorldMapReveal.swift`:

```swift
import Foundation

/// Which of a region's landmarks the player can currently see.
///
/// The route unfolds as the player advances, so a boss is not visible on the
/// first day. The radius is bounded from below rather than above: the player
/// must always be able to see further than one session could carry them, or
/// they would be choosing where to go without being able to see the options.
public enum WorldMapReveal {
    /// Legs revealed ahead of the player. Configurable rather than inlined;
    /// any change must still satisfy `isSufficient(revealLegs:_:_:)`.
    public static let defaultRevealLegs = 3

    public static func revealedNodes(
        in region: WorldMapRegion,
        atLegIndex legIndex: Int,
        revealLegs: Int = defaultRevealLegs
    ) -> [WorldMapNode] {
        let horizon = legIndex + max(0, revealLegs)
        return region.nodes
            .filter { $0.legIndex <= horizon }
            .sorted { $0.legIndex < $1.legIndex }
    }

    /// Whether a reveal radius outruns the furthest a single session could
    /// carry the player. A radius that does not is a fake choice, because the
    /// player would be spending into unrevealed ground.
    public static func isSufficient(
        revealLegs: Int,
        largestSingleSpend: Int,
        legCost: Int
    ) -> Bool {
        guard legCost > 0 else { return false }
        return revealLegs > largestSingleSpend / legCost
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter WorldMapRevealTests`
Expected: PASS, 11 tests.

- [ ] **Step 5: Run the whole package to confirm nothing regressed**

Run: `swift test`
Expected: PASS. The suite was 459 tests across 64 suites before this plan; it should now be 459 + 50.

- [ ] **Step 6: Commit**

```bash
git add Apps/Shared/Orchestration/WorldMapReveal.swift \
        Tests/FitnessXPAppOrchestrationTests/WorldMapRevealTests.swift
git commit -m "Add progressive world map reveal with a sufficiency guard"
```

---

### Task 6: Map artwork assets

**Files:**
- Create: `Apps/Shared/SkillAssets.xcassets/WorldMap/WorldMapRegion01.imageset/`
- Create: `Apps/Shared/SkillAssets.xcassets/WorldMap/WorldMapAvatar.imageset/`
- Create: `Apps/Shared/SkillAssets.xcassets/WorldMap/Contents.json`
- Modify: `Apps/Shared/SkillAssets.md`

**Interfaces:**
- Consumes: nothing.
- Produces: asset names `"WorldMapRegion01"` and `"WorldMapAvatar"`, resolvable via `Image(_:)` in both app targets.

**Source art:** `design/world/act-map-tall-source.png` and `design/world/avatar-gear-tiers-source.png`. Read `design/world/README.md` first — it records what those plates establish and what is wrong with them.

**Known mismatch, do not silently paper over it:** the source plate is 1024×1536 (2:3), but `WorldMapRegion.lowlands` declares a content size of 1024×3072 (1:3). The authored node positions assume the taller plate. Resolve it one of two ways and say which you chose in the commit message:
1. Regenerate the plate at 1:3 using the prompt in `design/world/README.md`, or
2. Ship the 2:3 plate for now and change `WorldMapRegion.lowlands.contentSize` to `MapSize(width: 1_024, height: 1_536)`, halving every `y` in its node list.

Option 1 is correct; option 2 unblocks the shell if regenerating is not possible today.

- [ ] **Step 1: Add the map plate imageset**

Create the directory and a `Contents.json` in the same shape as the existing `SkillChest.imageset/Contents.json`. Provide a single universal 1x entry — the art is pixel art rendered without interpolation, so 2x/3x renditions would only add file size:

```json
{
  "images" : [
    {
      "filename" : "WorldMapRegion01.png",
      "idiom" : "universal",
      "scale" : "1x"
    },
    { "idiom" : "universal", "scale" : "2x" },
    { "idiom" : "universal", "scale" : "3x" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
```

- [ ] **Step 2: Add the avatar imageset**

Same structure, filename `WorldMapAvatar.png`. Crop the leftmost figure (tier 1, linen tunic, no weapon) out of `design/world/avatar-gear-tiers-source.png` on a transparent background. Tier 1 is correct here: visible gear progression is a later phase, and shipping tier 4 would promise equipment this plan does not deliver.

- [ ] **Step 3: Document the assets**

Append to `Apps/Shared/SkillAssets.md`:

```markdown
## World map artwork

`SkillAssets.xcassets/WorldMap` holds the region plate and the avatar sprite for
the map shell. Sources are in `design/world/`; see that folder's README for what
each plate establishes and its known problems.

| Asset | Source | Notes |
| --- | --- | --- |
| `WorldMapRegion01` | `design/world/act-map-tall-source.png` | The Lowlands plate. Node positions in `WorldMapRegion.lowlands` are measured against this image and must be re-measured if it is replaced. |
| `WorldMapAvatar` | `design/world/avatar-gear-tiers-source.png`, leftmost figure | Tier 1 only. Gear tiers arrive with the equipment phase. |

Both are drawn with `.interpolation(.none)` and `.antialiased(false)`. Any
smoothing destroys the pixel grid.
```

- [ ] **Step 4: Verify the assets resolve**

```sh
xcodegen generate
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Expected: build succeeds with no "unassigned children" asset catalogue warning.

- [ ] **Step 5: Commit**

```bash
git add Apps/Shared/SkillAssets.xcassets/WorldMap Apps/Shared/SkillAssets.md \
        Apps/Shared/Orchestration/WorldMapRegion.swift \
        FitnessXP.xcodeproj/project.pbxproj
git commit -m "Add world map plate and avatar artwork"
```

---

### Task 7: The map view

**Files:**
- Create: `Apps/iOS/WorldMap/WorldMapNodeMarker.swift`
- Create: `Apps/iOS/WorldMap/WorldMapAvatarMarker.swift`
- Create: `Apps/iOS/WorldMap/WorldMapView.swift`

**Interfaces:**
- Consumes: `WorldMapRegion`, `WorldMapNode`, `WorldMapCamera`, `WorldMapReveal`, `MapSize`, `MapPoint`.
- Produces: `WorldMapView(region:avatarLegIndex:obscuredBottomFraction:)`, carrying accessibility identifier `phone.map.screen`.

This is view code with no `swift test` coverage. Its correctness rests on the tested types beneath it, so keep it dumb: it must contain no branching that is not a direct read of `WorldMapCamera` or `WorldMapReveal`.

- [ ] **Step 1: Write the node marker**

Create `Apps/iOS/WorldMap/WorldMapNodeMarker.swift`:

```swift
import SwiftUI

/// One landmark on the route.
///
/// Reached nodes are lit gold and unreached ones are dull, so the road behind
/// the player is the visible record of ground covered. The distinction is
/// carried by shape and opacity as well as colour, because state is never
/// communicated by colour alone.
struct WorldMapNodeMarker: View {
    let node: WorldMapNode
    let isReached: Bool

    private var glyph: String {
        switch node.kind {
        case .waypoint: "circle.fill"
        case .campfire: "flame.fill"
        case .merchant: "cart.fill"
        case .treasure: "shippingbox.fill"
        case .event: "questionmark.diamond.fill"
        case .boss: "crown.fill"
        }
    }

    private var diameter: CGFloat {
        switch node.kind {
        case .waypoint: 14
        case .boss: 40
        default: 30
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(isReached ? FitnessXPStyle.levelUp : FitnessXPStyle.subdued)
                .frame(width: diameter, height: diameter)

            if node.kind != .waypoint {
                Image(systemName: glyph)
                    .font(.system(size: diameter * 0.5, weight: .black))
                    .foregroundStyle(FitnessXPStyle.darkLabel)
            }
        }
        .overlay {
            Circle()
                .stroke(FitnessXPStyle.phoneBevelDark, lineWidth: 2)
        }
        .opacity(isReached ? 1 : 0.55)
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier("phone.map.node.\(node.id)")
    }

    private var accessibilityLabel: String {
        let state = isReached ? "reached" : "ahead"
        return "\(node.kind.rawValue.capitalized), \(state)"
    }
}
```

- [ ] **Step 2: Write the avatar marker**

Create `Apps/iOS/WorldMap/WorldMapAvatarMarker.swift`:

```swift
import SwiftUI

/// The player's figure, standing on the trail.
///
/// The glow beneath the feet is what separates the avatar from the scenery at
/// map scale, where the figure itself is only a few dozen pixels tall.
struct WorldMapAvatarMarker: View {
    var body: some View {
        ZStack {
            Ellipse()
                .fill(FitnessXPStyle.levelUp.opacity(0.35))
                .frame(width: 46, height: 16)
                .offset(y: 22)
                .blur(radius: 4)

            Image("WorldMapAvatar")
                .resizable()
                .renderingMode(.original)
                .interpolation(.none)
                .antialiased(false)
                .scaledToFit()
                .frame(width: 44, height: 52)
        }
        .accessibilityElement()
        .accessibilityLabel("You are here")
        .accessibilityIdentifier("phone.map.avatar")
    }
}
```

- [ ] **Step 3: Write the map view**

Create `Apps/iOS/WorldMap/WorldMapView.swift`:

```swift
import SwiftUI

/// The world map, which is the app's base layer and is never dismissed.
///
/// The camera follows the avatar rather than the avatar moving inside a fixed
/// frame, so there is always travelled ground behind and unrevealed route
/// ahead. When an overlay covers the lower part of the screen the camera lifts
/// the avatar into the strip that is still visible.
struct WorldMapView: View {
    let region: WorldMapRegion
    let avatarLegIndex: Int
    let obscuredBottomFraction: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var focus: MapPoint {
        region.node(atLegIndex: avatarLegIndex)?.position ?? .zero
    }

    private var revealed: [WorldMapNode] {
        WorldMapReveal.revealedNodes(in: region, atLegIndex: avatarLegIndex)
    }

    var body: some View {
        GeometryReader { proxy in
            let camera = WorldMapCamera(
                content: region.contentSize,
                viewport: MapSize(
                    width: Double(proxy.size.width),
                    height: Double(proxy.size.height)
                ),
                obscuredBottomFraction: obscuredBottomFraction
            )
            let offset = camera.offset(focusing: focus)

            ZStack(alignment: .topLeading) {
                Image("WorldMapRegion01")
                    .resizable()
                    .renderingMode(.original)
                    .interpolation(.none)
                    .antialiased(false)
                    .frame(
                        width: CGFloat(region.contentSize.width),
                        height: CGFloat(region.contentSize.height)
                    )

                ForEach(revealed) { node in
                    WorldMapNodeMarker(
                        node: node,
                        isReached: node.legIndex <= avatarLegIndex
                    )
                    .position(
                        x: CGFloat(node.position.x),
                        y: CGFloat(node.position.y)
                    )
                }

                WorldMapAvatarMarker()
                    .position(x: CGFloat(focus.x), y: CGFloat(focus.y))
            }
            .frame(
                width: CGFloat(region.contentSize.width),
                height: CGFloat(region.contentSize.height),
                alignment: .topLeading
            )
            .offset(x: CGFloat(offset.x), y: CGFloat(offset.y))
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 0.45),
                value: avatarLegIndex
            )
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 0.28),
                value: obscuredBottomFraction
            )
        }
        .background(FitnessXPStyle.background)
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.map.screen")
    }
}

#Preview {
    WorldMapView(
        region: .lowlands,
        avatarLegIndex: 4,
        obscuredBottomFraction: 0
    )
    .preferredColorScheme(.dark)
}
```

- [ ] **Step 4: Verify it builds**

```sh
xcodegen generate
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Expected: build succeeds.

- [ ] **Step 5: Commit**

```bash
git add Apps/iOS/WorldMap FitnessXP.xcodeproj/project.pbxproj
git commit -m "Add the world map view, node markers and avatar"
```

---

### Task 8: The overlay container

**Files:**
- Create: `Apps/iOS/WorldMap/PhoneShellOverlay.swift`

**Interfaces:**
- Consumes: `ShellOverlayPresentation.Coverage`.
- Produces: `PhoneShellOverlay(coverage:onDismiss:content:)`, carrying accessibility identifier `phone.shell.overlay`.

**The rule this view exists to enforce:** at `.partial` coverage a strip of map must remain visible, so the overlay reads as covering rather than replacing, and the map behind it keeps moving. At `.full` coverage the overlay takes the whole well.

- [ ] **Step 1: Write the overlay container**

Create `Apps/iOS/WorldMap/PhoneShellOverlay.swift`:

```swift
import SwiftUI

/// A destination drawn over the persistent map.
///
/// At its first level the overlay deliberately stops short of the top of the
/// well, leaving a strip of live map above it — that strip is what makes the
/// map read as underneath rather than replaced, and it is where the avatar
/// visibly advances while the user is elsewhere in the app. Pushed deeper, the
/// overlay takes the whole well and the map is genuinely hidden.
struct PhoneShellOverlay<Content: View>: View {
    /// Height of the live map strip left showing at partial coverage.
    static var mapStripHeight: CGFloat { 132 }

    /// Distance the overlay must be dragged down before it dismisses.
    static var dismissDragThreshold: CGFloat { 72 }

    let coverage: ShellOverlayPresentation.Coverage
    let onDismiss: () -> Void
    @ViewBuilder var content: () -> Content

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGFloat = 0

    private var topInset: CGFloat {
        coverage == .full ? 0 : Self.mapStripHeight
    }

    /// A busy pixel-art map behind translucent chrome is a contrast hazard, so
    /// the surface is opaque whenever the user has asked for reduced
    /// transparency, and heavily scrimmed even when they have not.
    private var surface: Color {
        reduceTransparency
            ? FitnessXPStyle.background
            : FitnessXPStyle.background.opacity(0.97)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if coverage == .partial {
                Rectangle()
                    .fill(Color.black.opacity(reduceTransparency ? 0.75 : 0.5))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onDismiss)
                    .accessibilityHidden(true)
            }

            VStack(spacing: 0) {
                if coverage == .partial {
                    grabHandle
                }
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(surface)
            .overlay(alignment: .top) {
                if coverage == .partial {
                    Rectangle()
                        .fill(FitnessXPStyle.skillBevel.opacity(0.82))
                        .frame(height: 2)
                }
            }
            .padding(.top, topInset)
            .offset(y: max(0, dragOffset))
            .gesture(dismissDrag)
            .accessibilityIdentifier("phone.shell.overlay")
            .accessibilityAction(named: "Return to map", onDismiss)
        }
        .transition(
            reduceMotion
                ? .opacity
                : .move(edge: .bottom).combined(with: .opacity)
        )
    }

    private var grabHandle: some View {
        Capsule()
            .fill(FitnessXPStyle.muted.opacity(0.6))
            .frame(width: 44, height: 5)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }

    private var dismissDrag: some Gesture {
        DragGesture()
            .onChanged { value in
                guard value.translation.height > 0 else { return }
                dragOffset = value.translation.height
            }
            .onEnded { value in
                let shouldDismiss = value.translation.height > Self.dismissDragThreshold
                dragOffset = 0
                if shouldDismiss { onDismiss() }
            }
    }
}
```

- [ ] **Step 2: Verify it builds**

```sh
xcodegen generate
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Expected: build succeeds. `PhoneShellOverlay` is unused at this point; a warning is acceptable, an error is not.

- [ ] **Step 3: Commit**

```bash
git add Apps/iOS/WorldMap/PhoneShellOverlay.swift FitnessXP.xcodeproj/project.pbxproj
git commit -m "Add the retractable shell overlay container"
```

---

### Task 9: Rewire the root screen

This is the task that actually changes the app. Everything before it was additive.

**Files:**
- Modify: `Apps/iOS/PhoneRootScreen.swift`

**Interfaces:**
- Consumes: everything from Tasks 1–8.
- Produces: a `PhoneRootScreen` whose content well is a map with overlays over it.

**What must not change:** the top navigation bar, the two `PhoneShellPillar`s, the bottom navigation bar with its settings button and connection light, the `.sheet` for settings, and every `.task`/`.onChange` refresh hook. Those are working and out of scope.

- [ ] **Step 1: Replace the destination state with the presentation state**

In `PhoneRootScreen`, replace:

```swift
@State private var destination: PhoneDestination
```

with:

```swift
@State private var shell = ShellOverlayPresentation()
```

and in `init`, replace the `_destination = State(initialValue: initialDestination)` block with a debug seed that opens the same destinations the existing launch arguments expect:

```swift
#if DEBUG
    var initialShell = ShellOverlayPresentation()
    let arguments = ProcessInfo.processInfo.arguments
    if arguments.contains("--fitnessxp-demo-equipment") {
        initialShell.select(.wornEquipment)
    } else if arguments.contains("--fitnessxp-demo-skills") {
        initialShell.select(.skills)
    } else if arguments.contains("--fitnessxp-demo-log") {
        initialShell.select(.adventureLog)
    }
    _shell = State(initialValue: initialShell)
#else
    _shell = State(initialValue: ShellOverlayPresentation())
#endif
```

- [ ] **Step 2: Add the debug-only avatar position**

The avatar's real position arrives with the movement plan. Until then it is a settable value with a debug source, so the shell can be exercised and screenshotted:

```swift
@State private var avatarLegIndex: Int = {
    #if DEBUG
        if let raw = ProcessInfo.processInfo.environment["FITNESSXP_DEMO_LEG"],
           let parsed = Int(raw) {
            return max(0, min(WorldMapRegion.lowlands.legCount - 1, parsed))
        }
    #endif
    return 0
}()
```

- [ ] **Step 3: Replace the content well**

Replace this, in `body`:

```swift
destinationContent
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .clipped()
```

with:

```swift
ZStack {
    WorldMapView(
        region: .lowlands,
        avatarLegIndex: avatarLegIndex,
        obscuredBottomFraction: shell.isShowingMap ? 0 : 0.62
    )

    if let open = shell.openDestination {
        PhoneShellOverlay(
            coverage: shell.coverage,
            onDismiss: { shell.dismiss() }
        ) {
            overlayContent(for: open)
        }
    }
}
.frame(maxWidth: .infinity, maxHeight: .infinity)
.clipped()
.animation(.easeInOut(duration: 0.28), value: shell)
```

- [ ] **Step 4: Rename the switch and delete the map case**

Rename `destinationContent` to `overlayContent(for:)`, taking the destination as a parameter, and delete the `.map` case added in Task 1 — the map is now the base layer and can never be an overlay:

```swift
@ViewBuilder
private func overlayContent(for destination: ShellDestination) -> some View {
    switch destination {
    case .map:
        // Unreachable: the map is the base layer, and `select(.map)` dismisses
        // rather than opening an overlay.
        EmptyView()
    case .home:
        NavigationStack {
            PhoneHomeScreen(
                viewModel: viewModel,
                settings: settings,
                energyStore: energyStore
            )
                .toolbar(.hidden, for: .navigationBar)
        }
    case .skills:
        NavigationStack {
            PhoneSkillGridScreen(
                viewModel: viewModel,
                settings: settings,
                equipmentModel: equipmentModel,
                xpFinalizationRevision: energyStore.xpFinalizationRevision,
                openWornEquipment: { shell.select(.wornEquipment) }
            )
                .toolbar(.hidden, for: .navigationBar)
        }
        .id(settings.configurationVersion)
    case .adventureLog:
        PhoneAdventureLogScreen(
            settings: settings,
            xpFinalizationRevision: energyStore.xpFinalizationRevision
        )
    case .quests:
        PhoneLockedDestinationScreen(destination: .quests)
    case .inventory:
        PhoneInventoryScreen(viewModel: equipmentModel)
    case .wornEquipment:
        PhoneEquipmentScreen(viewModel: equipmentModel)
    }
}
```

- [ ] **Step 5: Make the navigation bar drive the toggle**

In `PhoneFrameNavigationBar`, replace `@Binding var destination: PhoneDestination` with:

```swift
let selected: ShellDestination
let select: (ShellDestination) -> Void
```

Replace the button action `destination = item` with `select(item)`, and replace every `destination == item` comparison with `selected == item`. Update the accessibility hint so it describes the toggle honestly:

```swift
.accessibilityHint(
    selected == item
        ? "Returns to the map"
        : "Opens \(item.title) over the map"
)
```

Update both call sites in `body` to pass `selected: shell.selectedButton` and `select: { shell.select($0) }`.

- [ ] **Step 6: Verify it builds**

```sh
xcodegen generate
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Expected: both succeed.

- [ ] **Step 7: Verify by hand in the simulator**

Launch on an iPhone 16 simulator and confirm all of the following:

1. The app opens on the map with no overlay, and the Map button reads as selected.
2. Tapping Skills slides the skill grid up over the map, leaving a strip of map showing above it.
3. Tapping Skills a second time dismisses back to the map.
4. Tapping Skills then Quests swaps directly without flashing the map between them.
5. Dragging an open overlay down past roughly a third of its height dismisses it.
6. Tapping the dimmed map strip above an open overlay dismisses it.
7. The top bar, both pillars and the bottom bar are visually unchanged from before this plan.
8. The settings button still opens the settings sheet, and its connection light still changes colour.
9. With `FITNESSXP_DEMO_LEG=6` in the scheme environment, the avatar starts further up the map and the boss is not visible.

- [ ] **Step 8: Commit**

```bash
git add Apps/iOS/PhoneRootScreen.swift FitnessXP.xcodeproj/project.pbxproj
git commit -m "Make the world map the phone shell's base layer"
```

---

### Task 10: UI smoke coverage and accessibility

**Files:**
- Modify: `Tests/iOSUITests/FitnessXPUISmokeTests.swift`

**Interfaces:**
- Consumes: accessibility identifiers `phone.map.screen`, `phone.map.avatar`, `phone.shell.overlay`, `phone.navigation.map`, and the existing `phone.navigation.*` / `phone.*.screen` set.
- Produces: nothing.

- [ ] **Step 1: Write the failing tests**

Append to `FitnessXPUISmokeTests`:

```swift
func testMapIsTheBaseLayer() {
    // Launched with --fitnessxp-demo-skills, so an overlay is already open.
    assertVisible("phone.skills.screen")
    // The map is underneath it, not replaced by it.
    assertVisible("phone.map.screen")
}

func testNavigationButtonTogglesBackToTheMap() {
    assertVisible("phone.skills.screen")

    app.buttons["phone.navigation.skills"].tap()
    XCTAssertTrue(
        app.otherElements["phone.map.screen"].waitForExistence(timeout: 5),
        "The map should remain after dismissing the overlay"
    )
    XCTAssertFalse(
        app.otherElements["phone.shell.overlay"].exists,
        "Tapping the open destination should dismiss its overlay"
    )
}

func testMapButtonDismissesAnyOpenOverlay() {
    app.buttons["phone.navigation.inventory"].tap()
    assertVisible("phone.inventory.screen")

    app.buttons["phone.navigation.map"].tap()
    XCTAssertFalse(
        app.otherElements["phone.shell.overlay"].waitForExistence(timeout: 2),
        "The map button should dismiss whatever is open"
    )
}

func testSwitchingBetweenOverlaysKeepsOneOpen() {
    app.buttons["phone.navigation.quests"].tap()
    assertVisible("phone.quests.screen")

    app.buttons["phone.navigation.inventory"].tap()
    assertVisible("phone.inventory.screen")
    XCTAssertTrue(
        app.otherElements["phone.shell.overlay"].exists,
        "Switching destinations should swap the overlay, not close it"
    )
}

func testAvatarIsPresentOnTheMap() {
    app.buttons["phone.navigation.map"].tap()
    assertVisible("phone.map.avatar")
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run:
```sh
xcodebuild test -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'platform=iOS Simulator,name=iPhone 16' \
    -only-testing:FitnessXPUITests/FitnessXPUISmokeTests
```
Expected: the new tests fail if any identifier is missing. If they pass immediately, the identifiers from Tasks 7–9 are already correct; confirm by deliberately misspelling one and re-running.

- [ ] **Step 3: Add the missing accessibility identifier**

`PhoneLockedDestinationScreen` currently has no identifier, so `phone.quests.screen` does not resolve. Add to its outer `ZStack` in `PhoneRootScreen.swift`:

```swift
.accessibilityIdentifier("phone.\(destination.accessibilityIDComponent).screen")
```

- [ ] **Step 4: Run the tests to verify they pass**

Run the same command as Step 2.
Expected: PASS, including the four pre-existing smoke tests.

- [ ] **Step 5: Audit VoiceOver by hand**

With VoiceOver on in the simulator, confirm:
1. The avatar announces "You are here".
2. Each revealed node announces its kind and whether it is reached or ahead — reached state is not conveyed by colour alone.
3. Each navigation button announces whether selecting it opens a destination or returns to the map.
4. An open overlay offers the "Return to map" custom action.

With Reduce Transparency on, confirm the overlay surface is fully opaque and no map detail shows through the content.

With Reduce Motion on, confirm the overlay appears and disappears without sliding, and the camera does not animate between avatar positions.

- [ ] **Step 6: Full verification**

```sh
swift test
xcodegen generate
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild test -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'platform=iOS Simulator,name=iPhone 16'
```

All must pass before this plan is complete.

- [ ] **Step 7: Commit**

```bash
git add Tests/iOSUITests/FitnessXPUISmokeTests.swift Apps/iOS/PhoneRootScreen.swift
git commit -m "Cover the map shell with UI smoke tests"
```

---

## Out of scope, deliberately

Recorded so a reviewer does not treat these as omissions:

- **Move Points, spending and the spend log.** The avatar's position is a debug value. Deriving it from earned XP is the next plan.
- **Bosses, combat statistics, death and loot recovery.** No boss node does anything when reached.
- **Shortcuts and skill gates.** The `WorldMapNode.Kind` enum has no shortcut case yet.
- **Branching routes.** `WorldMapRegion` models a single ordered spine. Branches need a graph rather than a leg index, and adding that before movement exists would be speculative.
- **The Watch — permanently, not pending.** watchOS never receives the map, a reduced map, or a node strip. It keeps its honeycomb launcher, inventory, gear and stats exactly as they are. The wrist is the wrong place to make a spending decision whose consequences the user cannot see; Move Points bank and are spent on iPhone. The watchOS build is nonetheless a required gate on every task in this plan, because `Apps/Shared` is compiled into both app targets and an Orchestration change can break the Watch without touching a Watch file.
- **Procedural regions.** `WorldMapRegion.lowlands` is a hand-written instance of the structure a generator will later emit, which is the seam that makes the switch a data-source change rather than a rewrite.

## Notes for the reviewer

- The riskiest task is 9, because it is the only one that removes working behaviour. If it needs to be reverted, Tasks 1–8 are additive and can stand alone.
- Tasks 1–5 are pure and fast. If a reviewer only has time to look closely at some of this, look at Task 2's toggle semantics and Task 5's sufficiency guard — those two encode product invariants rather than mechanism.
- The `Apps/Shared/Orchestration` double-compilation is genuinely surprising and is the most likely source of a confusing build failure. A `SwiftUI` import added to any file in that directory breaks `swift test` with an error that points at the wrong place.
