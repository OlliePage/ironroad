import Foundation

/// One notice in the `level_ups` list every iPhone level-up push carries: the
/// frozen facts and copy of one raised subject, sent verbatim.
public struct LevelUpNoticeListEntry: Codable, Sendable, Equatable {
    public let iconToken: String
    public let finalLevel: Int
    public let title: String
    public let body: String

    enum CodingKeys: String, CodingKey {
        case iconToken = "icon_token"
        case finalLevel = "final_level"
        case title, body
    }

    public init(_ notice: LevelUpNotificationPreview) {
        iconToken = notice.subject.iconToken.rawValue
        finalLevel = notice.finalLevel
        title = notice.title
        body = notice.body
    }
}

/// APNs keeps one undelivered notification per app per device, so a workout
/// that raises six skills and Power can reach a phone as the Power push alone.
/// Each push therefore lists every notice of its event, and whichever one
/// arrives lets the notification service extension post the others.
public enum LevelUpNoticeList {
    public static let userInfoKey = "level_ups"

    /// The event's other notices, in the order sent. An absent list (an older
    /// server) or a malformed entry yields nothing for that entry; it never
    /// invalidates the push that carried it.
    public static func siblings(
        of received: LevelUpNotificationPreview, userInfo: [AnyHashable: Any]
    ) -> [LevelUpNotificationPreview] {
        guard let entries = userInfo[userInfoKey] as? [Any] else { return [] }
        var seen: Set<LevelUpSubject> = [received.subject]
        return entries.prefix(LevelUpSubject.allCases.count).compactMap { entry in
            guard let entry = entry as? [String: Any],
                  let token = entry["icon_token"] as? String,
                  let level = entry["final_level"],
                  let title = entry["title"] as? String,
                  let body = entry["body"] as? String,
                  let icon = try? WorkoutOutcomeIconToken(rawValue: token),
                  let subject = LevelUpSubject(iconToken: icon) else { return nil }
            // The same strict rules as a push of its own, rather than a
            // second, looser reading of the same facts.
            let facts = metadata(eventID: received.eventID, subject: subject, finalLevel: level)
            guard let notice = LevelUpNotificationPreview.parse(userInfo: facts, title: title, body: body,
                      categoryIdentifier: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue),
                  seen.insert(subject).inserted else { return nil }
            return notice
        }
    }

    /// The user info this notice's own push would have carried, so a tap, the
    /// expanded view and the app's routing treat a posted sibling identically.
    public static func userInfo(for notice: LevelUpNotificationPreview) -> [AnyHashable: Any] {
        var info = metadata(eventID: notice.eventID, subject: notice.subject, finalLevel: notice.finalLevel)
        info["aps"] = [
            "alert": ["title": notice.title, "body": notice.body],
            "category": WorkoutOutcomeCategoryIdentifier.levelUp.rawValue
        ] as [String: Any]
        return info
    }

    private static func metadata(eventID: String, subject: LevelUpSubject, finalLevel: Any) -> [AnyHashable: Any] {
        ["schema_version": 1, "level_up_version": 1, "event_id": eventID,
         "route": WorkoutOutcomePresentationRouteToken.workoutOutcome.rawValue,
         "icon_token": subject.iconToken.rawValue,
         "notification_id": LevelUpNotificationContent.identifier(eventID: eventID, subject: subject),
         "final_level": finalLevel]
    }
}

/// Which notices this phone has already shown or scheduled. Every identity is
/// scheduled at most once, whichever of an event's pushes arrive, in whatever
/// order and however they overlap.
public struct LevelUpNoticeLedger: Sendable, Equatable {
    /// Long enough for the event's own pushes to arrive in the ordinary case,
    /// where the extension then cancels each scheduled copy unseen.
    public static let grace: TimeInterval = 10
    /// Keeps missing notices in the order they were sent.
    public static let spacing: TimeInterval = 1
    /// Pushes expire 24 hours after the workout; older entries are finished.
    public static let retention: TimeInterval = 48 * 60 * 60
    /// The server's quiet hours (`QuietHours`), which a notice posted by the
    /// phone must keep as well. A test holds the two together.
    public static let quietStartHour = 22
    public static let quietEndHour = 6

    public struct Scheduled: Sendable, Equatable {
        public let notice: LevelUpNotificationPreview
        public let presentAt: Date
    }

    public struct Plan: Sendable, Equatable {
        /// The phone already showed this notice from another push's list.
        public let alreadyPresented: Bool
        public let siblings: [Scheduled]
    }

    /// Notification identity to the moment it was, or will be, presented.
    public private(set) var presentations: [String: Date]

    public init(presentations: [String: Date] = [:]) { self.presentations = presentations }

    public mutating func receive(
        _ received: LevelUpNotificationPreview, siblings: [LevelUpNotificationPreview],
        at now: Date, timeZone: TimeZone
    ) -> Plan {
        presentations = presentations.filter { $0.value > now.addingTimeInterval(-Self.retention) }
        let alreadyPresented = presentations[received.notificationID].map { $0 <= now } ?? false
        presentations[received.notificationID] = now
        let start = Self.release(now.addingTimeInterval(Self.grace), timeZone: timeZone)
        var planned: [Scheduled] = []
        for notice in siblings where presentations[notice.notificationID] == nil {
            let presentAt = Self.release(
                start.addingTimeInterval(Double(planned.count) * Self.spacing), timeZone: timeZone)
            planned.append(.init(notice: notice, presentAt: presentAt))
        }
        return Plan(alreadyPresented: alreadyPresented, siblings: planned)
    }

    /// False once the notice's own push has arrived, or another has taken it.
    public func isMissing(_ planned: Scheduled) -> Bool {
        presentations[planned.notice.notificationID] == nil
    }

    /// Takes a planned notice for the push about to schedule it. False when it
    /// is no longer missing.
    public mutating func claim(_ planned: Scheduled) -> Bool {
        guard isMissing(planned) else { return false }
        presentations[planned.notice.notificationID] = planned.presentAt
        return true
    }

    /// Whether this copy is still the one that will show the notice.
    public func isExpecting(_ planned: Scheduled) -> Bool {
        presentations[planned.notice.notificationID] == planned.presentAt
    }

    /// Whether the notice's own push has arrived by `now`. Another copy of it
    /// would be due later than that.
    public func hasArrived(_ planned: Scheduled, by now: Date) -> Bool {
        guard let moment = presentations[planned.notice.notificationID] else { return false }
        return moment != planned.presentAt && moment <= now
    }

    /// The system refused the request, so a later push may try again.
    public mutating func forget(_ planned: Scheduled) {
        if isExpecting(planned) { presentations.removeValue(forKey: planned.notice.notificationID) }
    }

    /// `instant`, or the end of the quiet hours it falls in.
    static func release(_ instant: Date, timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: instant)
        guard hour >= quietStartHour || hour < quietEndHour else { return instant }
        return calendar.nextDate(after: instant, matching: DateComponents(hour: quietEndHour, minute: 0, second: 0),
                                 matchingPolicy: .nextTime) ?? instant
    }
}
