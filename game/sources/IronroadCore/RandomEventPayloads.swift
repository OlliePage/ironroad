import Foundation

/// Durable visitor state shared by the phone and the authenticated event API.
public struct RandomEventPayload: Codable, Equatable, Sendable, Identifiable {
    public let id: Int64
    public let rook: RookVisit?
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
                seenAt: Date? = nil, rook: RookVisit? = nil) {
        self.rook = rook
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

    /// The same visit with the player's best attempt filled in.
    public func reaching(_ progress: Int?) -> RandomEventPayload {
        RandomEventPayload(id: id, visitorID: visitorID, templateID: templateID, params: params, conditionText: conditionText,
            pitch: pitch, targetLevel: targetLevel, lampGrade: lampGrade, cosmeticAlreadyOwned: cosmeticAlreadyOwned,
            arrivedAt: arrivedAt, departsAt: departsAt, completedAt: completedAt, reward: reward,
            rewardWorkoutID: rewardWorkoutID, progress: progress, seenAt: seenAt, rook: rook)
    }
}

/// A visit that is over: what was asked, what was done, and whether that was
/// enough. One that was not met is kept, and shown, as failed
/// (29 December 2026).
public struct RandomEventPastVisit: Codable, Equatable, Sendable, Identifiable {
    public let id: Int64
    public let rook: RookVisit?
    public let visitorID: RandomEventVisitorID
    public let isMet: Bool
    public let templateID: RandomEventTemplateID
    public let params: RandomEventParameters
    public let conditionText: String
    /// The best single attempt inside the visit, in the target's own unit. Zero
    /// when nothing was done. Nil when something was and nobody can tell how
    /// much, because it was recorded without its distance or its length.
    public let reached: Int?
    /// For a paced distance that was covered: the quickest time for it, in
    /// whole minutes, against `params.limitMinutes`.
    public let reachedMinutes: Int?
    /// The lamp that was at stake.
    public let lampGrade: RandomEventLampGrade
    public let arrivedAt: Date
    /// When it was met, or when the visitor left.
    public let endedAt: Date

    /// Nil while the visitor is still here.
    public init?(_ visit: RandomEventPayload, reachedMinutes: Int? = nil, at now: Date) {
        guard let endedAt = visit.completedAt ?? (visit.hasDeparted(at: now) ? visit.departsAt : nil) else { return nil }
        rook = visit.rook
        id = visit.id
        visitorID = visit.visitorID
        isMet = visit.completedAt != nil
        templateID = visit.templateID
        params = visit.params
        conditionText = visit.conditionText
        reached = visit.progress
        self.reachedMinutes = reachedMinutes
        lampGrade = visit.lampGrade
        arrivedAt = visit.arrivedAt
        self.endedAt = endedAt
    }
}

/// How often one visitor's challenge was met, and how often it was not.
public struct RandomEventVisitorRecord: Codable, Equatable, Sendable, Identifiable {
    public let visitorID: RandomEventVisitorID
    public let met: Int
    public let failed: Int
    /// Every visit that is over, the newest first.
    public let visits: [RandomEventPastVisit]
    public var id: RandomEventVisitorID { visitorID }

    public init(visitorID: RandomEventVisitorID, visits: [RandomEventPastVisit]) {
        self.visitorID = visitorID
        self.visits = visits
        met = visits.filter(\.isMet).count
        failed = visits.count - met
    }

    /// One record for each visitor among these visits, in the order they come in.
    public static func all(in visits: [RandomEventPastVisit]) -> [RandomEventVisitorRecord] {
        var order: [RandomEventVisitorID] = []
        for visit in visits where !order.contains(visit.visitorID) { order.append(visit.visitorID) }
        return order.map { visitorID in
            RandomEventVisitorRecord(visitorID: visitorID, visits: visits.filter { $0.visitorID == visitorID })
        }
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
    /// It is a challenge failed: `progress` says how far the player got, for
    /// the goodbye to say beside the visitor's farewell line
    /// (`RandomEventVisitors.visitor(for:).farewellLine`, looked up by
    /// `visitorID`, the same way an arrival's content is), and the visit stays
    /// in `records` for good. This bucket is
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
    /// Which of `RandomEventVisitors.healthMinutes` this server has switched
    /// on, by raw visitor ID, and whether this account's phone has said it can
    /// judge each. Nil, and left out of the reply, while they are switched off
    /// and on every older server: a phone names no visitor to a server that has
    /// not named it first, because an older server refuses the whole request.
    public let healthVisitors: [String: Bool]?
    /// The tally: every visitor who has come and gone, the latest first, with
    /// what they asked and what was done. Visitors who are switched off are
    /// left out, as their visits are. Nil on older servers.
    public let records: [RandomEventVisitorRecord]?
    public var smithWager: SmithWager?
    /// Missing on older servers. False asks a capable phone to opt in.
    public let smithEnabled: Bool?
    /// Omitted by earlier servers and for devices that cannot decode a rival.
    public let rookEnabled: Bool?
    public let plumKnot: PlumKnotState?
    /// One current appearance per board. A visit's stored scorecard and the
    /// history of earlier meetings must never acquire today's equipment.
    public let rivalBody: OwnBody?
    public init(
        enabled: Bool, active: RandomEventPayload?, completed: [RandomEventPayload],
        departed: [RandomEventPayload] = [], serverNow: Date? = nil, liftingEnabled: Bool = false,
        healthVisitors: [RandomEventVisitorID: Bool]? = nil, records: [RandomEventVisitorRecord]? = nil,
        smithWager: SmithWager? = nil, smithEnabled: Bool? = nil, rookEnabled: Bool? = nil, plumKnot: PlumKnotState? = nil,
        rivalBody: OwnBody? = nil
    ) {
        self.records = records
        self.smithWager = smithWager
        self.smithEnabled = smithEnabled
        self.rookEnabled = rookEnabled
        self.plumKnot = plumKnot
        self.rivalBody = rivalBody
        self.serverNow = serverNow
        self.healthVisitors = healthVisitors.map { Dictionary(uniqueKeysWithValues: $0.map { ($0.key.rawValue, $0.value) }) }
        self.enabled = enabled
        self.liftingEnabled = liftingEnabled
        self.active = active
        self.completed = completed
        self.departed = departed
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, active, completed, departed, serverNow, liftingEnabled, healthVisitors, records, smithWager, smithEnabled, rookEnabled, plumKnot
        case rivalBody
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        liftingEnabled = try c.decodeIfPresent(Bool.self, forKey: .liftingEnabled) ?? false
        active = try c.decodeIfPresent(RandomEventPayload.self, forKey: .active)
        completed = try c.decode([RandomEventPayload].self, forKey: .completed)
        departed = try c.decodeIfPresent([RandomEventPayload].self, forKey: .departed) ?? []
        serverNow = try c.decodeIfPresent(Date.self, forKey: .serverNow)
        healthVisitors = try c.decodeIfPresent([String: Bool].self, forKey: .healthVisitors)
        smithWager = try c.decodeIfPresent(SmithWager.self, forKey: .smithWager)
        plumKnot = try c.decodeIfPresent(PlumKnotState.self, forKey: .plumKnot)
        rivalBody = try c.decodeIfPresent(OwnBody.self, forKey: .rivalBody)
        rookEnabled = try c.decodeIfPresent(Bool.self, forKey: .rookEnabled)
        smithEnabled = try c.decodeIfPresent(Bool.self, forKey: .smithEnabled)
        records = try c.decodeIfPresent([RandomEventVisitorRecord].self, forKey: .records)
    }

    /// An account may have a current phone and an older Watch. Keep unknown
    /// visitor and template IDs out of every collection on older readers.
    public func forClient(rookVisits: Bool) -> Self {
        guard !rookVisits else { return self }
        return Self(enabled: enabled, active: active?.visitorID == .rook ? nil : active,
                    completed: completed.filter { $0.visitorID != .rook },
                    departed: departed.filter { $0.visitorID != .rook }, serverNow: serverNow,
                    liftingEnabled: liftingEnabled, healthVisitors: healthVisitors.map { flags in
                        Dictionary(uniqueKeysWithValues: RandomEventVisitors.healthMinutes.compactMap { id in
                            flags[id.rawValue].map { (id, $0) }
                        })
                    }, records: records?.filter { $0.visitorID != .rook },
                    smithWager: smithWager, smithEnabled: smithEnabled)
    }

    /// Whether the server has this visitor switched on and needs the phone's
    /// word that it can judge them.
    public func offers(_ visitorID: RandomEventVisitorID) -> Bool { healthVisitors?[visitorID.rawValue] != nil }

    /// Whether this account's visits by this visitor are shown: switched on,
    /// and, for one judged on the phone, by a phone that said it can.
    public func shows(_ visitorID: RandomEventVisitorID) -> Bool {
        switch visitorID {
        case .rook: active?.rook != nil || completed.contains { $0.rook != nil } || departed.contains { $0.rook != nil }
        case .quarryman, .ironbelly: liftingEnabled
        case .roadwarden: enabled
        case .floatingLlama, .stoker, .willow: healthVisitors?[visitorID.rawValue] ?? false
        }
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

/// Which visitors this phone can judge. A visitor left out keeps what was last
/// said of them, so one can be answered for without touching another. An older
/// phone sends `roadwardenHealth` alone, and an older server takes nothing else.
public struct RandomEventCapabilityRequest: Codable, Equatable, Sendable {
    public let roadwardenHealth: Bool?
    public let floatingLlamaHealth: Bool?
    public let stokerHealth: Bool?
    public let willowHealth: Bool?
    public let smithWager: Bool?
    public let rookVisits: Bool?

    public init(roadwardenHealth: Bool) { self.init([.roadwarden: roadwardenHealth]) }

    public init(_ answers: [RandomEventVisitorID: Bool], smithWager: Bool? = nil, rookVisits: Bool? = nil) {
        self.rookVisits = rookVisits
        self.smithWager = smithWager
        roadwardenHealth = answers[.roadwarden]
        floatingLlamaHealth = answers[.floatingLlama]
        stokerHealth = answers[.stoker]
        willowHealth = answers[.willow]
    }

    /// The request's keys, as `POST /events/capability` accepts them.
    public static let keys: Set<String> = ["roadwardenHealth", "floatingLlamaHealth", "stokerHealth", "willowHealth", "smithWager", "rookVisits"]

    /// What was said, visitor by visitor.
    public var answers: [RandomEventVisitorID: Bool] {
        var said: [RandomEventVisitorID: Bool] = [:]
        said[.roadwarden] = roadwardenHealth
        said[.floatingLlama] = floatingLlamaHealth
        said[.stoker] = stokerHealth
        said[.willow] = willowHealth
        return said
    }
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
