import Foundation
import IronroadCore
import UIKit
@preconcurrency import UserNotifications

final class LevelUpNotificationService: UNNotificationServiceExtension {
    private let delivery: LevelUpNotificationDelivery

    override init() {
        delivery = LevelUpNotificationDelivery()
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

final class LevelUpNotificationDelivery {
    // `NotificationArtworkPreview`, not the stricter `LevelUpNotificationPreview`:
    // a level-up notice and an Atrophy warning (`nt-decay-warning-ux`, D2)
    // both carry bundled pixel art in their banner, but only a level-up
    // notice has the final-level fields the rich content extension needs —
    // that extension keeps using the stricter type separately.
    typealias AttachmentMaker = (NotificationArtworkPreview) throws -> UNNotificationAttachment?

    private struct Pending {
        let id: UUID
        let original: UNNotificationContent
        let completion: (UNNotificationContent) -> Void
    }

    private let lock = NSLock()
    private let attachmentMaker: AttachmentMaker
    private var pending: Pending?

    init(attachmentMaker: @escaping AttachmentMaker = { try LevelUpNotificationThumbnail.make(subject: $0.subject) }) {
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
        if content.categoryIdentifier == WorkoutOutcomeCategoryIdentifier.levelUp.rawValue {
            guard LevelUpNotificationPreview.parse(
                userInfo: content.userInfo, title: content.title, body: content.body,
                categoryIdentifier: content.categoryIdentifier
            ) != nil else {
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

        do {
            guard let attachment = try attachmentMaker(preview),
                  let enriched = content.mutableCopy() as? UNMutableNotificationContent else {
                finish(request.id, content: content)
                return
            }
            enriched.attachments = [attachment]
            finish(request.id, content: enriched)
        } catch {
            finish(request.id, content: content)
        }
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
