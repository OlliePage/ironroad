import Foundation
import IronroadCore
import UIKit
@preconcurrency import UserNotifications

final class LevelUpNotificationService: UNNotificationServiceExtension {
    private let delivery: LevelUpNotificationDelivery

    override init() {
        delivery = LevelUpNotificationDelivery(siblings: LevelUpSiblingPoster())
        super.init()
    }

    init(delivery: LevelUpNotificationDelivery) {
        self.delivery = delivery
        super.init()
    }

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        delivery.receive(request.content, completion: contentHandler)
    }

    override func serviceExtensionTimeWillExpire() { delivery.expire() }
}

/// Everything stored is either immutable or read and written under `lock`.
final class LevelUpNotificationDelivery: @unchecked Sendable {
    // `NotificationArtworkPreview`, not the stricter `LevelUpNotificationPreview`:
    // a level-up notice and an Atrophy warning (`nt-decay-warning-ux`, D2)
    // both carry bundled pixel art in their banner, but only a level-up
    // notice has the final-level fields the rich content extension needs —
    // that extension keeps using the stricter type separately.
    typealias AttachmentMaker = (NotificationArtworkPreview) throws -> UNNotificationAttachment?

    private struct Pending {
        let id: UUID
        var original: UNNotificationContent
        let completion: (UNNotificationContent) -> Void
    }

    private let lock = NSLock()
    private let attachmentMaker: AttachmentMaker
    private let siblings: LevelUpSiblingPoster?
    private var pending: Pending?

    init(siblings: LevelUpSiblingPoster? = nil,
         attachmentMaker: @escaping AttachmentMaker = { try LevelUpNotificationThumbnail.make(subject: $0.subject) }) {
        self.siblings = siblings
        self.attachmentMaker = attachmentMaker
    }

    func receive(_ content: UNNotificationContent, completion: @escaping (UNNotificationContent) -> Void) {
        let request = Pending(id: UUID(), original: content, completion: completion)
        let previous = lock.withLock {
            let previous = pending
            pending = request
            return previous
        }
        // Call outside the lock: the system handler may reenter or expire us.
        if let previous { previous.completion(previous.original) }
        guard lock.withLock({ pending?.id == request.id }) else { return }

        // `NotificationArtworkPreview.parse` alone is the shared, lighter
        // schema both categories carry — it does not check a level-up
        // notice's own identity/content fields (`event_id`, the
        // `notification_id` it must match, `final_level`'s range, or the
        // title/body plain-text bounds). Third review, nit: re-require the
        // stricter `LevelUpNotificationPreview.parse` for that category
        // specifically, so a malformed level-up notice is rejected before
        // ever reaching art, the same as before this extension started
        // reusing the lighter type. A decay-warning push has no such fields
        // to check and keeps using the lighter parse alone.
        var notice: LevelUpNotificationPreview?
        if content.categoryIdentifier == WorkoutOutcomeCategoryIdentifier.levelUp.rawValue {
            notice = LevelUpNotificationPreview.parse(
                userInfo: content.userInfo, title: content.title, body: content.body,
                categoryIdentifier: content.categoryIdentifier
            )
            guard notice != nil else {
                finish(request.id, content: content)
                return
            }
        }
        guard let preview = NotificationArtworkPreview.parse(
            userInfo: content.userInfo, categoryIdentifier: content.categoryIdentifier
        ) else {
            finish(request.id, content: content)
            return
        }

        let enriched = withArt(preview, content: content)
        guard let notice, let siblings else {
            finish(request.id, content: enriched)
            return
        }
        let plan = siblings.plan(for: notice, userInfo: content.userInfo)
        let shown = plan.alreadyPresented ? quietly(enriched) : enriched
        // Running out of time from here still shows the finished notice.
        lock.withLock { if pending?.id == request.id { pending?.original = shown } }
        // The system may suspend the extension as soon as the notice is handed
        // back, so the siblings must be scheduled first.
        let id = request.id
        siblings.post(plan.siblings, like: content, art: withArt) { [self] in finish(id, content: shown) }
    }

    private func withArt(_ preview: NotificationArtworkPreview, content: UNNotificationContent) -> UNNotificationContent {
        guard let attachment = try? attachmentMaker(preview),
              let enriched = content.mutableCopy() as? UNMutableNotificationContent else { return content }
        enriched.attachments = [attachment]
        return enriched
    }

    /// A push overtaken by its own posted copy replaces it in the list without
    /// a second banner.
    private func quietly(_ content: UNNotificationContent) -> UNNotificationContent {
        guard let quiet = content.mutableCopy() as? UNMutableNotificationContent else { return content }
        quiet.interruptionLevel = .passive
        return quiet
    }

    func expire() {
        let expired = lock.withLock {
            let expired = pending
            pending = nil
            return expired
        }
        if let expired { expired.completion(expired.original) }
    }

    private func finish(_ id: UUID, content: UNNotificationContent) {
        let completed = lock.withLock {
            guard pending?.id == id else { return nil as Pending? }
            let completed = pending
            pending = nil
            return completed
        }
        completed?.completion(content)
    }
}

/// The part of `UNUserNotificationCenter` the poster needs.
protocol LevelUpNoticeCenter {
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func getPendingNotificationRequests(completionHandler: @escaping @Sendable ([UNNotificationRequest]) -> Void)
    func add(_ request: UNNotificationRequest, withCompletionHandler completionHandler: (@Sendable ((any Error)?) -> Void)?)
}

extension UNUserNotificationCenter: LevelUpNoticeCenter {}

/// Schedules the notices of an event whose own pushes may never arrive. Each
/// uses the identity its push would have (`apns-collapse-id` becomes the
/// request identifier), so the system replaces one with the other.
final class LevelUpSiblingPoster: @unchecked Sendable {
    static let ledgerKey = "level-up-notice-ledger"
    /// The system can run several instances of the extension in one process.
    private static let lock = NSLock()

    private let center: any LevelUpNoticeCenter
    private let defaults: UserDefaults
    private let now: () -> Date
    private let timeZone: () -> TimeZone

    init(center: any LevelUpNoticeCenter = UNUserNotificationCenter.current(), defaults: UserDefaults = .standard,
         now: @escaping () -> Date = Date.init, timeZone: @escaping () -> TimeZone = { .current }) {
        self.center = center
        self.defaults = defaults
        self.now = now
        self.timeZone = timeZone
    }

    /// Records the arrival, and cancels the copy another push scheduled.
    func plan(for notice: LevelUpNotificationPreview, userInfo: [AnyHashable: Any]) -> LevelUpNoticeLedger.Plan {
        let siblings = LevelUpNoticeList.siblings(of: notice, userInfo: userInfo)
        let plan = updateLedger { $0.receive(notice, siblings: siblings, at: now(), timeZone: timeZone()) }
        center.removePendingNotificationRequests(withIdentifiers: [notice.notificationID])
        return plan
    }

    /// Schedules each planned notice that nothing else has shown or scheduled
    /// since. Calls `completion` once the system has settled every request and
    /// cancellation: it may suspend the extension straight after that.
    func post(_ planned: [LevelUpNoticeLedger.Scheduled], like received: UNNotificationContent,
              art: (NotificationArtworkPreview, UNNotificationContent) -> UNNotificationContent,
              completion: @escaping @Sendable () -> Void) {
        let group = DispatchGroup()
        for item in planned {
            // Drawing takes time, so the claim comes after it. Until then another
            // push may take the notice, and if this extension is ended, one will.
            // It takes memory too, so a notice already taken is not drawn.
            guard updateLedger({ $0.isMissing(item) }),
                  let request = autoreleasepool(invoking: { self.request(for: item, like: received, art: art) }),
                  updateLedger({ $0.claim(item) }) else { continue }
            group.enter()
            center.add(request) { [self] error in
                let hasArrived = updateLedger { ledger in
                    if error != nil { ledger.forget(item) }
                    return ledger.hasArrived(item, by: now())
                }
                // Its own push arrived before this copy was there to cancel.
                if error == nil, hasArrived {
                    center.removePendingNotificationRequests(withIdentifiers: [item.notice.notificationID])
                }
                group.leave()
            }
        }
        group.notify(queue: .global(qos: .userInitiated)) { [center] in
            // Cancelling does not report back, but a later question waits for it.
            center.getPendingNotificationRequests { _ in completion() }
        }
    }

    private func request(
        for item: LevelUpNoticeLedger.Scheduled, like received: UNNotificationContent,
        art: (NotificationArtworkPreview, UNNotificationContent) -> UNNotificationContent
    ) -> UNNotificationRequest? {
        guard let content = received.mutableCopy() as? UNMutableNotificationContent else { return nil }
        content.title = item.notice.title
        content.body = item.notice.body
        content.userInfo = LevelUpNoticeList.userInfo(for: item.notice)
        content.attachments = []
        let illustrated = NotificationArtworkPreview.parse(
            userInfo: content.userInfo, categoryIdentifier: content.categoryIdentifier
        ).map { art($0, content) } ?? content
        return UNNotificationRequest(identifier: item.notice.notificationID, content: illustrated,
            trigger: UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, item.presentAt.timeIntervalSince(now())), repeats: false))
    }

    private func updateLedger<Result>(_ change: (inout LevelUpNoticeLedger) -> Result) -> Result {
        Self.lock.withLock {
            var ledger = LevelUpNoticeLedger(
                presentations: defaults.dictionary(forKey: Self.ledgerKey) as? [String: Date] ?? [:])
            let result = change(&ledger)
            defaults.set(ledger.presentations, forKey: Self.ledgerKey)
            return result
        }
    }
}

enum LevelUpNotificationThumbnail {
    static let maximumPixelDimension = 256
    static let maximumPNGBytes = 256 * 1_024

    static func make(subject: LevelUpSubject, directory: URL = FileManager.default.temporaryDirectory,
                     imageProvider: (LevelUpSubject) -> UIImage? = { UIImage(named: $0.assetName) }) throws -> UNNotificationAttachment? {
        guard let image = imageProvider(subject), image.size.width.isFinite, image.size.height.isFinite,
              image.size.width > 0, image.size.height > 0 else { return nil }
        let side = CGFloat(maximumPixelDimension)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let data = renderer.pngData { context in
            context.cgContext.interpolationQuality = .none
            context.cgContext.setShouldAntialias(false)
            let scale = (side - 24) / max(image.size.width, image.size.height)
            let size = CGSize(width: (image.size.width * scale).rounded(.down),
                              height: (image.size.height * scale).rounded(.down))
            image.draw(in: CGRect(x: ((side - size.width) / 2).rounded(.down),
                                  y: ((side - size.height) / 2).rounded(.down),
                                  width: size.width, height: size.height))
        }
        guard data.count <= maximumPNGBytes else { return nil }
        let ownedDirectory = directory.appendingPathComponent("level-up-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: ownedDirectory, withIntermediateDirectories: true)
        let url = ownedDirectory.appendingPathComponent("skill.png")
        do {
            try data.write(to: url, options: .atomic)
            // Retain the successful local file for the notification system to consume.
            return try UNNotificationAttachment(identifier: "ironroad-skill", url: url,
                options: [UNNotificationAttachmentOptionsTypeHintKey: "public.png",
                          UNNotificationAttachmentOptionsThumbnailHiddenKey: false])
        } catch {
            try? FileManager.default.removeItem(at: ownedDirectory)
            throw error
        }
    }
}
