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

    public init(id: Int64, visitorID: RandomEventVisitorID, templateID: RandomEventTemplateID,
                params: RandomEventParameters, conditionText: String, pitch: RandomEventPitch,
                targetLevel: Int, lampGrade: RandomEventLampGrade, cosmeticAlreadyOwned: Bool,
                arrivedAt: Date, departsAt: Date?, completedAt: Date?,
                reward: [SessionDropItemPayload], rewardWorkoutID: String?) {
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
    }
}

public struct RandomEventsPayload: Codable, Equatable, Sendable {
    public let enabled: Bool
    public let active: RandomEventPayload?
    public let completed: [RandomEventPayload]
    /// Visits that reached their departure window with no completion (Ollie,
    /// 2026-09-24). Departure stays otherwise silent — no failure notice, no
    /// streak — but it is no longer invisible: a departed visit is exposed
    /// here, once, so the notice board can show the visitor's farewell line
    /// (`RandomEventVisitors.visitor(for:).farewellLine`, looked up by
    /// `visitorID`, the same way an arrival's content is). Defaults to `[]`
    /// so existing callers are unaffected.
    public let departed: [RandomEventPayload]
    public let serverNow: Date?
    public init(
        enabled: Bool, active: RandomEventPayload?, completed: [RandomEventPayload],
        departed: [RandomEventPayload] = [], serverNow: Date? = nil
    ) {
        self.serverNow = serverNow
        self.enabled = enabled
        self.active = active
        self.completed = completed
        self.departed = departed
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
