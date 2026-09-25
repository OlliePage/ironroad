import Foundation
import IronroadCore
import UIKit
import UserNotifications
import XCTest
@testable import Ironroad

final class LevelUpNotificationServiceTests: XCTestCase {
    func testRealServiceAttachesBoundedBundledArtAndPreservesAlert() throws {
        let content = notificationPreviewContent()
        var delivered: [UNNotificationContent] = []
        let service = LevelUpNotificationService()
        service.didReceive(.init(identifier: "local-service-test", content: content, trigger: nil)) { delivered.append($0) }
        service.serviceExtensionTimeWillExpire()
        XCTAssertEqual(delivered.count, 1)
        let result = try XCTUnwrap(delivered.first)
        XCTAssertEqual(result.title, content.title)
        XCTAssertEqual(result.body, content.body)
        XCTAssertEqual(result.subtitle, content.subtitle)
        XCTAssertEqual(result.categoryIdentifier, content.categoryIdentifier)
        XCTAssertEqual(result.threadIdentifier, content.threadIdentifier)
        XCTAssertEqual(result.userInfo as NSDictionary, content.userInfo as NSDictionary)
        XCTAssertEqual(result.badge, content.badge)
        XCTAssertEqual(result.attachments.count, 1)
        if let attachment = result.attachments.first {
            let data = try Data(contentsOf: attachment.url)
            XCTAssertLessThanOrEqual(data.count, LevelUpNotificationThumbnail.maximumPNGBytes)
            let image = try XCTUnwrap(UIImage(data: data)?.cgImage)
            XCTAssertLessThanOrEqual(image.width, LevelUpNotificationThumbnail.maximumPixelDimension)
            XCTAssertLessThanOrEqual(image.height, LevelUpNotificationThumbnail.maximumPixelDimension)
            let art = XCTAttachment(image: UIImage(cgImage: image))
            art.name = "push-thumbnail-chest-30"; art.lifetime = .keepAlways; add(art)
        }
    }

    func testInvalidMetadataKeepsOriginalAndDoesNoImageWork() {
        let content = notificationPreviewContent(iconToken: "skill.unknown")
        var imageCalls = 0, completions = 0
        let delivery = LevelUpNotificationDelivery { _ in imageCalls += 1; return nil }
        delivery.receive(content) { result in
            completions += 1
            XCTAssertEqual(result, content)
        }
        delivery.expire()
        XCTAssertEqual(imageCalls, 0)
        XCTAssertEqual(completions, 1)
    }

    func testLegacyAggregateAlertRemainsOrdinaryTextWithoutImageWork() {
        let content = notificationPreviewContent()
        content.title = "4 levels gained!"
        content.body = "Chest 1 → 4 · Triceps 1 → 2 · +359 XP."
        content.userInfo.removeValue(forKey: "level_up_version")
        var imageCalls = 0, completions = 0
        let delivery = LevelUpNotificationDelivery { _ in imageCalls += 1; return nil }
        delivery.receive(content) { result in completions += 1; XCTAssertEqual(result, content) }
        delivery.expire()
        XCTAssertEqual(completions, 1)
        XCTAssertEqual(imageCalls, 0)
    }

    func testMissingArtAndRenderFailureCompleteOriginalOnce() {
        enum FixtureFailure: Error { case unavailable }
        let content = notificationPreviewContent()
        for throwsError in [false, true] {
            var completions = 0
            let delivery = LevelUpNotificationDelivery { _ in
                if throwsError { throw FixtureFailure.unavailable }
                return nil
            }
            delivery.receive(content) { result in completions += 1; XCTAssertEqual(result, content) }
            delivery.expire()
            delivery.expire()
            XCTAssertEqual(completions, 1)
        }
    }

    func testExpirationDuringPreparationRejectsLateAttachment() throws {
        let attachment = try notificationFixtureAttachment()
        let content = notificationPreviewContent()
        var delivery: LevelUpNotificationDelivery!
        var imageCalls = 0, completions = 0
        delivery = LevelUpNotificationDelivery { _ in
            imageCalls += 1
            delivery.expire()
            return attachment
        }
        delivery.receive(content) { result in completions += 1; XCTAssertEqual(result, content) }
        delivery.expire()
        XCTAssertEqual(imageCalls, 1)
        XCTAssertEqual(completions, 1)
    }

    func testReplacementCompletesBothRequestsOnceAndRejectsOldResult() throws {
        let attachment = try notificationFixtureAttachment()
        let first = notificationPreviewContent()
        let second = notificationPreviewContent(iconToken: "skill.triceps", eventID: phoneEventID(302), finalLevel: 2)
        var delivery: LevelUpNotificationDelivery!
        var eventIDs: [String] = [], imageCalls = 0
        delivery = LevelUpNotificationDelivery { preview in
            imageCalls += 1
            if preview.subject == .skill(.chest) {
                delivery.receive(second) { result in eventIDs.append(result.userInfo["event_id"] as? String ?? "") }
                return attachment
            }
            return nil
        }
        delivery.receive(first) { result in
            eventIDs.append(result.userInfo["event_id"] as? String ?? "")
            XCTAssertTrue(result.attachments.isEmpty)
        }
        delivery.expire()
        XCTAssertEqual(eventIDs, [phoneEventID(301), phoneEventID(302)])
        XCTAssertEqual(imageCalls, 2)
    }

    func testCompletionCanReenterExpiryWithoutDeadlockingOrRepeating() {
        let delivery = LevelUpNotificationDelivery { _ in nil }
        var completions = 0
        delivery.receive(notificationPreviewContent()) { _ in
            completions += 1
            delivery.expire()
        }
        XCTAssertEqual(completions, 1)
    }

    func testLevelUpPushMissingFinalLevelIsRejectedBeforeArt() {
        // The lighter `NotificationArtworkPreview` schema does not check
        // `final_level` at all, so before the third-review fix this content
        // would still get bundled art despite failing the stricter level-up
        // identity check `LevelUpNotificationPreview.parse` has always
        // enforced. Removing the key must now be rejected the same way an
        // unknown icon token already is.
        let content = notificationPreviewContent()
        content.userInfo.removeValue(forKey: "final_level")
        var imageCalls = 0, completions = 0
        let delivery = LevelUpNotificationDelivery { _ in imageCalls += 1; return nil }
        delivery.receive(content) { result in
            completions += 1
            XCTAssertEqual(result, content)
        }
        delivery.expire()
        XCTAssertEqual(imageCalls, 0)
        XCTAssertEqual(completions, 1)
    }

    func testDecayWarningPushAttachesArtWithoutAnyLevelUpFields() throws {
        // A decay-warning push carries `event_id` and `route` like every push
        // (`APNsPushProvider` always sends both), but never `notification_id`,
        // `level_up_version` or `final_level` — only the schema/route/icon
        // fields `NotificationArtworkPreview` checks, plus the `event_id` it
        // ignores. It must still get its bundled art, proving the level-up-only
        // stricter gate above does not also block this category.
        let content = UNMutableNotificationContent()
        content.title = "Chest is fading"
        content.body = "Level 5 drops to 4 by Friday. Any effort that earns Chest XP holds it."
        content.categoryIdentifier = WorkoutOutcomeCategoryIdentifier.decayWarning.rawValue
        content.userInfo = ["schema_version": 1, "event_id": phoneEventID(302), "route": "workout_outcome", "icon_token": "skill.chest"]
        let attachment = try notificationFixtureAttachment()
        var imageCalls = 0, completions = 0
        let delivery = LevelUpNotificationDelivery { preview in
            imageCalls += 1
            XCTAssertEqual(preview.subject, .skill(.chest))
            return attachment
        }
        var delivered: UNNotificationContent?
        delivery.receive(content) { result in completions += 1; delivered = result }
        delivery.expire()
        XCTAssertEqual(imageCalls, 1)
        XCTAssertEqual(completions, 1)
        XCTAssertEqual(delivered?.attachments.count, 1)
    }

    func testEveryKnownSubjectHasBundledThumbnailWithinBounds() throws {
        // Every skill, and the Fitness headline's own art.
        for subject in LevelUpSubject.allCases {
            let attachment = try XCTUnwrap(LevelUpNotificationThumbnail.make(subject: subject), subject.rawValue)
            let data = try Data(contentsOf: attachment.url)
            XCTAssertLessThanOrEqual(data.count, LevelUpNotificationThumbnail.maximumPNGBytes)
            let image = try XCTUnwrap(UIImage(data: data)?.cgImage)
            XCTAssertEqual(image.width, 256)
            XCTAssertEqual(image.height, 256)
        }
    }

    func testMissingBundledImageAndUnwritableDirectoryFallBack() throws {
        XCTAssertNil(try LevelUpNotificationThumbnail.make(subject: .skill(.chest), imageProvider: { _ in nil }))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("occupied".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let content = notificationPreviewContent()
        var completions = 0
        let delivery = LevelUpNotificationDelivery { preview in
            try LevelUpNotificationThumbnail.make(subject: preview.subject, directory: file)
        }
        delivery.receive(content) { result in completions += 1; XCTAssertEqual(result, content) }
        XCTAssertEqual(completions, 1)
    }
}

func notificationPreviewContent(iconToken: String = "skill.chest", eventID: String = phoneEventID(301),
                                finalLevel: Int = 30) -> UNMutableNotificationContent {
    let content = UNMutableNotificationContent()
    // A skill token or the Fitness headline's own token; anything else keeps
    // the plain fallback copy and a raw identity, as an unknown push would.
    let subject = (try? WorkoutOutcomeIconToken(rawValue: iconToken)).flatMap(LevelUpSubject.init(iconToken:))
    let skillName = subject?.rawValue ?? String(iconToken.dropFirst("skill.".count))
    let notice = subject.flatMap {
        try? LevelUpNotificationContent.make(eventID: eventID, subject: $0, finalLevel: finalLevel)
    }
    content.title = notice?.title ?? "Congratulations!"
    content.body = notice?.body ?? "Your Chest level is now 30."
    content.subtitle = "Bench Day"
    content.categoryIdentifier = WorkoutOutcomeCategoryIdentifier.levelUp.rawValue
    content.threadIdentifier = "stored-workouts"
    content.badge = 2
    content.userInfo = ["schema_version": 1, "event_id": eventID, "route": "workout_outcome", "icon_token": iconToken,
                        "level_up_version": 1, "notification_id": eventID + ".level." + skillName,
                        "final_level": finalLevel]
    return content
}

private func notificationFixtureAttachment() throws -> UNNotificationAttachment {
    let image = try XCTUnwrap(UIImage(named: "SkillChest"))
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent("fixture.png")
    try XCTUnwrap(image.pngData()).write(to: url)
    return try UNNotificationAttachment(identifier: "fixture", url: url)
}
