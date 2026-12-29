import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
import XCTest
@testable import Ironroad

@MainActor
@Suite("Celebration presenter rendering")
struct CelebrationPresenterRenderTests {
    @Test func actualPhonePresentersAtNarrowAndWideWidths() throws {
        for width in [CGFloat(280), 342] {
            let notice = SmallCelebrationNotice.equipped(item: EquipmentCatalog.ironboundBarbell, configurationVersion: 1)
            try export(PhoneSmallCelebrationToast(notice: notice), width: width, name: "toast-\(Int(width))")
            var reveal = try #require(SealedRewardReveal(reward: .sealed(dropID: "capture", clueCasket: false)))
            _ = reveal.beginOpening()
            reveal.finish(.init(workoutID: "capture", items: [
                .init(itemID: "lamp_lesser", quantity: 2), .init(itemID: "fragment_iron_frame", quantity: 1),
                .init(itemID: "lamp_standard", quantity: 1), .init(itemID: "fragment_ash_icons", quantity: 3),
                .init(itemID: "lamp_greater", quantity: 1), .init(itemID: "fragment_moor_palette", quantity: 1),
                .init(itemID: "lamp_radiant", quantity: 1)], opened: true, duplicate: false))
            try export(PhoneSealedRewardView(reveal: reveal, canOpen: false, open: {}, takeAll: {}),
                       width: width, name: "casket-\(Int(width))")
        }
    }

    private func export<Content: View>(_ view: Content, width: CGFloat, name: String) throws {
        let renderer = ImageRenderer(content: view.frame(width: width).background(IronroadStyle.background))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int(width * 2))
        let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("celebration-presenter-captures")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent(name + ".png")
        let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        Attachment.record(try Data(contentsOf: file), named: name + ".png")
    }
}

@MainActor
final class CelebrationToastRootCaptureTests: XCTestCase {
    func testConfirmedEquipToastSitsOverHomeThenExpiresWithoutChangingTheWornItem() async throws {
        try ReleaseCheck.leavesOut("waits for a small message to go")
        let reads = WorkoutReadFixture()
        defer { reads.removeCache() }
        let settings = reads.settings
        settings.appWriteKey = "fixture-write"
        let owned = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "toast-capture",
            acquiredAt: Date(timeIntervalSince1970: 1_700_000_000), isEquipped: false)
        let worn = OwnedEquipmentItemPayload(item: owned.item, sourceWorkoutID: owned.sourceWorkoutID,
            acquiredAt: owned.acquiredAt, isEquipped: true)
        let body = try JSONEncoder().encode(EquipmentStatePayload(items: [worn]))
        let equipment = PhoneEquipmentViewModel(settings: settings, request: { _, _ in .init(items: [owned]) },
            transport: { request in
                (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!)
            }, feedback: CelebrationFeedbackRecorder())
        await equipment.refresh()
        let inbox = PhoneOutcomeInbox(clientProvider: { nil })
        let notifications = PhoneNotificationCoordinator(center: PhoneNotificationCenterFake(state: .denied),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(platform: .ios, storage: CoordinatorMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "toast-test", inbox: inbox)
        let host = try WorkoutViewHost(PhoneRootScreen(viewModel: .preview(), settings: settings,
            energyStore: RecoveryEnergyStore(settings: settings,
                persistence: RecoveryEnergyPersistence(rootOverride: reads.directory.appendingPathComponent("energy")),
                permitsRefresh: { false }), notifications: notifications, lampSpends: PhoneLampSpendBook(settings: settings),
            runsLiveRefreshes: false, initialDestination: .home, equipment: equipment)
            .environment(\.scenePhase, .active).preferredColorScheme(.dark))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(500))
        await equipment.equip(copyID: owned.copyID)
        try await Task.sleep(for: .milliseconds(350))
        let text = try await host.renderedText(test: self, name: "celebration-toast-real-home",
            until: { $0.contains("equipped") && $0.contains("ronbound barbel") })
        XCTAssertTrue(text.contains("equipped"), text)
        // OCR reads the house face's initial I as J at this exact scale.
        // On a busy Mac the toast is still fading in, and the last l reads as t or f.
        // The full canonical name is checked independently on the accepted event.
        XCTAssertTrue(text.contains("ronbound barbel"), text)
        XCTAssertEqual(equipment.lastSmallCelebration?.text, "Equipped: Ironbound Barbell")
        try await Task.sleep(for: .milliseconds(2200))
        let rest = try host.renderedText(test: self, name: "celebration-toast-real-home-expired")
        XCTAssertFalse(rest.contains("equipped:"), rest)
        XCTAssertEqual(equipment.equippedWeapon?.copyID, owned.copyID)
        XCTAssertNil(inbox.banner)
    }
}
