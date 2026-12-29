import Foundation
import IronroadCore

/// An accepted outing's facts until the visitor has been asked about it, and
/// the answers for him until the server has taken or refused them.
struct WatchVisitorNotes: Codable, Equatable, Sendable {
    struct Facts: Codable, Equatable, Sendable {
        let id: String
        let activity: ActivityType
        let start: Date
        let end: Date
        let distanceMetres: Double?
        let awardID: String
        /// The server has asked "Same activity?" and has paid nothing yet.
        var isPending: Bool
        /// While that lasts, the bytes the outing was sent as, and when the
        /// server last had them. Facts saved by an earlier build have neither.
        var body: Data?
        var askedAt: Date?
    }
    struct Proof: Codable, Equatable, Sendable {
        let eventID: Int64
        let body: Data
    }

    var facts: [Facts] = []
    var proofs: [Proof] = []

    /// Keeps what may answer the visitor from an outing the server has, and
    /// drops it when it can never be his, because it paid no endurance. False
    /// when there is nothing to save.
    mutating func note(_ outing: WatchKeptOuting, _ receipt: HealthActivityReceiptPayload, now: Date) -> Bool {
        let isPending = receipt.linkState == .pending
        // Still waiting. What is kept stays, and so does an answer given on
        // this Watch while the outing was on its way.
        if isPending, asked(outing.id, at: now) { return true }
        let isDropped = drop(outing.id)
        guard isPending || RandomEventHealthProof.isAccepted(receipt, submissionID: outing.submissionID) else { return isDropped }
        facts.append(.init(
            id: outing.id, activity: outing.activity, start: outing.start, end: outing.end,
            distanceMetres: outing.distanceMetres, awardID: DerivedAwardConstants.awardIDPrefix + outing.id,
            isPending: isPending, body: isPending ? outing.body : nil, askedAt: isPending ? now : nil))
        return true
    }

    /// The outing to ask the server about again, as it was first sent. "Same
    /// activity?" can be answered on the iPhone, or be filed under the iPhone's
    /// record, and nothing tells this Watch.
    ///
    /// One an hour however many wait, the one asked about longest ago first:
    /// each time counts towards the few outings a Watch may send in a day.
    func question(at now: Date) -> WatchKeptOuting? {
        let waiting = facts.filter { $0.isPending && $0.body != nil }
        guard !waiting.contains(where: { $0.wasAskedWithinTheHour(at: now) }),
              let next = waiting.min(by: { $0.askedAt ?? .distantPast < $1.askedAt ?? .distantPast }), let body = next.body
        else { return nil }
        return .init(id: next.id, activity: next.activity, start: next.start, end: next.end,
                     distanceMetres: next.distanceMetres, body: body)
    }

    /// The server has had the outing again and settled nothing. False when
    /// nothing is kept for it.
    mutating func asked(_ id: String, at now: Date) -> Bool {
        guard let index = facts.firstIndex(where: { $0.id == id }) else { return false }
        facts[index].askedAt = now
        return true
    }

    /// False when nothing was kept for it.
    mutating func drop(_ id: String) -> Bool {
        let count = facts.count
        facts.removeAll { $0.id == id }
        return facts.count < count
    }

    /// "Same activity?" was answered. The server checks a claim again, so either
    /// answer may be tried. False when nothing here was waiting for it.
    mutating func release(recordID: String) -> Bool {
        guard let index = facts.firstIndex(where: {
            $0.isPending && ActivityAwards.healthRecordID(workoutUUID: $0.id) == recordID
        }) else { return false }
        facts[index].isPending = false
        return true
    }

    func hasReadyFacts(at now: Date) -> Bool { facts.contains { $0.isReady(at: now) } }

    /// He had arrived before any outing that answers him began, so the server's
    /// list already has every visit an outing could settle. One look is enough,
    /// and what is left to send is written down as it will be sent.
    mutating func judge(_ visits: RandomEventsPayload, now: Date) {
        let open = ([visits.active].compactMap { $0 } + visits.departed).filter { $0.completedAt == nil }
        for facts in facts where facts.isReady(at: now) {
            let workout = RecordedCardioWorkout(
                id: facts.id, activity: .other, start: facts.start, end: facts.end, heartRateSamples: [],
                activeEnergyKilocalories: nil, distanceMetres: facts.distanceMetres, activityType: facts.activity)
            for visit in open where RandomEventHealthProof.evaluate(
                templateID: visit.templateID, params: visit.params, arrivedAt: visit.arrivedAt,
                departsAt: visit.departsAt, workout: workout, awardedSkill: .endurance, now: now,
                previousBestMetres: 0)?.satisfied == true {
                guard let body = try? APIJSONCoding.encode(RandomEventCompletionRequest(
                    awardID: facts.awardID, startedAt: facts.start, endedAt: facts.end)) else { continue }
                proofs.append(.init(eventID: visit.id, body: body))
            }
        }
        facts.removeAll { $0.isReady(at: now) }
    }
}

private extension WatchVisitorNotes.Facts {
    /// Not while the clock says it has not ended: that is a clock put back.
    func isReady(at now: Date) -> Bool { !isPending && end <= now }

    /// A clock put back must not make the hour longer.
    func wasAskedWithinTheHour(at now: Date) -> Bool {
        askedAt.map { (0..<3_600).contains(now.timeIntervalSince($0)) } ?? false
    }
}
