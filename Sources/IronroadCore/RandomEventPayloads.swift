import Foundation

/// Durable visitor state shared by the phone and the authenticated event API.
public struct RandomEventPayload: Codable, Equatable, Sendable, Identifiable {
    public let id: Int64
    public let visitorID: RandomEventVisitorID
    public let templateID: RandomEventTemplateID
    public let params: RandomEventParameters
    public let conditionText: String
    public let pitch: RandomEventPitch
    public let targetLevel: Int
    public let lampGrade: RandomEventLampGrade
    public let cosmeticAlreadyOwned: Bool
    public let arrivedAt: Date
    public let departsAt: Date?
    public let completedAt: Date?
    public let reward: [SessionDropItemPayload]
    public let rewardWorkoutID: String?
    /// Best qualifying attempt in the template's units, judged by the server.
    /// Missing on old servers and before a traced attempt has been recorded.
    public let progress: Int?
    /// When the player saw this visit's reward, or its farewell, on any device.
    /// Missing on old servers and until then.
    public let seenAt: Date?

    public init(id: Int64, visitorID: RandomEventVisitorID, templateID: RandomEventTemplateID,
                params: RandomEventParameters, conditionText: String, pitch: RandomEventPitch,
                targetLevel: Int, lampGrade: RandomEventLampGrade, cosmeticAlreadyOwned: Bool,
                arrivedAt: Date, departsAt: Date?, completedAt: Date?,
                reward: [SessionDropItemPayload], rewardWorkoutID: String?, progress: Int? = nil,
                seenAt: Date? = nil) {
        self.id = id
        self.visitorID = visitorID
        self.templateID = templateID
        self.params = params
        self.conditionText = conditionText
        self.pitch = pitch
        self.targetLevel = targetLevel
        self.lampGrade = lampGrade
        self.cosmeticAlreadyOwned = cosmeticAlreadyOwned
        self.arrivedAt = arrivedAt
        self.departsAt = departsAt
        self.completedAt = completedAt
        self.reward = reward
        self.rewardWorkoutID = rewardWorkoutID
        self.progress = progress
        self.seenAt = seenAt
    }

    /// True once `now` has reached `departsAt` with no completion — the same
    /// rule `RandomEventRecord.hasDeparted(at:)` states for the model this
    /// payload is read from; kept here too so a reader of the wire payload
    /// (the store's `events(at:for:)`, building the `departed` bucket) need
    /// not re-derive it inline. Never true for a `departsAt` of `nil`.
    public func hasDeparted(at now: Date) -> Bool {
        guard completedAt == nil, let departsAt else { return false }
        return now >= departsAt
    }
}

public struct RandomEventsPayload: Codable, Equatable, Sendable {
    public let enabled: Bool
    /// Independent from the Roadwarden Health capability and its flag.
    public let liftingEnabled: Bool
    public let active: RandomEventPayload?
    public let completed: [RandomEventPayload]
    /// Visits that reached their departure window with no completion (Ollie,
    /// 2026-09-24), filtered by `SQLiteRandomEventStore.events` to the same
    /// path/flag visibility `active` already applies — a visit hidden behind
    /// a switched-off capability never surfaces later as a farewell either.
    /// Departure stays otherwise silent — no failure notice, no streak — but
    /// it is no longer invisible: a departed visit is exposed here so the
    /// notice board can show the visitor's farewell line
    /// (`RandomEventVisitors.visitor(for:).farewellLine`, looked up by
    /// `visitorID`, the same way an arrival's content is). This bucket is
    /// listed on *every* `GET /events` for as long as the visit stays
    /// departed-and-unfinished; `seenAt` on each says whether its farewell has
    /// been said on any of the player's devices (`POST /events/{id}/seen`), so
    /// that no other says it again. Defaults to `[]` on the memberwise
    /// init AND when decoding a document written before this field existed
    /// (the phone's on-disk cache and any pre-upgrade server row), via the
    /// custom `init(from:)` below — a missing key must not throw, or every
    /// existing cached document fails to load.
    public let departed: [RandomEventPayload]
    public let serverNow: Date?
    public init(
        enabled: Bool, active: RandomEventPayload?, completed: [RandomEventPayload],
        departed: [RandomEventPayload] = [], serverNow: Date? = nil, liftingEnabled: Bool = false
    ) {
        self.serverNow = serverNow
        self.enabled = enabled
        self.liftingEnabled = liftingEnabled
        self.active = active
        self.completed = completed
        self.departed = departed
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, active, completed, departed, serverNow, liftingEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        liftingEnabled = try c.decodeIfPresent(Bool.self, forKey: .liftingEnabled) ?? false
        active = try c.decodeIfPresent(RandomEventPayload.self, forKey: .active)
        completed = try c.decode([RandomEventPayload].self, forKey: .completed)
        departed = try c.decodeIfPresent([RandomEventPayload].self, forKey: .departed) ?? []
        serverNow = try c.decodeIfPresent(Date.self, forKey: .serverNow)
    }
}

/// The arrival notification: the visitor's name over its arrival line. A lock
/// screen is an instruction-tier surface, so it carries only those two lines,
/// which are already scanned at that tier; the challenge is quest-tier copy
/// and waits on the board.
public enum RandomEventArrivalContentV1 {
    public static let actionTitle = "View visitor"

    public static func make(visitorID: RandomEventVisitorID) throws -> WorkoutOutcomePresentationPayload {
        let visitor = RandomEventVisitors.visitor(for: visitorID)
        return try WorkoutOutcomePresentationPayload(contentVersion: 1, category: .visitorArrival,
            categoryIdentifier: .visitorArrival, title: visitor.name, body: visitor.arrivalLine,
            iconToken: .adventureLog, actionIdentifier: .viewVisitor, actionTitle: actionTitle,
            route: .workoutOutcome).validated()
    }
}

public struct RandomEventCapabilityRequest: Codable, Equatable, Sendable {
    public let roadwardenHealth: Bool
    public init(roadwardenHealth: Bool) { self.roadwardenHealth = roadwardenHealth }
}

/// Tells the server what this device has shown the player, so that no other
/// device shows it again.
public struct RandomEventSeenRequest: Codable, Equatable, Sendable {
    /// True for the reward, false for the farewell of a visit that left unfinished.
    public let rewarded: Bool
    public init(rewarded: Bool) { self.rewarded = rewarded }
}

/// `seenAt` is when it was first seen, or nil when the visit has nothing of
/// that kind to show, so nothing was marked.
public struct RandomEventSeenReceipt: Codable, Equatable, Sendable {
    public let eventID: Int64
    public let seenAt: Date?
    public init(eventID: Int64, seenAt: Date?) {
        self.eventID = eventID
        self.seenAt = seenAt
    }
}

/// A finished on-device judgement, never raw distance, heart rate or Health samples.
/// The award ID and occurrence timestamps bind it to an already recorded award.
public struct RandomEventCompletionRequest: Codable, Equatable, Sendable {
    public let awardID: String
    public let startedAt: Date
    public let endedAt: Date
    public let formulaVersion: Int
    public let satisfied: Bool
    public init(awardID: String, startedAt: Date, endedAt: Date, formulaVersion: Int = 1, satisfied: Bool = true) {
        self.awardID = awardID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.formulaVersion = formulaVersion
        self.satisfied = satisfied
    }
}

/// Acceptance means the inventory grant already committed, including on retry.
public struct RandomEventCompletionReceipt: Codable, Equatable, Sendable {
    public let eventID: Int64
    public let duplicate: Bool
    public let rewardWorkoutID: String
    public let rewardTransactionID: String
    public init(eventID: Int64, duplicate: Bool, rewardWorkoutID: String) {
        self.eventID = eventID
        self.duplicate = duplicate
        self.rewardWorkoutID = rewardWorkoutID
        self.rewardTransactionID = "event:\(eventID):reward"
    }
}
