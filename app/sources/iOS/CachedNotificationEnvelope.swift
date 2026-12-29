import Foundation
import IronroadCore

/// The only notification data retained before the canonical event is fetched.
///
/// This is deliberately process memory, not a ledger. Alert text and a strictly
/// validated preview icon can explain a failed fetch. They never supply canonical
/// XP, current levels, rewards, or seen state.
struct CachedNotificationEnvelope: Identifiable, Sendable, Equatable {
    static let maximumTitleBytes = 128
    static let maximumBodyBytes = 512

    let id: String
    let title: String
    let body: String
    let receivedAt: Date
    let levelUpPreview: LevelUpNotificationPreview?

    init(eventID: String, title: String, body: String, receivedAt: Date) {
        self.init(eventID: eventID, title: title, body: body, receivedAt: receivedAt, levelUpPreview: nil)
    }

    fileprivate init(
        eventID: String, title: String, body: String, receivedAt: Date,
        levelUpPreview: LevelUpNotificationPreview?
    ) {
        id = eventID
        self.title = Self.bounded(title, bytes: Self.maximumTitleBytes)
        self.body = Self.bounded(body, bytes: Self.maximumBodyBytes)
        self.receivedAt = receivedAt
        self.levelUpPreview = levelUpPreview
    }

    private static func bounded(_ value: String, bytes: Int) -> String {
        var result = ""
        for character in value {
            let candidate = result + String(character)
            guard candidate.utf8.count <= bytes else { break }
            result = candidate
        }
        return result
    }
}

struct PhoneNotificationMetadata: Sendable, Equatable {
    static let schemaVersion = 1

    let eventID: String?
    let hasValidWorkoutOutcomeRoute: Bool

    static func parse(_ userInfo: [AnyHashable: Any]) -> Self {
        let eventID = userInfo["event_id"] as? String
        let schema = userInfo["schema_version"] as? Int
        let route = userInfo["route"] as? String
        let validID = eventID.flatMap {
            WorkoutOutcomeIdentifiers.isValidEventID($0) ? $0 : nil
        }
        return Self(
            eventID: validID,
            hasValidWorkoutOutcomeRoute: schema == schemaVersion
                && route == WorkoutOutcomePresentationRouteToken.workoutOutcome.rawValue
                && validID != nil
        )
    }

    static func alertEnvelope(
        from userInfo: [AnyHashable: Any],
        receivedAt: Date
    ) -> CachedNotificationEnvelope? {
        let metadata = parse(userInfo)
        guard let eventID = metadata.eventID,
              let aps = userInfo["aps"] as? [String: Any],
              let alert = aps["alert"] else { return nil }

        let title: String
        let body: String
        if let text = alert as? String {
            title = ""
            body = text
        } else if let fields = alert as? [String: Any] {
            title = fields["title"] as? String ?? ""
            body = fields["body"] as? String ?? ""
        } else {
            return nil
        }
        guard !title.isEmpty || !body.isEmpty else { return nil }
        return CachedNotificationEnvelope(
            eventID: eventID,
            title: title,
            body: body,
            receivedAt: receivedAt,
            levelUpPreview: LevelUpNotificationPreview.parse(
                userInfo: userInfo, title: title, body: body,
                categoryIdentifier: aps["category"] as? String ?? ""
            )
        )
    }
}

@MainActor
final class CachedNotificationEnvelopeStore {
    static let capacity = 20
    static let lifetime: TimeInterval = 24 * 60 * 60

    private var entries: [String: CachedNotificationEnvelope] = [:]
    private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    var count: Int {
        removeExpired()
        return entries.count
    }

    func capture(_ envelope: CachedNotificationEnvelope) {
        removeExpired()
        entries[envelope.id] = envelope
        while entries.count > Self.capacity,
              let oldest = entries.values.min(by: {
                  if $0.receivedAt == $1.receivedAt { return $0.id < $1.id }
                  return $0.receivedAt < $1.receivedAt
              }) {
            entries.removeValue(forKey: oldest.id)
        }
    }

    func envelope(for eventID: String) -> CachedNotificationEnvelope? {
        removeExpired()
        return entries[eventID]
    }

    func removeAll() { entries.removeAll() }

    func discard(eventID: String) {
        entries.removeValue(forKey: eventID)
    }

    private func removeExpired() {
        let cutoff = now().addingTimeInterval(-Self.lifetime)
        entries = entries.filter { $0.value.receivedAt >= cutoff }
    }
}
