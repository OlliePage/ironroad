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
            "--roadwarden-beat=pending", "--roadwarden-grade=radiant",
            "--roadwarden-reduce-motion", "--roadwarden-largest-text"
        ])
        XCTAssertEqual(configuration.beat, .pending)
        XCTAssertEqual(configuration.grade, .radiant)
        XCTAssertTrue(configuration.reduceMotion)
        XCTAssertTrue(configuration.largestText)
        XCTAssertEqual(RoadwardenProofBeat.walkthrough.count, 14)
        XCTAssertEqual(RoadwardenProofBeat.walkthrough.first, .ordinary)
        XCTAssertEqual(RoadwardenProofBeat.walkthrough.last, .returned)
        XCTAssertFalse(configuration.notice(for: .pending).verified)
        XCTAssertTrue(configuration.notice(for: .pending).checking)
        XCTAssertFalse(configuration.notice(for: .progress).cosmeticAwarded)
        XCTAssertTrue(configuration.notice(for: .lamp).verified)
        XCTAssertEqual(configuration.notice(for: .board).remaining(at: configuration.now), "7 days remaining")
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
        var display = notice(verified: true)
        display.cosmeticAwarded = false
        let host = try WorkoutViewHost(PhoneRandomEventEncounter(notice: display,
            stage: .cosmetic, advance: {}, skip: {}, reduceMotionOverride: true))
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

    func testNarrowMaximumTextRewardKeepsPinnedActionAndReceipt() async throws {
        let configuration = RoadwardenProofConfiguration(arguments: ["--roadwarden-grade=radiant"])
        let host = try WorkoutViewHost(PhoneRandomEventEncounter(
            notice: configuration.notice(for: .lamp), stage: .lamp, advance: {}, skip: {},
            reduceMotionOverride: true, referenceDate: configuration.now)
            .environment(\.dynamicTypeSize, .accessibility5)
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
        var advances = 0
        var skips = 0
        let host = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice(verified: true),
            stage: .opening, advance: { advances += 1 }, skip: { skips += 1 },
            reduceMotionOverride: true).environment(\.scenePhase, .background))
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
        let host = try WorkoutViewHost(PhoneRandomEventBoard(notice: notice(checking: true)) {})
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "roadwarden-checking") { $0.contains("checking progress") }
        XCTAssertTrue(text.contains("checking progress"), text)
        XCTAssertTrue(text.contains("8.4"), text)
        XCTAssertFalse(text.contains("challenge verified") || text.contains("added to your inventory"), text)
    }

    func testActualRewardViewsHaveReadableGradeAndSeparateCosmeticBeat() async throws {
        for stage in [RandomEventPresentationStage.lamp, .cosmetic] {
            let host = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice(verified: true),
                stage: stage, advance: {}, skip: {}))
            let text = try await host.renderedText(test: self, name: "roadwarden-\(stage.rawValue)") {
                $0.contains("added to your inventory")
            }
            host.close()
            XCTAssertTrue(text.contains(stage == .lamp ? "greater lamp" : "boots"), text)
            XCTAssertTrue(text.contains("added to your inventory"), text)
        }
    }

    func testUnverifiedForgedPresentationStateCannotShowReward() async throws {
        let host = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice(checking: true),
            stage: .lamp, advance: {}, skip: {}))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "roadwarden-pending-stage-guard") {
            $0.contains("checking progress")
        }
        XCTAssertFalse(text.contains("added to your inventory"), text)
    }

    func testQuietBoardAndLargeTextKeepActionsReadable() async throws {
        let quiet = try WorkoutViewHost(PhoneRandomEventBoard(notice: nil) {})
        let quietText = try await quiet.renderedText(test: self, name: "roadwarden-quiet") { $0.contains("quiet") }
        quiet.close()
        XCTAssertTrue(quietText.contains("quiet"), quietText)
        let large = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice(), stage: .challenge,
            advance: {}, skip: {}, reduceMotionOverride: true)
            .environment(\.dynamicTypeSize, .accessibility5))
        defer { large.close() }
        let text = try await large.renderedText(test: self, name: "roadwarden-large-reduced-motion") {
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
