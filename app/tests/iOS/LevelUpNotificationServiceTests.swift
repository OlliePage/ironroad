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
        content.title = "Chest is in atrophy"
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

    func testASingleSurvivingPushSchedulesEveryOtherNoticeBeforeItIsShown() throws {
        let fixture = try SiblingFixture()
        let result = try fixture.deliver(.fitness)
        XCTAssertEqual(result.body, "Your Power level is now 51.")
        XCTAssertEqual(result.interruptionLevel, .active)
        XCTAssertEqual(result.attachments.count, 1)
        XCTAssertEqual(fixture.center.pending.map(\.identifier),
                       fixture.notices.dropLast().map(\.notificationID))
        for (request, notice) in zip(fixture.center.pending, fixture.notices) {
            XCTAssertEqual(request.content.title, notice.title)
            XCTAssertEqual(request.content.body, notice.body)
            XCTAssertEqual(request.content.threadIdentifier, result.threadIdentifier)
            XCTAssertEqual(request.content.attachments.count, 1)
            XCTAssertEqual(LevelUpNotificationPreview.parse(userInfo: request.content.userInfo,
                title: request.content.title, body: request.content.body,
                categoryIdentifier: request.content.categoryIdentifier), notice)
            let envelope = try XCTUnwrap(PhoneNotificationMetadata.alertEnvelope(
                from: request.content.userInfo, receivedAt: fixture.now))
            XCTAssertEqual(envelope.levelUpPreview, notice)
        }
        XCTAssertEqual(fixture.center.pending.compactMap {
            ($0.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval
        }, [10, 11, 12])
    }

    func testWhenEveryPushArrivesNoScheduledCopyIsLeft() throws {
        for order in [[0, 1, 2, 3], [3, 2, 1, 0], [2, 0, 3, 1]] {
            let fixture = try SiblingFixture()
            for index in order {
                XCTAssertEqual(try fixture.deliver(fixture.notices[index].subject).interruptionLevel, .active)
            }
            XCTAssertTrue(fixture.center.pending.isEmpty)
            XCTAssertEqual(fixture.center.addedCount, 3, "Each copy is scheduled once, by the first push")
        }
    }

    func testAPushOvertakenByItsPostedCopyReplacesItWithoutASecondBanner() throws {
        let fixture = try SiblingFixture()
        _ = try fixture.deliver(.fitness)
        fixture.now.addTimeInterval(60)
        fixture.center.pending.removeAll()
        XCTAssertEqual(try fixture.deliver(.skill(.chest)).interruptionLevel, .passive)
        XCTAssertTrue(fixture.center.pending.isEmpty)
    }

    func testARefusedRequestStillShowsThePushAndIsRetriedByTheNext() throws {
        let fixture = try SiblingFixture()
        fixture.center.error = CocoaError(.featureUnsupported)
        XCTAssertEqual(try fixture.deliver(.fitness).body, "Your Power level is now 51.")
        fixture.center.error = nil
        _ = try fixture.deliver(.skill(.chest))
        XCTAssertEqual(fixture.center.pending.map(\.identifier),
                       fixture.notices[1...2].map(\.notificationID))
    }

    func testExpiryWhileSchedulingShowsTheIllustratedPushOnce() throws {
        let fixture = try SiblingFixture()
        fixture.center.holdsCompletions = true
        let delivery = fixture.makeDelivery()
        var results: [UNNotificationContent] = []
        delivery.receive(try fixture.content(.fitness)) { results.append($0) }
        XCTAssertTrue(results.isEmpty)
        delivery.expire()
        delivery.expire()
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.attachments.count, 1)
        fixture.center.held.forEach { $0(nil) }
        Thread.sleep(forTimeInterval: 0.2)
        XCTAssertEqual(results.count, 1, "Late scheduling must not show the push again")
    }

    /// The system handles a workout's pushes side by side, so one can arrive at
    /// any point while another is still scheduling the rest.
    func testAPushThatArrivesWhileAnotherIsSchedulingAlertsOnce() throws {
        for interrupted in [LevelUpSubject.skill(.chest), .skill(.back), .skill(.biceps)] {
            for whileDrawing in [true, false] {
                let fixture = try SiblingFixture()
                var arrived = false, arrival: UNNotificationContent?
                func arrive(at subject: LevelUpSubject) {
                    guard subject == interrupted, !arrived else { return }
                    arrived = true
                    arrival = try? fixture.deliver(.skill(.back))
                }
                if !whileDrawing { fixture.center.onAdd = { arrive(at: $0) } }
                _ = try fixture.deliver(.fitness, drawing: { if whileDrawing { arrive(at: $0) } })
                let moment = "\(whileDrawing ? "drawing" : "scheduling") \(interrupted.rawValue)"
                XCTAssertEqual(arrival?.interruptionLevel, .active, moment)
                XCTAssertEqual(Set(fixture.center.pending.map(\.identifier)),
                               Set([fixture.notices[0], fixture.notices[2]].map(\.notificationID)), moment)
            }
        }
    }

    /// The system can end an extension while it is still drawing. A copy it had
    /// not handed over yet is left to the workout's next push.
    func testACopyThatWasNeverHandedOverIsLeftToTheNextPush() throws {
        let fixture = try SiblingFixture()
        let drawing = DispatchSemaphore(value: 0), resume = DispatchSemaphore(value: 0)
        let finished = XCTestExpectation(description: "the push that stopped")
        nonisolated(unsafe) let stopped = fixture.makeDelivery { subject in
            guard subject == .skill(.chest) else { return }
            drawing.signal()
            resume.wait()
        }
        nonisolated(unsafe) let push = try fixture.content(.fitness)
        Thread.detachNewThread { stopped.receive(push) { _ in finished.fulfill() } }
        XCTAssertEqual(drawing.wait(timeout: .now() + 10), .success)
        _ = try fixture.deliver(.skill(.back))
        let missing = [fixture.notices[0], fixture.notices[2]].map(\.notificationID)
        XCTAssertEqual(fixture.center.pending.map(\.identifier), missing)
        // Had it only been slow, it finds both copies taken and adds nothing.
        resume.signal()
        XCTAssertEqual(XCTWaiter().wait(for: [finished], timeout: 10), .completed)
        XCTAssertEqual(fixture.center.pending.map(\.identifier), missing)
        XCTAssertEqual(fixture.center.addedCount, 2)
    }

    /// A first workout raises many skills, its pushes land together, and an
    /// extension has little memory to draw in.
    func testAPushDrawsNoPictureOfANoticeTakenMeanwhile() throws {
        let fixture = try SiblingFixture()
        var drawn: [LevelUpSubject] = []
        _ = try fixture.deliver(.fitness, drawing: { subject in
            drawn.append(subject)
            // Back's push arrives, and takes Chest and Biceps.
            if subject == .skill(.chest) { _ = try? fixture.deliver(.skill(.back)) }
        })
        XCTAssertEqual(drawn, [.fitness, .skill(.chest)])
        XCTAssertEqual(fixture.center.pending.map(\.identifier), [fixture.notices[0], fixture.notices[2]].map(\.notificationID))
    }

    func testARefusedCopyOfAPushThatArrivedMeanwhileIsNotTriedAgain() throws {
        let fixture = try SiblingFixture()
        fixture.center.error = CocoaError(.featureUnsupported)
        var arrived = false
        fixture.center.onAdd = { subject in
            guard subject == .skill(.back), !arrived else { return }
            arrived = true
            _ = try? fixture.deliver(.skill(.back))
        }
        _ = try fixture.deliver(.fitness)
        XCTAssertTrue(arrived)
        fixture.center.error = nil
        _ = try fixture.deliver(.skill(.chest))
        XCTAssertEqual(fixture.center.pending.map(\.identifier), [fixture.notices[2].notificationID])
    }

    /// Cancelling is asynchronous, and the system may suspend the extension as
    /// soon as the push is handed back.
    func testThePushIsHandedBackOnlyOnceItsCopyIsGone() throws {
        let fixture = try SiblingFixture()
        _ = try fixture.deliver(.fitness)
        let asked = XCTestExpectation(description: "asked for what is still pending")
        let shown = XCTestExpectation(description: "shown")
        var answer: (() -> Void)?, isShown = false
        fixture.center.onRead = { answer = $0; asked.fulfill() }
        let delivery = fixture.makeDelivery()
        delivery.receive(try fixture.content(.skill(.chest))) { _ in isShown = true; shown.fulfill() }
        XCTAssertEqual(XCTWaiter().wait(for: [asked], timeout: 5), .completed)
        XCTAssertFalse(isShown)
        answer?()
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 5), .completed)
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

private final class FakeNoticeCenter: LevelUpNoticeCenter {
    var pending: [UNNotificationRequest] = []
    var addedCount = 0
    var error: (any Error)?
    var holdsCompletions = false
    private(set) var held: [@Sendable ((any Error)?) -> Void] = []
    /// Runs as the system takes a request, before it is in the list.
    var onAdd: (LevelUpSubject) -> Void = { _ in }
    /// Runs when the list is asked for; the closure it is given answers.
    var onRead: (@escaping () -> Void) -> Void = { $0() }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        pending.removeAll { identifiers.contains($0.identifier) }
    }

    func getPendingNotificationRequests(completionHandler: @escaping @Sendable ([UNNotificationRequest]) -> Void) {
        onRead { [self] in completionHandler(pending) }
    }

    func add(_ request: UNNotificationRequest, withCompletionHandler completionHandler: (@Sendable ((any Error)?) -> Void)?) {
        if let subject = NotificationArtworkPreview.parse(userInfo: request.content.userInfo,
            categoryIdentifier: request.content.categoryIdentifier)?.subject { onAdd(subject) }
        if error == nil {
            pending.removeAll { $0.identifier == request.identifier }
            pending.append(request)
            addedCount += 1
        }
        guard let completionHandler else { return }
        if holdsCompletions { held.append(completionHandler) } else { completionHandler(error) }
    }
}

/// One workout that raised three skills and Power, on one phone. Each push is
/// handled by a new extension instance, as the system does.
private final class SiblingFixture {
    let notices: [LevelUpNotificationPreview]
    let center = FakeNoticeCenter()
    /// 18 October 2026, 18:58 in London, with a real clock's fraction of a second.
    var now = Date(timeIntervalSince1970: 1_792_346_280.123_456_7)
    private let suite = "level-up-siblings-" + UUID().uuidString
    private let defaults: UserDefaults

    init() throws {
        notices = try [.skill(.chest), .skill(.back), .skill(.biceps), .fitness].map {
            try LevelUpNotificationContent.make(eventID: phoneEventID(401), subject: $0, finalLevel: 51)
        }
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    deinit { defaults.removePersistentDomain(forName: suite) }

    /// `drawing` runs as each picture is about to be drawn.
    func makeDelivery(drawing: @escaping (LevelUpSubject) -> Void = { _ in }) -> LevelUpNotificationDelivery {
        LevelUpNotificationDelivery(siblings: LevelUpSiblingPoster(center: center, defaults: defaults,
            now: { [unowned self] in now }, timeZone: { TimeZone(identifier: "Europe/London")! })) { preview in
            drawing(preview.subject)
            return try LevelUpNotificationThumbnail.make(subject: preview.subject)
        }
    }

    func content(_ subject: LevelUpSubject) throws -> UNNotificationContent {
        let content = notificationPreviewContent(iconToken: subject.iconToken.rawValue, eventID: phoneEventID(401),
                                                 finalLevel: 51)
        content.userInfo["level_ups"] = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(notices.map(LevelUpNoticeListEntry.init)))
        return content
    }

    func deliver(_ subject: LevelUpSubject,
                 drawing: @escaping (LevelUpSubject) -> Void = { _ in }) throws -> UNNotificationContent {
        let shown = XCTestExpectation(description: "shown")
        let delivery = makeDelivery(drawing: drawing)
        var result: UNNotificationContent?
        delivery.receive(try content(subject)) { result = $0; shown.fulfill() }
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 10), .completed)
        return try XCTUnwrap(result)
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
