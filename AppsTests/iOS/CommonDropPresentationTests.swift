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
            let panel = try Self.logPanel(fixture, model)
            panel.isVisible = !visibleAtCompletion
            try await withHeldOpen(api, panel) { opening in
                XCTAssertEqual(panel.chest.reveal.state, .opening)
                XCTAssertNil(panel.chest.freshOpenID)
                XCTAssertEqual(panel.visibilityReads, 0, "Visibility must be read after the response.")
                panel.isVisible = visibleAtCompletion
                await api.release(1)
                await opening.value
                XCTAssertEqual(panel.chest.reveal.state, .opened(try Self.validatedDrop()))
                XCTAssertEqual(panel.chest.freshOpenID, visibleAtCompletion ? Self.workoutID : nil)
                XCTAssertEqual(panel.feedback.sizes, visibleAtCompletion ? [.small] : [])
                XCTAssertEqual(panel.visibilityReads, 1)
                XCTAssertTrue(model.openingDropIDs.isEmpty)
                XCTAssertNil(model.drops.unopened(for: Self.workoutID))
                panel.isVisible = true
                XCTAssertEqual(panel.chest.freshOpenID, visibleAtCompletion ? Self.workoutID : nil,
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
        let panel = try Self.logPanel(fixture, model)
        try await panel.tap().value
        XCTAssertEqual(panel.chest.reveal.state,
                       .opened(try Self.validatedDrop(items: Self.commonItems, duplicate: true)))
        XCTAssertNil(panel.chest.freshOpenID)
        XCTAssertEqual(panel.feedback.sizes, [])
        XCTAssertTrue(model.openingDropIDs.isEmpty)
        XCTAssertNil(model.drops.unopened(for: Self.workoutID))
    }

    /// The result screen opened the drop while the Log was elsewhere: its row
    /// can no longer open anything, and what it shows is not a new find.
    func testAdventureLogDropOpenedBeforeArrivesOpenAndNeverCelebrates() async throws {
        let fixture = try CommonDropReadFixture()
        defer { fixture.close() }
        fixture.settings.appWriteKey = "fixture-write"
        let api = ControlledWorkoutRead(Self.response())
        let model = Self.history(fixture, opener: api)
        await model.refresh()
        model.dropWasOpened(workoutID: Self.workoutID)
        let panel = try Self.logPanel(fixture, model)
        XCTAssertEqual(panel.chest.reveal.state, .opened(try Self.validatedDrop(duplicate: true)))
        XCTAssertNil(panel.open(), "An open chest has nothing to ask for.")
        XCTAssertNil(panel.chest.freshOpenID)
        XCTAssertEqual(panel.feedback.sizes, [])
        let calls = await api.calls
        XCTAssertEqual(calls, 0)
    }

    func testAdventureLogAccountRotationCannotEraseANewerOpenInFlight() async throws {
        try await checkLogRotation(changesAccount: true, completesNewFirst: false)
    }

    func testAdventureLogSameReadScopeRotationCannotReplaceANewerReceipt() async throws {
        try await checkLogRotation(changesAccount: false, completesNewFirst: true)
    }

    /// Tapping the casket used to open it and show the items at once. It now
    /// arrives sealed, and the bag keeps it until the server has answered.
    func testClueCasketArrivesSealedAndStaysInTheBagUntilItIsOpened() async throws {
        let fixture = try CommonDropReadFixture()
        defer { fixture.close() }
        fixture.settings.appWriteKey = "fixture-write"
        let api = ControlledWorkoutRead(Self.response())
        let store = Self.clues(fixture, opener: api)
        await store.refresh()
        let panel = try Self.cluePanel(fixture, store)
        XCTAssertEqual(panel.detail.title, "Clue scroll")
        XCTAssertEqual(panel.chest.reveal.casket, .clue)
        XCTAssertEqual(panel.chest.reveal.state, .sealed)
        let callsBeforeTheTap = await api.calls
        XCTAssertEqual(callsBeforeTheTap, 0, "Nothing is asked for until the chest is tapped.")
        try await withHeldOpen(api, panel) { opening in
            XCTAssertEqual(panel.chest.reveal.state, .opening)
            XCTAssertEqual(store.openingIDs, [Self.clueID])
            XCTAssertNotNil(store.bag.entry(for: Self.clueID), "Only a finished opening empties the slot.")
            XCTAssertNil(store.sealedReward(for: Self.clueID), "One chest at a time for one casket.")
            await api.release(1)
            await opening.value
            XCTAssertEqual(panel.chest.reveal.state, .opened(try Self.validatedDrop()))
            XCTAssertEqual(panel.chest.freshOpenID, Self.workoutID)
            XCTAssertEqual(panel.feedback.sizes, [.medium])
            XCTAssertNil(store.bag.entry(for: Self.clueID))
            XCTAssertTrue(store.openingIDs.isEmpty)
        }
        let calls = await api.calls
        XCTAssertEqual(calls, 1)
    }

    func testClueFailureSaysWhyKeepsTheCasketAndCanBeTriedAgain() async throws {
        let fixture = try CommonDropReadFixture()
        defer { fixture.close() }
        fixture.settings.appWriteKey = ""
        let api = ControlledWorkoutRead(Self.response())
        let store = Self.clues(fixture, opener: api)
        await store.refresh()
        let panel = try Self.cluePanel(fixture, store)
        try await panel.tap().value
        XCTAssertEqual(panel.chest.reveal.state, .failed(WorkoutLogDropCopy.writeKeyMissing))
        let callsWithoutTheKey = await api.calls
        XCTAssertEqual(callsWithoutTheKey, 0, "Without the write key no request is sent.")

        // Set directly, so the connection keeps its version and the same
        // chest can try again.
        fixture.settings.appWriteKey = "fixture-write"
        await api.fail(.conflict)
        try await panel.tap().value
        XCTAssertEqual(panel.chest.reveal.state, .failed(WorkoutLogDropCopy.pending))
        XCTAssertNotNil(store.bag.entry(for: Self.clueID))
        XCTAssertTrue(store.openingIDs.isEmpty)
        XCTAssertEqual(panel.feedback.sizes, [])

        await api.succeed(Self.response())
        try await panel.tap().value
        XCTAssertEqual(panel.chest.reveal.state, .opened(try Self.validatedDrop()))
        XCTAssertEqual(panel.feedback.sizes, [.medium])
        XCTAssertNil(store.bag.entry(for: Self.clueID))
    }

    /// A listing read before the opening still names the casket as unopened.
    func testClueListingReadBeforeTheOpeningCannotPutTheCasketBack() async throws {
        let fixture = try CommonDropReadFixture()
        defer { fixture.close() }
        fixture.settings.appWriteKey = "fixture-write"
        let listings = ControlledWorkoutRead(Self.listing)
        let store = Self.clues(fixture, opener: ControlledWorkoutRead(Self.response()), drops: listings)
        await store.refresh()
        let panel = try Self.cluePanel(fixture, store)
        await listings.holdNext()
        let stale = Task { await store.refresh() }
        do {
            try await listings.waitForCalls(2)
            try await panel.tap().value
        } catch {
            await listings.releaseAll()
            await stale.value
            throw error
        }
        XCTAssertNil(store.bag.entry(for: Self.clueID))
        await listings.release(2)
        await stale.value
        XCTAssertNil(store.bag.entry(for: Self.clueID))
    }

    func testClueDelayedInvisibleOrInactiveOpenKeepsReceiptWithoutCelebration() async throws {
        for becomesInactive in [false, true] {
            let fixture = try CommonDropReadFixture()
            defer { fixture.close() }
            fixture.settings.appWriteKey = "fixture-write"
            let api = ControlledWorkoutRead(Self.response(items: Self.commonItems))
            let store = Self.clues(fixture, opener: api)
            await store.refresh()
            let panel = try Self.cluePanel(fixture, store)
            try await withHeldOpen(api, panel) { opening in
                XCTAssertEqual(panel.chest.reveal.state, .opening)
                XCTAssertNil(panel.chest.freshOpenID)
                if becomesInactive {
                    // Going to the background pauses the store and ends the visit.
                    store.setActive(false)
                    panel.chest.leave()
                } else {
                    panel.isVisible = false
                }
                await api.release(1)
                await opening.value
                XCTAssertEqual(panel.chest.reveal.state, .opened(try Self.validatedDrop(items: Self.commonItems)))
                XCTAssertNil(panel.chest.freshOpenID)
                XCTAssertEqual(panel.feedback.sizes, [])
                XCTAssertNil(store.bag.entry(for: Self.clueID))
                XCTAssertTrue(store.openingIDs.isEmpty)
                panel.isVisible = true
                store.setActive(true)
                XCTAssertNil(panel.chest.freshOpenID)
            }
        }
    }

    /// The bag's clue casket and the drop on its workout's Log row are one
    /// bundle, so opening it in the bag must take the offer off the row.
    func testACasketOpenedInTheBagIsNoLongerOfferedByTheLog() async throws {
        let fixture = try CommonDropReadFixture()
        defer { fixture.close() }
        fixture.settings.appWriteKey = "fixture-write"
        let api = ControlledWorkoutRead(Self.response())
        let log = Self.history(fixture, opener: api)
        let bag = Self.clues(fixture, opener: api)
        await log.refresh()
        await bag.refresh()
        XCTAssertNotNil(log.drops.unopened(for: Self.workoutID))
        let casket = try XCTUnwrap(bag.sealedReward(for: Self.clueID, opened: { log.dropWasOpened(workoutID: $0) }),
                                   "The bag's casket has no chest to show.")
        try await DropPanel(casket, settings: fixture.settings).tap().value
        XCTAssertNil(bag.bag.entry(for: Self.clueID))
        XCTAssertNil(log.drops.unopened(for: Self.workoutID), "The Log still offers a casket the player has opened.")
    }

    /// The Log reads its drops and its workouts together, on every tab. A
    /// casket opened between the two answers was still shut in the first.
    func testALogReadUnderWayCannotOfferACasketOpenedInTheBag() async throws {
        let fixture = try CommonDropReadFixture()
        defer { fixture.close() }
        fixture.settings.appWriteKey = "fixture-write"
        let api = ControlledWorkoutRead(Self.response())
        let workouts = ControlledWorkoutRead(workoutHistoryFixture(id: Self.workoutID))
        let log = Self.history(fixture, opener: api, workouts: workouts)
        let bag = Self.clues(fixture, opener: api)
        await log.refresh()
        await bag.refresh()
        await workouts.holdNext()
        let underWay = Task { await log.refresh() }
        do {
            try await workouts.waitForCalls(2)
            let casket = try XCTUnwrap(bag.sealedReward(for: Self.clueID, opened: { log.dropWasOpened(workoutID: $0) }),
                                       "The bag's casket has no chest to show.")
            try await DropPanel(casket, settings: fixture.settings).tap().value
        } catch {
            await workouts.releaseAll()
            _ = await underWay.value
            throw error
        }
        XCTAssertNil(log.drops.unopened(for: Self.workoutID))
        await workouts.release(2)
        _ = await underWay.value
        XCTAssertNil(log.drops.unopened(for: Self.workoutID), "A read from before the opening put the casket back.")
        await log.refresh()
        XCTAssertNotNil(log.drops.unopened(for: Self.workoutID), "The next read is believed again.")
    }

    func testClueDuplicateKeepsReceiptWithoutCelebration() async throws {
        let fixture = try CommonDropReadFixture()
        defer { fixture.close() }
        fixture.settings.appWriteKey = "fixture-write"
        let api = ControlledWorkoutRead(Self.response(duplicate: true))
        let store = Self.clues(fixture, opener: api)
        await store.refresh()
        let panel = try Self.cluePanel(fixture, store)
        try await panel.tap().value
        XCTAssertEqual(panel.chest.reveal.state, .opened(try Self.validatedDrop(duplicate: true)))
        XCTAssertNil(panel.chest.freshOpenID)
        XCTAssertEqual(panel.feedback.sizes, [])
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
            let panel = try Self.cluePanel(fixture, store)
            try await withHeldOpen(api, panel) { opening in
                let oldVersion = fixture.settings.configurationVersion
                XCTAssertTrue(fixture.settings.save(serverURLString: fixture.settings.serverURLString,
                    readKey: changesAccount ? "account-b" : fixture.settings.readKey,
                    appWriteKey: "fixture-new-write", notificationWriteKey: "fixture-notification",
                    accountTag: nil, appleUserID: nil))
                XCTAssertGreaterThan(fixture.settings.configurationVersion, oldVersion)
                await store.refresh()
                XCTAssertNotNil(store.bag.entry(for: Self.clueID))
                await api.release(1)
                await opening.value
                XCTAssertEqual(panel.chest.reveal.state, .opening,
                               "Neither the old connection's items nor its error may be shown.")
                XCTAssertEqual(panel.visibilityReads, 0)
                XCTAssertNil(panel.chest.freshOpenID)
                XCTAssertEqual(panel.feedback.sizes, [])
                XCTAssertNotNil(store.bag.entry(for: Self.clueID))
                XCTAssertTrue(store.openingIDs.isEmpty)
            }
        }
    }

    /// The answer to the tap was lost, and then the Log's listing says that the chest is open.
    func testAChestFoundOpenAfterAFailedTapIsDrawnOpen() async throws {
        try ReleaseCheck.leavesOut("compares two pictures of a chest")
        let drop = try Self.validatedDrop(items: Self.commonItems + [.init(itemID: "lamp_standard", quantity: 1)])
        let arrived = try WorkoutViewHost(ShownChest.Page(chest: ShownChest(SealedRewardReveal(opened: drop))))
        defer { arrived.close() }
        _ = try await arrived.renderedText(test: self, name: "chest-open-on-arrival") { $0.contains("already opened") || $0.contains("added to your") }
        let open = arrived.picture()
        var tapped = try XCTUnwrap(SealedRewardReveal(reward: .sealed(dropID: Self.workoutID)))
        XCTAssertTrue(tapped.beginOpening())
        let chest = ShownChest(tapped)
        let host = try WorkoutViewHost(ShownChest.Page(chest: chest))
        defer { host.close() }
        tapped.fail(message: "Couldn't open this drop. Please try again.")
        chest.reveal = tapped
        let failed = try await host.renderedText(test: self, name: "chest-after-a-failed-tap") { $0.contains("still sealed") }
        XCTAssertTrue(failed.contains("still sealed"), failed)
        chest.reveal = SealedRewardReveal(opened: drop)
        let found = try await host.renderedText(test: self, name: "chest-found-open") { $0.contains("already opened") || $0.contains("added to your") }
        XCTAssertFalse(found.contains("still sealed"), found)
        // The page fades from the shut chest to the open one, and its words can be read
        // before that is over. The sparks in the chest's light drift with the clock, so two
        // pictures of one open chest differ as well: by 0.5% of their points on 24 December 2026.
        var difference = 1.0
        for _ in 0..<50 where difference >= 0.02 {
            try await Task.sleep(for: .milliseconds(100))
            difference = try Self.differingShare(host.picture(), open)
        }
        host.attach(host.picture(), to: self, name: "chest-found-open-settled")
        XCTAssertLessThan(difference, 0.02, "The same open chest looks different when a failed tap came before it.")
    }

    /// The share of points whose colour differs by more than the eye would miss.
    private static func differingShare(_ one: UIImage, _ other: UIImage) throws -> Double {
        func points(_ image: UIImage) throws -> [UInt8] {
            let width = 200, height = 400, picture = try XCTUnwrap(image.cgImage)
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            try bytes.withUnsafeMutableBytes { bytes in
                try XCTUnwrap(CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                    .draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            return bytes
        }
        let first = try points(one), second = try points(other)
        let differing = stride(from: 0, to: first.count, by: 4).count { start in
            (start..<start + 3).contains { abs(Int(first[$0]) - Int(second[$0])) > 24 }
        }
        return Double(differing) / Double(first.count / 4)
    }

    @MainActor @Observable
    fileprivate final class ShownChest {
        var reveal: SealedRewardReveal
        init(_ reveal: SealedRewardReveal) { self.reveal = reveal }

        struct Page: View {
            let chest: ShownChest
            var body: some View {
                ZStack {
                    IronroadStyle.background.ignoresSafeArea()
                    PhoneSealedRewardView(reveal: chest.reveal, canOpen: true, open: {}).padding(20)
                }
                .environment(\.scenePhase, .active)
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
        let oldPanel = try Self.logPanel(fixture, model)
        await api.holdNext()
        let old = try oldPanel.tap()
        var tasks = [old]
        do {
            try await api.waitForCalls(1)
            let oldVersion = fixture.settings.configurationVersion
            let oldScope = RecoveryEnergyScopeIdentity.make(baseURL: fixture.settings.cacheBaseURL,
                                                           readKey: fixture.settings.readKey)
            XCTAssertTrue(fixture.settings.save(serverURLString: fixture.settings.serverURLString,
                readKey: changesAccount ? "account-b" : fixture.settings.readKey,
                appWriteKey: "fixture-new-write", notificationWriteKey: "fixture-notification",
                accountTag: nil, appleUserID: nil))
            XCTAssertGreaterThan(fixture.settings.configurationVersion, oldVersion)
            let newScope = RecoveryEnergyScopeIdentity.make(baseURL: fixture.settings.cacheBaseURL,
                                                           readKey: fixture.settings.readKey)
            XCTAssertEqual(oldScope == newScope, !changesAccount)
            await model.refresh()
            let replacementItems = [SessionDropItemPayload(itemID: "stack_pin_dirk", quantity: 3)]
            await api.succeed(Self.response(items: replacementItems))
            await api.holdNext()
            let panel = try Self.logPanel(fixture, model)
            let current = try panel.tap()
            tasks.append(current)
            try await api.waitForCalls(2)
            if completesNewFirst {
                await api.release(2)
                await current.value
            }
            await api.release(1)
            await old.value
            XCTAssertEqual(oldPanel.chest.reveal.state, .opening, "The obsolete answer belongs to no screen.")
            XCTAssertEqual(oldPanel.feedback.sizes, [])
            if !completesNewFirst {
                XCTAssertEqual(model.openingDropIDs, [Self.workoutID],
                               "An obsolete defer must not clear the new request's ownership.")
                XCTAssertNotNil(model.drops.unopened(for: Self.workoutID))
                XCTAssertEqual(panel.chest.reveal.state, .opening)
                await api.release(2)
                await current.value
            }
            XCTAssertEqual(panel.chest.reveal.state, .opened(try Self.validatedDrop(items: replacementItems)))
            XCTAssertEqual(panel.chest.freshOpenID, Self.workoutID)
            XCTAssertEqual(panel.feedback.sizes, [.small])
            XCTAssertTrue(model.openingDropIDs.isEmpty)
            XCTAssertNil(model.drops.unopened(for: Self.workoutID))
        } catch {
            await drain(api, tasks: tasks)
            throw error
        }
        await drain(api, tasks: tasks)
    }

    /// Every exit releases held continuations and awaits the fixture's tasks.
    /// No simulator, shared resource or cache belonging to another test is touched.
    private func withHeldOpen(_ api: ControlledWorkoutRead<OpenDropsResponse>, _ panel: DropPanel,
                              exercise: @MainActor (Task<Void, Never>) async throws -> Void) async throws {
        await api.holdNext()
        let opening = try panel.tap()
        do {
            try await api.waitForCalls(1)
            try await exercise(opening)
        } catch {
            await drain(api, tasks: [opening])
            throw error
        }
        await drain(api, tasks: [opening])
    }

    private func drain(_ api: ControlledWorkoutRead<OpenDropsResponse>, tasks: [Task<Void, Never>]) async {
        for task in tasks { task.cancel() }
        await api.releaseAll()
        for task in tasks { await task.value }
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
                                opener: ControlledWorkoutRead<OpenDropsResponse>,
                                workouts: ControlledWorkoutRead<WorkoutListPayload>? = nil) -> PhoneAdventureLogViewModel {
        let history = workoutHistoryFixture(id: workoutID)
        let drops = listing
        return PhoneAdventureLogViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in try await workouts?.read() ?? history }, dropsRequest: { _, _ in drops },
            openDropRequest: { _, _, _, _ in try await opener.read() })
    }

    /// The chests the Log and the bag themselves hand to their panels.
    private static func logPanel(_ fixture: CommonDropReadFixture,
                                 _ model: PhoneAdventureLogViewModel) throws -> DropPanel {
        DropPanel(try XCTUnwrap(model.sealedReward(for: workoutID), "The Log row has no chest to show."),
                  settings: fixture.settings)
    }

    private static func cluePanel(_ fixture: CommonDropReadFixture,
                                  _ store: PhoneClueScrollStore) throws -> DropPanel {
        DropPanel(try XCTUnwrap(store.sealedReward(for: clueID), "The bag's casket has no chest to show."),
                  settings: fixture.settings)
    }

    private static func clues(_ fixture: CommonDropReadFixture,
                              opener: ControlledWorkoutRead<OpenDropsResponse>,
                              drops listings: ControlledWorkoutRead<SessionDropsPayload>? = nil) -> PhoneClueScrollStore {
        let scroll = ClueScrollPayload(id: "common-component-scroll", template: "sets_above_intensity",
            conditionText: "Three sets above 85% on any horizontal push", skill: "chest",
            target: 3, progress: 3, issuedAt: Date(timeIntervalSince1970: 1_799_900_000),
            completedAt: Date(timeIntervalSince1970: 1_800_000_000), completedWorkoutID: workoutID,
            reward: [.init(itemID: "lamp_lesser", quantity: 1)])
        let drops = listing
        return PhoneClueScrollStore(settings: fixture.settings,
            fetchQuests: { _, _ in .init(active: [], completed: [scroll]) },
            fetchDrops: { _, _ in try await listings?.read() ?? drops },
            openDrop: { _, _, _, _ in try await opener.read() })
    }
}

/// One chest as a panel shows it, tapped by the test. `isVisible` is what the
/// panel answers when the opening asks whether the player is still looking.
@MainActor
private final class DropPanel {
    let detail: PhoneSealedRewardDetail
    let feedback = CelebrationFeedbackRecorder()
    var isVisible = true
    private(set) var visibilityReads = 0
    private let settings: ConnectionSettings

    var chest: SealedRewardOpening { detail.chest }

    init(_ detail: PhoneSealedRewardDetail, settings: ConnectionSettings) {
        self.detail = detail
        self.settings = settings
    }

    func open() -> Task<Void, Never>? {
        chest.open(settings: settings, itemLog: nil, feedback: feedback, isOnScreen: {
            self.visibilityReads += 1
            return self.isVisible
        }, request: detail.request, opened: detail.opened)
    }

    func tap() throws -> Task<Void, Never> {
        try XCTUnwrap(open(), "A tap on a shut chest must start opening it.")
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
            appWriteKey: "fixture-initial-write", notificationWriteKey: "fixture-initial-notification",
            accountTag: nil, appleUserID: nil) else {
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
