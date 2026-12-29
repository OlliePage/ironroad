import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

/// Native fixtures exercise the actual views. They cannot register capability,
/// construct Health evidence or issue a reward on a configured account.
@MainActor
final class PhoneRoadwardenPresentationTests: XCTestCase {
    func testRoadwardenProofIsolatedWithConflictingLaunchFlags() {
        XCTAssertTrue(DeveloperLaunchMode.isIsolated([RoadwardenProofConfiguration.launchArgument]))
        XCTAssertTrue(DeveloperLaunchMode.isIsolated([
            RoadwardenProofConfiguration.launchArgument, "--ironroad-live-demo", "--ironroad-demo-world"
        ]))
    }

    func testProofConfigurationIsDeterministicAndHasAllNarrativeBeats() {
        let configuration = RoadwardenProofConfiguration(arguments: [
            "--roadwarden-beat=pending", "--roadwarden-grade=radiant"
        ])
        XCTAssertEqual(configuration.beat, .pending)
        XCTAssertEqual(configuration.grade, .radiant)
        XCTAssertEqual(RoadwardenProofBeat.walkthrough.count, 14)
        XCTAssertEqual(RoadwardenProofBeat.walkthrough.first, .ordinary)
        XCTAssertEqual(RoadwardenProofBeat.walkthrough.last, .returned)
        XCTAssertFalse(configuration.notice(for: .pending).verified)
        XCTAssertTrue(configuration.notice(for: .pending).checking)
        XCTAssertFalse(configuration.notice(for: .progress).cosmeticAwarded)
        XCTAssertTrue(configuration.notice(for: .lamp).verified)
        XCTAssertEqual(configuration.notice(for: .board).remaining(at: configuration.now), "Leaves in 7 days")
        XCTAssertEqual(RoadwardenProofConfiguration(arguments: ["--roadwarden-grade=unknown"]).grade, .greater)
    }

    func testEachLampGradeUsesItsOwnArtwork() {
        let artwork = RandomEventArtwork()
        XCTAssertEqual(artwork.lamp(for: .lesser), "RoadwardenLampLesser")
        XCTAssertEqual(artwork.lamp(for: .standard), "RoadwardenLampStandard")
        XCTAssertEqual(artwork.lamp(for: .greater), "RoadwardenLampGreater")
        XCTAssertEqual(artwork.lamp(for: .radiant), "RoadwardenLampRadiant")
    }

    func testForgedCosmeticStageWithoutAwardCannotClaimBagGrant() async throws {
        try ReleaseCheck.leavesOut("reads the words of the visitors' board")
        var display = notice(verified: true)
        display.cosmeticAwarded = false
        let host = try WorkoutViewHost(PhoneRandomEventEncounter(notice: display,
            stage: .cosmetic, advance: {}, skip: {}))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "roadwarden-cosmetic-guard") {
            $0.contains("challenge verified")
        }
        XCTAssertFalse(text.contains("added to your inventory"), text)
    }

    func testFixtureSkipNeverAdvancesProofOrRewardFacts() {
        var state = RoadwardenProofState(beat: .arrival)
        state.skip()
        XCTAssertEqual(state.beat, .board)
        let configuration = RoadwardenProofConfiguration(arguments: [])
        XCTAssertFalse(configuration.notice(for: state.beat).verified)
        state = .init(beat: .lamp)
        state.skip()
        XCTAssertEqual(state.beat, .returned)
    }

    func testNarrowRewardKeepsPinnedActionAndReceipt() async throws {
        try ReleaseCheck.leavesOut("reads the words of the visitors' board")
        let configuration = RoadwardenProofConfiguration(arguments: ["--roadwarden-grade=radiant"])
        let host = try WorkoutViewHost(PhoneRandomEventEncounter(
            notice: configuration.notice(for: .lamp), stage: .lamp, advance: {}, skip: {},
            referenceDate: configuration.now)
            .frame(width: 320, height: 568))
        defer { host.close() }
        let firstText = try await host.renderedText(test: self, name: "roadwarden-narrow-max-action") {
            $0.contains("continue")
        }
        XCTAssertTrue(firstText.contains("continue"), firstText)
        try host.scrollMainContentToBottom()
        let receiptText = try await host.renderedText(test: self, name: "roadwarden-narrow-max-receipt") {
            $0.contains("inventory")
        }
        XCTAssertTrue(receiptText.contains("inventory"), receiptText)
    }

    func testBackgroundPoseDoesNotAdvancePresentation() async throws {
        try ReleaseCheck.leavesOut("reads the words of the visitors' board")
        var advances = 0
        var skips = 0
        let host = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice(verified: true),
            stage: .opening, advance: { advances += 1 }, skip: { skips += 1 })
            .environment(\.scenePhase, .background))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "roadwarden-background-opening") {
            $0.contains("continue")
        }
        XCTAssertTrue(text.contains("continue"), text)
        XCTAssertEqual(advances, 0)
        XCTAssertEqual(skips, 0)
    }

    func testEquipmentArtProofStaysIsolatedWithConflictingLiveDemoFlag() {
        XCTAssertTrue(DeveloperLaunchMode.isIsolated(["--ironroad-equipment-art-proof"]))
        XCTAssertTrue(DeveloperLaunchMode.isIsolated(["--ironroad-equipment-art-proof", "--ironroad-live-demo"]))
        XCTAssertFalse(DeveloperLaunchMode.isIsolated(["--ironroad-live-demo"]))
    }

    func testBagArtworkKeepsAliasesAndMissingImageFallback() {
        let available: Set<String> = ["EquipmentIronboundBarbell", "RoadwardenBoots", "RoadwardenLampGreater", "RoadwardenLampLesser", "RoadwardenLampStandard", "RoadwardenLampRadiant",
                                      "Item_wood_axe", "Item_wayfarer_boots", "Item_road_amulet_compact"]
        func name(_ id: ItemID) -> String? {
            ItemArtworkAsset.name(for: id, imageExists: available.contains)
        }
        XCTAssertEqual(name("ironbound_barbell"), "EquipmentIronboundBarbell")
        XCTAssertEqual(name("roadwarden_boots"), "RoadwardenBoots")
        XCTAssertEqual(name("lamp_greater"), "RoadwardenLampGreater")
        XCTAssertEqual(name("lamp_lesser"), "RoadwardenLampLesser")
        XCTAssertEqual(name("lamp_standard"), "RoadwardenLampStandard")
        XCTAssertEqual(name("lamp_radiant"), "RoadwardenLampRadiant")
        XCTAssertNil(name("lamp_unknown"))
        XCTAssertEqual(name("wood_axe"), "Item_wood_axe")
        XCTAssertEqual(name("wayfarer_boots"), "Item_wayfarer_boots")
        XCTAssertEqual(name("road_amulet"), "Item_road_amulet_compact")
        XCTAssertEqual(ItemCatalog.item("wayfarer_boots")?.assetName, "Item_wayfarer_boots")
        XCTAssertNil(name("iron_maul"))
        XCTAssertNil(name("unknown_item"))
        XCTAssertNil(ItemArtworkAsset.name(for: "roadwarden_boots", imageExists: { _ in false }))
    }

    func testPendingBoardNeverClaimsVerifiedOrBagGrant() async throws {
        try ReleaseCheck.leavesOut("reads the words of the visitors' board")
        let host = try WorkoutViewHost(PhoneRandomEventBoard(notice: notice(checking: true)) {})
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "roadwarden-checking") { $0.contains("checking progress") }
        XCTAssertTrue(text.contains("checking progress"), text)
        XCTAssertTrue(text.contains("8.4"), text)
        XCTAssertFalse(text.contains("challenge verified") || text.contains("added to your inventory"), text)
    }

    func testActualRewardViewsHaveReadableGradeAndSeparateCosmeticBeat() async throws {
        try ReleaseCheck.leavesOut("reads the words of the visitors' board")
        for stage in [RandomEventPresentationStage.lamp, .cosmetic] {
            let host = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice(verified: true),
                stage: stage, advance: {}, skip: {}).environment(\.scenePhase, .active))
            // A reading can omit a large bitmap heading entirely, so the wait asks for it too.
            let reward = stage == .lamp ? "greater lamp" : "boots"
            let text = try await host.renderedText(test: self, name: "roadwarden-\(stage.rawValue)") {
                $0.contains("added to your inventory") && $0.contains(reward)
            }
            host.close()
            XCTAssertTrue(text.contains(reward), text)
            XCTAssertTrue(text.contains("added to your inventory"), text)
        }
    }

    func testUnverifiedForgedPresentationStateCannotShowReward() async throws {
        try ReleaseCheck.leavesOut("reads the words of the visitors' board")
        let host = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice(checking: true),
            stage: .lamp, advance: {}, skip: {}))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "roadwarden-pending-stage-guard") {
            $0.contains("checking progress")
        }
        XCTAssertFalse(text.contains("added to your inventory"), text)
    }

    func testQuietBoardAndChallengeKeepActionsReadable() async throws {
        try ReleaseCheck.leavesOut("reads the words of the visitors' board")
        let quiet = try WorkoutViewHost(PhoneRandomEventBoard(notice: nil) {})
        let quietText = try await quiet.renderedText(test: self, name: "roadwarden-quiet") { $0.contains("quiet") }
        quiet.close()
        XCTAssertTrue(quietText.contains("quiet"), quietText)
        let challenge = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice(), stage: .challenge,
            advance: {}, skip: {}))
        defer { challenge.close() }
        let text = try await challenge.renderedText(test: self, name: "roadwarden-challenge") {
            $0.contains("continue")
        }
        XCTAssertTrue(text.contains("continue"), text)
    }

    private func notice(checking: Bool = false, verified: Bool = false) -> RandomEventNotice {
        .init(challenge: "Cover 8 km in one outing", lampGrade: .greater,
              bestMetres: 8_400, targetMetres: 8_000, checking: checking, verified: verified,
              cosmeticAwarded: true, cosmeticAlreadyOwned: false,
              departsAt: Date().addingTimeInterval(7 * 86_400))
    }
}


extension PhoneRoadwardenPresentationTests {
    /// A visitor the server may send is never met as bare paper, nor with a keepsake in the bronze box.
    func testEveryVisitorWhoMayComeHasAPaintingAndAKeepsakePicture() {
        for visitor in RandomEventVisitors.all where visitor.id != .roadwarden {
            XCTAssertTrue(RandomEventArtwork(visitorID: visitor.id).hasScene, visitor.name)
            let asset = ItemCatalog.item(visitor.cosmeticItemID)?.assetName ?? ""
            XCTAssertNotNil(UIImage(named: asset), visitor.name)
        }
    }

    func testLiftingBoardUsesItsOwnVisitorProgressAndPainting() async throws {
        try ReleaseCheck.leavesOut("reads the words of the visitors' board")
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        let event = RandomEventPayload(id: 81, visitorID: .quarryman, templateID: .effortsOnSkill,
            params: .init(skill: .chest, target: 5), conditionText: "Make five efforts in one sitting",
            pitch: .atLevel, targetLevel: 20, lampGrade: .greater, cosmeticAlreadyOwned: false,
            arrivedAt: instant.addingTimeInterval(-100), departsAt: instant.addingTimeInterval(259_200),
            completedAt: nil, reward: [], rewardWorkoutID: nil, progress: 3)
        let notice = RandomEventNotice(event: event, bestMetres: 9_000, checking: false, isDeparture: false)
        let artwork = RandomEventArtwork(visitorID: event.visitorID)
        XCTAssertNotEqual(artwork.backdropSlot, "RoadwardenRoad")
        let host = try WorkoutViewHost(PhoneRandomEventBoard(notice: notice, artwork: artwork,
            continueAction: {}, referenceDate: instant).frame(width: 402, height: 874))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "visitors-waller-board") {
            $0.contains("drystone waller") && $0.contains("efforts")
        }
        XCTAssertTrue(text.replacingOccurrences(of: " ", with: "").contains("3/5efforts"), text)
        XCTAssertTrue(text.contains("leaves in 3 days"), text)
        XCTAssertFalse(text.contains("best outing"), text)
        try host.scrollMainContentToBottom()
        let rewards = try await host.renderedText(test: self, name: "visitors-waller-reward") {
            $0.contains("waller") && $0.contains("ring")
        }
        XCTAssertTrue(rewards.contains("greater lamp"), rewards)
        XCTAssertFalse(rewards.contains("boots"), rewards)
    }

    func testDepartureShowsVisitorFarewellWithoutRewardControls() async throws {
        try ReleaseCheck.leavesOut("reads the words of the visitors' board")
        let event = RandomEventPayload(id: 82, visitorID: .ironbelly, templateID: .coreHold,
            params: .init(skill: .core, target: 60), conditionText: "Hold for one minute",
            pitch: .atLevel, targetLevel: 20, lampGrade: .lesser, cosmeticAlreadyOwned: false,
            arrivedAt: Date(timeIntervalSince1970: 1_799_000_000), departsAt: Date(timeIntervalSince1970: 1_799_100_000),
            completedAt: nil, reward: [], rewardWorkoutID: nil, progress: 40)
        let notice = RandomEventNotice(event: event, bestMetres: 0, checking: false, isDeparture: true)
        let host = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice, stage: .farewell,
            artwork: .init(visitorID: event.visitorID), advance: {}, skip: {}).frame(width: 402, height: 874))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "visitors-gatepost-farewell") {
            $0.contains("stands aside")
        }
        XCTAssertTrue(text.contains("return"), text)
        XCTAssertFalse(text.contains("open casket"), text)
        XCTAssertFalse(text.contains("added to your inventory"), text)
        // No soft landing: it says the challenge failed and what that cost.
        XCTAssertTrue(text.contains("challenge failed"), text)
        XCTAssertTrue(text.replacingOccurrences(of: " ", with: "").contains("40/60seconds"), text)
        XCTAssertTrue(text.contains("lesser lamp"), text)
        // It won, and crows before it says goodbye.
        let crow = try XCTUnwrap(text.range(of: "neither did my lamp"), text)
        let goodbye = try XCTUnwrap(text.range(of: "stands aside"), text)
        XCTAssertLessThan(crow.lowerBound, goodbye.lowerBound, text)
    }

    func testTheBareBoardKeepsEveryVisitMetOrFailed() async throws {
        try ReleaseCheck.leavesOut("reads the words of the visitors' board")
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let record = RandomEventRecordPage(
            visits: [.init(id: 2, visitorID: .quarryman, isMet: false, reached: "3 / 5 efforts", endedAt: day),
                     .init(id: 1, visitorID: .quarryman, isMet: true, reached: "5 / 5 efforts", endedAt: day.addingTimeInterval(-1_000_000))],
            tallies: [.init(visitorID: .quarryman, met: 1, failed: 1)])
        let host = try WorkoutViewHost(PhoneRandomEventBoard(notice: nil, continueAction: {}, record: record)
            .frame(width: 402, height: 1_400))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "visitors-record") { $0.contains("your record") }
        // The reader loses a space between a figure and a word.
        XCTAssertTrue(text.replacingOccurrences(of: " ", with: "").contains("met1of2"), text)
        XCTAssertTrue(text.contains("failed"), text)
        XCTAssertTrue(text.replacingOccurrences(of: " ", with: "").contains("3/5efforts"), text)
    }

    func testPermanentVisitorsBoardCanStandBare() async throws {
        try ReleaseCheck.leavesOut("reads the words of the visitors' board")
        let host = try WorkoutViewHost(PhoneRandomEventBoard(notice: nil, continueAction: {})
            .frame(width: 320, height: 568))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "visitors-bare-board") {
            $0.contains("road is quiet")
        }
        XCTAssertFalse(text.contains("continue"), text)
        XCTAssertFalse(text.contains("casket"), text)
    }
}
