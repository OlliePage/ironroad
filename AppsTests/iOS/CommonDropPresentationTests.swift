import CoreText
import CryptoKit
import Foundation
import ImageIO
import IronroadCore
import Security
import Security
import SwiftUI
import UIKit
import XCTest
@testable import Ironroad

/// Native component and request-owner checks. The PNGs are intrinsic component
/// renders, not full-screen captures or evidence of OPEN/TAKE ALL gestures.
@MainActor
final class CommonDropPresentationTests: XCTestCase {
    func testEveryActualCommonNoticeAndGenericCopyFitsTheRegisteredHouseFont() throws {
        let fontName = try XCTUnwrap(IronroadStyle.runeScapeFontName)
        XCTAssertEqual(fontName, "RuneScape-UF")
        let font = try XCTUnwrap(UIFont(name: fontName, size: 17))
        XCTAssertEqual(font.fontName, fontName)
        XCTAssertEqual(font.pointSize, 17)
        let expectedNames = ["Iron Frame Fragment", "Ash Icon Fragment", "Moor Palette Fragment",
                             "Lesser Lamp", "Stack-Pin Dirk"]
        var copy: [String] = []
        for (id, expectedName) in zip(Self.commonIDs, expectedNames) {
            let item = try XCTUnwrap(ItemCatalog.item(ItemID(rawValue: id)))
            XCTAssertEqual(item.name, expectedName)
            let drop = try Self.validatedDrop(items: [.init(itemID: id, quantity: 1)])
            let notice = try XCTUnwrap(SmallCelebrationNotice.commonDrop(
                reveal: .init(opened: drop), configurationVersion: 7))
            XCTAssertEqual(notice.text, "Found: \(expectedName)")
            copy.append(notice.text)
        }
        let allItems = try Self.validatedDrop(items: Self.commonItems)
        let generic = try XCTUnwrap(SmallCelebrationNotice.commonDrop(
            reveal: .init(opened: allItems), configurationVersion: 7))
        XCTAssertEqual(generic.text, "Loot added to your inventory.")
        copy.append(generic.text)
        for width in [CGFloat(264), 342] {
            for text in copy {
                // Measure the real 17pt face independently of the production
                // layout predicate, with the toast's actual padding/icon/gap.
                let textWidth = width - 28 - 29 - 9
                let attributed = NSAttributedString(string: text, attributes: [.font: font])
                let frame = CTFramesetterCreateFrame(
                    CTFramesetterCreateWithAttributedString(attributed as CFAttributedString),
                    CFRange(location: 0, length: 0),
                    CGPath(rect: CGRect(x: 0, y: 0, width: textWidth, height: 400), transform: nil), nil)
                let lines = CTFrameGetLines(frame) as! [CTLine]
                XCTAssertTrue((1...2).contains(lines.count), "\(width)pt: \(text)")
                let last = CTLineGetStringRange(try XCTUnwrap(lines.last))
                XCTAssertEqual(last.location + last.length, attributed.length, text)
                for line in lines {
                    XCTAssertLessThanOrEqual(CTLineGetTypographicBounds(line, nil, nil, nil),
                                             Double(textWidth) + 0.01, text)
                }
            }
        }
    }

    func testAdventureLogReadsCurrentVisibilityWhenDelayedOpenCompletes() async throws {
        for visibleAtCompletion in [false, true] {
            let fixture = try CommonDropReadFixture()
            defer { fixture.close() }
            fixture.settings.appWriteKey = "fixture-write"
            let api = ControlledWorkoutRead(Self.response())
            let model = Self.history(fixture, opener: api)
            await model.refresh()
            var visible = !visibleAtCompletion
            var admissionCalls = 0
            try await withHeldOpen(api, operation: {
                await model.openDrop(workoutID: Self.workoutID, mayCelebrate: {
                    admissionCalls += 1
                    return visible
                })
            }) { opening in
                XCTAssertNil(model.openedDrop)
                XCTAssertNil(model.openedDropCelebrationID)
                XCTAssertEqual(admissionCalls, 0, "Visibility must be read after the response.")
                visible = visibleAtCompletion
                await api.release(1)
                let succeeded = await opening.value
                XCTAssertTrue(succeeded)
                XCTAssertEqual(model.openedDrop, try Self.validatedDrop())
                XCTAssertEqual(model.openedDropCelebrationID, visibleAtCompletion ? Self.workoutID : nil)
                XCTAssertEqual(admissionCalls, 1)
                XCTAssertTrue(model.openingDropIDs.isEmpty)
                XCTAssertNil(model.drops.unopened(for: Self.workoutID))
                visible = true
                XCTAssertEqual(model.openedDropCelebrationID, visibleAtCompletion ? Self.workoutID : nil,
                               "Returning to the screen must not revive an inactive opening.")
            }
        }
    }

    func testAdventureLogDuplicateKeepsTheCompleteReceiptWithoutCelebration() async throws {
        let fixture = try CommonDropReadFixture()
        defer { fixture.close() }
        fixture.settings.appWriteKey = "fixture-write"
        let api = ControlledWorkoutRead(Self.response(items: Self.commonItems, duplicate: true))
        let model = Self.history(fixture, opener: api)
        await model.refresh()
        let succeeded = await model.openDrop(workoutID: Self.workoutID, mayCelebrate: { true })
        XCTAssertTrue(succeeded)
        XCTAssertEqual(model.openedDrop, try Self.validatedDrop(items: Self.commonItems, duplicate: true))
        XCTAssertNil(model.openedDropCelebrationID)
        XCTAssertTrue(model.openingDropIDs.isEmpty)
    }

    func testAdventureLogAccountRotationCannotEraseANewerOpenInFlight() async throws {
        try await checkLogRotation(changesAccount: true, completesNewFirst: false)
    }

    func testAdventureLogSameReadScopeRotationCannotReplaceANewerReceipt() async throws {
        try await checkLogRotation(changesAccount: false, completesNewFirst: true)
    }

    func testClueDelayedInvisibleOrInactiveOpenKeepsReceiptWithoutCelebration() async throws {
        for becomesInactive in [false, true] {
            let fixture = try CommonDropReadFixture()
            defer { fixture.close() }
            fixture.settings.appWriteKey = "fixture-write"
            let api = ControlledWorkoutRead(Self.response(items: Self.commonItems))
            let store = Self.clues(fixture, opener: api)
            await store.refresh()
            var visible = true
            try await withHeldOpen(api, operation: {
                await store.openCasket(Self.clueID, mayCelebrate: { visible })
            }) { opening in
                XCTAssertNil(store.openedCasket)
                XCTAssertNil(store.openedCasketCelebrationID)
                if becomesInactive { store.setActive(false) } else { visible = false }
                await api.release(1)
                let succeeded = await opening.value
                XCTAssertTrue(succeeded)
                XCTAssertEqual(store.openedCasket, try Self.validatedDrop(items: Self.commonItems))
                XCTAssertNil(store.openedCasketCelebrationID)
                XCTAssertNil(store.bag.entry(for: Self.clueID))
                XCTAssertTrue(store.openingIDs.isEmpty)
                visible = true
                store.setActive(true)
                XCTAssertNil(store.openedCasketCelebrationID)
            }
        }
    }

    func testClueDuplicateKeepsReceiptWithoutCelebration() async throws {
        let fixture = try CommonDropReadFixture()
        defer { fixture.close() }
        fixture.settings.appWriteKey = "fixture-write"
        let api = ControlledWorkoutRead(Self.response(duplicate: true))
        let store = Self.clues(fixture, opener: api)
        await store.refresh()
        let succeeded = await store.openCasket(Self.clueID, mayCelebrate: { true })
        XCTAssertTrue(succeeded)
        XCTAssertEqual(store.openedCasket, try Self.validatedDrop(duplicate: true))
        XCTAssertNil(store.openedCasketCelebrationID)
        XCTAssertNil(store.bag.entry(for: Self.clueID))
    }

    func testClueAccountAndSameReadScopeRotationsRejectOldConnectionResponses() async throws {
        for changesAccount in [false, true] {
            let fixture = try CommonDropReadFixture()
            defer { fixture.close() }
            fixture.settings.appWriteKey = "fixture-old-write"
            let api = ControlledWorkoutRead(Self.response())
            let store = Self.clues(fixture, opener: api)
            await store.refresh()
            var admissionCalls = 0
            try await withHeldOpen(api, operation: {
                await store.openCasket(Self.clueID, mayCelebrate: {
                    admissionCalls += 1
                    return true
                })
            }) { opening in
                let oldVersion = fixture.settings.configurationVersion
                XCTAssertTrue(fixture.settings.save(serverURLString: fixture.settings.serverURLString,
                    readKey: changesAccount ? "account-b" : fixture.settings.readKey,
                    appWriteKey: "fixture-new-write", notificationWriteKey: "fixture-notification"))
                XCTAssertGreaterThan(fixture.settings.configurationVersion, oldVersion)
                await store.refresh()
                XCTAssertNotNil(store.bag.entry(for: Self.clueID))
                await api.release(1)
                let succeeded = await opening.value
                XCTAssertFalse(succeeded)
                XCTAssertEqual(admissionCalls, 0)
                XCTAssertNil(store.openedCasket)
                XCTAssertNil(store.openedCasketCelebrationID)
                XCTAssertNotNil(store.bag.entry(for: Self.clueID))
                XCTAssertTrue(store.openingIDs.isEmpty)
                XCTAssertNil(store.casketErrorMessage)
            }
        }
    }

    func testOriginalComponentPNGAttachmentsAtNarrowAndNormalWidths() throws {
        let common = try Self.validatedDrop(items: Self.commonItems)
        let notice = try XCTUnwrap(SmallCelebrationNotice.commonDrop(
            reveal: .init(opened: common), configurationVersion: 7))
        let mixed = try Self.validatedDrop(items: Self.commonItems + [.init(itemID: "lamp_standard", quantity: 1)])
        let reveal = SealedRewardReveal(opened: mixed)
        var originals: [(String, Data, Int, Int)] = []
        for width in [CGFloat(280), 342] {
            originals.append(try originalPNG(VStack(spacing: 16) {
                PhoneSmallCelebrationToast(notice: notice)
                PhoneCommonDropReceipt(opened: common, newItemIDs: Self.newItemIDs, takeAll: {})
            }, width: width, name: "common-drop-component-\(Int(width))"))
            // A returned, settled casket is intentionally static. Animation
            // and real touch flow are qualified separately by the owning run.
            originals.append(try originalPNG(PhoneSealedRewardView(reveal: reveal,
                canOpen: false, open: {}, newItemIDs: Self.newItemIDs, takeAll: {}),
                width: width, name: "mixed-casket-component-\(Int(width))"))
        }
        XCTAssertEqual(originals.count, 4)
        let total = originals.reduce(0) { $0 + $1.1.count }
        guard total <= 8 * 1_024 * 1_024 else {
            XCTFail("Original component PNGs exceed the 8 MiB attachment budget: \(total)")
            return
        }
        let provenance: [String: Any] = [
            "kind": "original native component renders; no full-screen or gesture qualification",
            "renderer": "SwiftUI.ImageRenderer", "scale": 2,
            "houseFont": try XCTUnwrap(IronroadStyle.runeScapeFontName),
            "toastPointSize": 17, "intrinsicHeight": true,
            "imageProcessing": "none; original CGImage encoded once as PNG",
            "workoutID": Self.workoutID,
            "commonItems": Self.commonItems.map { ["itemID": $0.itemID, "quantity": $0.quantity] as [String: Any] },
            "mixedAdditionalItem": ["itemID": "lamp_standard", "quantity": 1],
            "authoritativeFixtureNewItemIDs": Self.newItemIDs.sorted(),
            "newBadgeSource": "explicit fixture item-log result; never inferred from quantity or rarity",
            "pngTotalBytes": total,
            "images": originals.map { name, data, width, height in
                ["name": name, "pixelWidth": width, "pixelHeight": height, "bytes": data.count,
                 "sha256": SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()] as [String: Any]
            }
        ]
        let json = try JSONSerialization.data(withJSONObject: provenance, options: [.prettyPrinted, .sortedKeys])
        guard json.count <= 32 * 1_024 else {
            XCTFail("Component provenance exceeds the 32 KiB attachment budget")
            return
        }
        for (name, data, _, _) in originals {
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let attachment = XCTAttachment(data: json, uniformTypeIdentifier: "public.json")
        attachment.name = "common-drop-component-provenance.json"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func checkLogRotation(changesAccount: Bool, completesNewFirst: Bool) async throws {
        let fixture = try CommonDropReadFixture()
        defer { fixture.close() }
        fixture.settings.appWriteKey = "fixture-old-write"
        let api = ControlledWorkoutRead(Self.response())
        let model = Self.history(fixture, opener: api)
        await model.refresh()
        await api.holdNext()
        let old = Task { await model.openDrop(workoutID: Self.workoutID, mayCelebrate: { true }) }
        var tasks = [old]
        do {
            try await api.waitForCalls(1)
            let oldVersion = fixture.settings.configurationVersion
            let oldScope = RecoveryEnergyScopeIdentity.make(baseURL: fixture.settings.cacheBaseURL,
                                                           readKey: fixture.settings.readKey)
            XCTAssertTrue(fixture.settings.save(serverURLString: fixture.settings.serverURLString,
                readKey: changesAccount ? "account-b" : fixture.settings.readKey,
                appWriteKey: "fixture-new-write", notificationWriteKey: "fixture-notification"))
            XCTAssertGreaterThan(fixture.settings.configurationVersion, oldVersion)
            let newScope = RecoveryEnergyScopeIdentity.make(baseURL: fixture.settings.cacheBaseURL,
                                                           readKey: fixture.settings.readKey)
            XCTAssertEqual(oldScope == newScope, !changesAccount)
            await model.refresh()
            let replacementItems = [SessionDropItemPayload(itemID: "stack_pin_dirk", quantity: 3)]
            await api.succeed(Self.response(items: replacementItems))
            await api.holdNext()
            let current = Task { await model.openDrop(workoutID: Self.workoutID, mayCelebrate: { true }) }
            tasks.append(current)
            try await api.waitForCalls(2)
            if completesNewFirst {
                await api.release(2)
                let result = await current.value
                XCTAssertTrue(result)
            }
            await api.release(1)
            let obsoleteResult = await old.value
            XCTAssertFalse(obsoleteResult)
            if !completesNewFirst {
                XCTAssertEqual(model.openingDropIDs, [Self.workoutID],
                               "An obsolete defer must not clear the new request's ownership.")
                XCTAssertNil(model.openedDrop)
                await api.release(2)
                let result = await current.value
                XCTAssertTrue(result)
            }
            XCTAssertEqual(model.openedDrop, try Self.validatedDrop(items: replacementItems))
            XCTAssertEqual(model.openedDropCelebrationID, Self.workoutID)
            XCTAssertTrue(model.openingDropIDs.isEmpty)
            XCTAssertNil(model.dropErrorMessage)
        } catch {
            await drain(api, tasks: tasks)
            throw error
        }
        await drain(api, tasks: tasks)
    }

    /// Every exit releases held continuations and awaits the fixture's tasks.
    /// No simulator, shared resource or cache belonging to another test is touched.
    private func withHeldOpen(_ api: ControlledWorkoutRead<OpenDropsResponse>,
                              operation: @escaping @MainActor () async -> Bool,
                              exercise: @MainActor (Task<Bool, Never>) async throws -> Void) async throws {
        await api.holdNext()
        let opening = Task { await operation() }
        do {
            try await api.waitForCalls(1)
            try await exercise(opening)
        } catch {
            await drain(api, tasks: [opening])
            throw error
        }
        await drain(api, tasks: [opening])
    }

    private func drain(_ api: ControlledWorkoutRead<OpenDropsResponse>, tasks: [Task<Bool, Never>]) async {
        for task in tasks { task.cancel() }
        await api.releaseAll()
        for task in tasks { _ = await task.value }
    }

    private func originalPNG<Content: View>(_ view: Content, width: CGFloat,
                                          name: String) throws -> (String, Data, Int, Int) {
        let renderer = ImageRenderer(content: view.frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .background(IronroadStyle.background).preferredColorScheme(.dark))
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, Int(width * 2))
        XCTAssertGreaterThan(image.height, 0)
        let buffer = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(buffer, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return (name, buffer as Data, image.width, image.height)
    }

    private static let workoutID = "common-component-workout"
    private static let clueID = "clue:common-component-scroll"
    private static let commonIDs = ["fragment_iron_frame", "fragment_ash_icons", "fragment_moor_palette",
                                    "lamp_lesser", "stack_pin_dirk"]
    private static let commonItems: [SessionDropItemPayload] = [
        .init(itemID: "fragment_iron_frame", quantity: 1),
        .init(itemID: "fragment_ash_icons", quantity: 2),
        .init(itemID: "fragment_moor_palette", quantity: 3),
        .init(itemID: "lamp_lesser", quantity: 2),
        .init(itemID: "stack_pin_dirk", quantity: 1)
    ]
    private static let newItemIDs: Set<String> = ["fragment_ash_icons", "stack_pin_dirk"]

    private static func response(items: [SessionDropItemPayload] = [.init(itemID: "lamp_lesser", quantity: 1)],
                                 duplicate: Bool = false) -> OpenDropsResponse {
        .init(workoutID: workoutID, items: items, opened: true, duplicate: duplicate)
    }

    private static func validatedDrop(items: [SessionDropItemPayload] = [.init(itemID: "lamp_lesser", quantity: 1)],
                                      duplicate: Bool = false) throws -> OpenedWorkoutDrop {
        try WorkoutLogDrops.opened(response(items: items, duplicate: duplicate), requestedWorkoutID: workoutID)
    }

    private static var listing: SessionDropsPayload {
        .init(bundles: [.init(workoutID: workoutID, occurredAt: Date(timeIntervalSince1970: 1_800_000_000),
            state: .unopened, items: [.init(itemID: "lamp_lesser", quantity: 1)])], fragmentSets: [])
    }

    private static func history(_ fixture: CommonDropReadFixture,
                                opener: ControlledWorkoutRead<OpenDropsResponse>) -> PhoneAdventureLogViewModel {
        let history = workoutHistoryFixture(id: workoutID)
        let drops = listing
        return PhoneAdventureLogViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in history }, dropsRequest: { _, _ in drops },
            openDropRequest: { _, _, _, _ in try await opener.read() })
    }

    private static func clues(_ fixture: CommonDropReadFixture,
                              opener: ControlledWorkoutRead<OpenDropsResponse>) -> PhoneClueScrollStore {
        let scroll = ClueScrollPayload(id: "common-component-scroll", template: "sets_above_intensity",
            conditionText: "Three sets above 85% on any horizontal push", skill: "chest",
            target: 3, progress: 3, issuedAt: Date(timeIntervalSince1970: 1_799_900_000),
            completedAt: Date(timeIntervalSince1970: 1_800_000_000), completedWorkoutID: workoutID,
            reward: [.init(itemID: "lamp_lesser", quantity: 1)])
        let drops = listing
        return PhoneClueScrollStore(settings: fixture.settings,
            fetchQuests: { _, _ in .init(active: [], completed: [scroll]) },
            fetchDrops: { _, _ in drops }, openDrop: { _, _, _, _ in try await opener.read() })
    }
}


/// Each test owns its defaults, fictional credential sink and cache. Saving a
/// connection exercises the real configuration-version boundary without ever
/// writing a personal/shared defaults domain or Keychain profile.
@MainActor
private struct CommonDropReadFixture {
    let settings: ConnectionSettings
    private let defaults: UserDefaults
    private let defaultsDomain: String
    private let directory: URL

    var historyCache: ReadSnapshotCache<WorkoutListPayload> { .history(rootURL: directory) }

    init() throws {
        defaultsDomain = "ironroad.tests.common-drop." + UUID().uuidString
        defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsDomain))
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("common-drop-" + UUID().uuidString, isDirectory: true)
        settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil },
            phoneProfileWriter: { _ in errSecSuccess })
        guard settings.save(serverURLString: "https://common-drop.invalid", readKey: "account-a",
            appWriteKey: "fixture-initial-write", notificationWriteKey: "fixture-initial-notification") else {
            defaults.removePersistentDomain(forName: defaultsDomain)
            throw FixtureError.configurationSaveFailed
        }
    }

    func close(file: StaticString = #filePath, line: UInt = #line) {
        if FileManager.default.fileExists(atPath: directory.path) {
            XCTAssertNoThrow(try FileManager.default.removeItem(at: directory), file: file, line: line)
        }
        defaults.removePersistentDomain(forName: defaultsDomain)
    }

    private enum FixtureError: Error { case configurationSaveFailed }
}
