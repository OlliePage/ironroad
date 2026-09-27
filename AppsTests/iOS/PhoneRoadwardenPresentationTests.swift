import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

/// Native fixtures exercise the actual views. They cannot register capability,
/// construct Health evidence or issue a reward on a configured account.
@MainActor
final class PhoneRoadwardenPresentationTests: XCTestCase {
    func testEquipmentArtProofStaysIsolatedWithConflictingLiveDemoFlag() {
        XCTAssertTrue(DeveloperLaunchMode.isIsolated(["--ironroad-equipment-art-proof"]))
        XCTAssertTrue(DeveloperLaunchMode.isIsolated(["--ironroad-equipment-art-proof", "--ironroad-live-demo"]))
        XCTAssertFalse(DeveloperLaunchMode.isIsolated(["--ironroad-live-demo"]))
    }

    func testBagArtworkKeepsAliasesAndMissingImageFallback() {
        let available: Set<String> = ["EquipmentIronboundBarbell", "RoadwardenBoots", "RoadwardenLamp",
                                      "Item_wood_axe", "Item_wayfarer_boots", "Item_road_amulet_compact"]
        func name(_ id: ItemID) -> String? {
            ItemArtworkAsset.name(for: id, imageExists: available.contains)
        }
        XCTAssertEqual(name("ironbound_barbell"), "EquipmentIronboundBarbell")
        XCTAssertEqual(name("roadwarden_boots"), "RoadwardenBoots")
        XCTAssertEqual(name("lamp_greater"), "RoadwardenLamp")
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
        XCTAssertFalse(text.contains("challenge verified") || text.contains("added to your bag"), text)
    }

    func testActualRewardViewsHaveReadableGradeAndSeparateCosmeticBeat() async throws {
        for stage in [RandomEventPresentationStage.lamp, .cosmetic] {
            let host = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice(verified: true),
                stage: stage, advance: {}, skip: {}))
            let text = try await host.renderedText(test: self, name: "roadwarden-\(stage.rawValue)") {
                $0.contains("added to your bag")
            }
            host.close()
            XCTAssertTrue(text.contains(stage == .lamp ? "greater lamp" : "boots"), text)
            XCTAssertTrue(text.contains("added to your bag"), text)
        }
    }

    func testUnverifiedForgedPresentationStateCannotShowReward() async throws {
        let host = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice(checking: true),
            stage: .lamp, advance: {}, skip: {}))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "roadwarden-pending-stage-guard") {
            $0.contains("checking progress")
        }
        XCTAssertFalse(text.contains("added to your bag"), text)
    }

    func testQuietBoardAndLargeTextKeepActionsReadable() async throws {
        let quiet = try WorkoutViewHost(PhoneRandomEventBoard(notice: nil) {})
        let quietText = try await quiet.renderedText(test: self, name: "roadwarden-quiet") { $0.contains("quiet") }
        quiet.close()
        XCTAssertTrue(quietText.contains("quiet"), quietText)
        let large = try WorkoutViewHost(PhoneRandomEventEncounter(notice: notice(), stage: .challenge,
            advance: {}, skip: {}, reduceMotionOverride: true)
            .environment(\.dynamicTypeSize, .accessibility3))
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
