import Combine
import Foundation
import IronroadCore
import SwiftUI

enum PhoneRandomEventRequestError: Error, Sendable {
    case httpStatus(Int)
    case completionRejected(Int)
}

/// A tapped notice that a visitor has come, kept until the shell can open the board.
@MainActor
final class PhoneVisitorRouter: ObservableObject {
    static let shared = PhoneVisitorRouter()
    @Published var pending = false
}

/// Opens the visitors' board for that notice, also when the tap started the app.
struct PhoneVisitorNotice: ViewModifier {
    @ObservedObject var router = PhoneVisitorRouter.shared
    let open: @MainActor () async -> Void

    func body(content: Content) -> some View {
        content.task(id: router.pending) {
            guard router.pending else { return }
            await open()
            router.pending = false
        }
    }
}

@MainActor
final class PhoneRandomEventStore: ObservableObject {
    typealias FetchEvents = @Sendable (URL, String) async throws -> RandomEventsPayload
    typealias SubmitCompletion = @Sendable (URL, String, Int64, Data) async throws -> RandomEventCompletionReceipt
    typealias RegisterCapability = @Sendable (URL, String, Bool) async throws -> RandomEventsPayload
    typealias DeclareVisitors = @Sendable (URL, String, [RandomEventVisitorID: Bool]) async throws -> RandomEventsPayload
    typealias EnableVisitor = @Sendable (URL, String) async throws -> RandomEventsPayload
    typealias ReplyToRook = @Sendable (URL, String, RookVisitReply) async throws -> RandomEventPayload
    typealias DecideWager = @Sendable (URL, String, SmithWagerDecision) async throws -> SmithWager
    typealias MarkSmithSeen = @Sendable (URL, String, SmithFarewellRequest) async throws -> SmithFarewellRequest
    typealias MarkSeen = @Sendable (URL, String, Int64, Bool) async throws -> RandomEventSeenReceipt
    /// A brand-new device shows a reward this fresh even if nothing has shown it yet.
    private static let freshRewardWindow: TimeInterval = 3 * 86_400

    /// A receipt names the actual content, including the account. A new reward
    /// on an old visit is a separate update.
    struct Update: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case arrival(Int64), reward(Int64), offer(String)
        }
        let scope: String
        let kind: Kind
    }

    @Published private(set) var visitorReadReady = false

    var visitUpdate: Update? {
        guard let event = currentEvent, !isDepartureFarewell, event.seenAt == nil else { return nil }
        let shown = document.presentations[String(event.id)]
        if Self.hasGrantedReward(event) {
            guard presentationStage == "stamp", shown?.sawReward != true else { return nil }
            return Update(scope: currentScope, kind: .reward(event.id))
        }
        guard presentationStage == "arrival", shown?.sawArrival != true, event.rook?.repliedAt == nil else { return nil }
        return Update(scope: currentScope, kind: .arrival(event.id))
    }

    var offerUpdate: Update? {
        guard let wager = smithWager, wager.state == .offered,
              wager.id != document.seenSmithOfferID, wager.id != document.dismissedSmithID else { return nil }
        return Update(scope: currentScope, kind: .offer(wager.id))
    }

    var visitorUpdate: Update? { visitUpdate ?? offerUpdate }

    /// Wait behind any in-flight fetch and match again. The update may have
    /// been replaced, earned a reward or disappeared during that read.
    func saw(_ update: Update) async {
        await acquireOperation()
        defer { releaseOperation() }
        guard visitorReadReady, permits(update.scope), update == visitUpdate || update == offerUpdate else { return }
        var candidate = document
        switch update.kind {
        case .arrival(let id): candidate.presentations[String(id), default: .init()].sawArrival = true
        case .reward(let id): candidate.presentations[String(id), default: .init()].sawReward = true
        case .offer(let id): candidate.seenSmithOfferID = id
        }
        do {
            try await commit(candidate, scope: update.scope)
            objectWillChange.send()
        } catch {
            // No receipt was committed. Keep the dot for the next opening.
        }
    }

    @Published private(set) var payload: RandomEventsPayload?
    @Published private(set) var bestMetres = 0
    @Published private(set) var checking = false
    @Published private(set) var presentationStage = "arrival"
    @Published private(set) var returnDestination: String?
    @Published private(set) var returnDestinationRecorded = false
    @Published private(set) var completionRevision = 0
    @Published private(set) var errorMessage: String?
    @Published private(set) var capabilityUnavailable = true
    /// When the server last said who is here and who has gone.
    private(set) var answeredAt = Date.distantPast
    /// The visitor whose page is open here. Once it is saying his farewell it
    /// is left to finish, whatever another device does meanwhile.
    @Published private var openPage: (id: Int64, saysFarewell: Bool)?

    /// A fresh, scoped read only. A cached visit must never introduce an
    /// opponent during an offline lift or after the player has changed.
    var trainingVisit: RandomEventPayload? {
        guard activeScope == currentScope, active, now().timeIntervalSince(answeredAt) < 300,
              let instant = presentationNow, let event = payload?.active, let visit = event.rook,
              !visit.needsReply, visit.scene != .road, event.completedAt == nil,
              instant >= event.arrivedAt, !event.hasDeparted(at: instant) else { return nil }
        return event
    }

    /// Recheck a long session when a set ends, without polling while the player trains.
    func refreshVisitorAtRest() async {
        guard active, activeScope == currentScope, let visit = payload?.active?.rook,
              visit.scene != .road, !visit.needsReply, !awaitingAnswer,
              now().timeIntervalSince(answeredAt) >= 240 else { return }
        await refresh()
    }

    var currentEvent: RandomEventPayload? {
        guard activeScope == currentScope, let payload else { return nil }
        if let completed = payload.completed.first(where: {
            Self.hasGrantedReward($0)
                && document.presentations[String($0.id)]?.stage != "finished"
        }) { return completed }
        guard let instant = presentationNow else { return nil }
        if let event = payload.active, visible(event, in: payload),
           event.completedAt == nil, instant >= event.arrivedAt,
           event.departsAt.map({ instant < $0 }) ?? true { return event }
        let departed = payload.departed + [payload.active].compactMap { $0 }
        return departed.sorted { ($0.departsAt ?? .distantPast) > ($1.departsAt ?? .distantPast) }
            .first { ($0.seenAt == nil || $0.id == openPage?.id) && visible($0, in: payload)
                && RandomEventFarewellPolicy.shouldPresent($0, at: instant, seen: document.seenFarewells ?? [:]) }
    }

    /// Every visit that has ended, as the server keeps and counts them. Empty with an older server.
    var record: RandomEventRecordPage {
        guard activeScope == currentScope, let records = payload?.records else { return .init() }
        return .init(records)
    }

    var isDepartureFarewell: Bool {
        guard let event = currentEvent, let instant = presentationNow else { return false }
        if let openPage, openPage.id == event.id, !openPage.saysFarewell { return false }
        return event.hasDeparted(at: instant)
    }

    /// Asked at a safe moment, when no page is open: may the visitor come on
    /// by himself? His arrival may. His farewell is said once, on whichever
    /// device is first, so it needs an answer given after he left, and only
    /// moments ago. Without one the server is asked. Its answer brings the
    /// root screen back here; if none comes, the farewell waits.
    func mayComeOn() -> Bool {
        if openPage != nil { openPage = nil; publish() }
        guard let event = currentEvent else { return false }
        guard isDepartureFarewell else { return presentationStage == "arrival" }
        // With no server there is no other device to have said it.
        guard settings.configuration != nil else { return true }
        if event.hasDeparted(at: payload?.serverNow ?? answeredAt),
           now().timeIntervalSince(answeredAt) < PhoneDiaryStore.moments { return true }
        if !awaitingAnswer { Task { [weak self] in await self?.refresh() } }
        return false
    }

    /// Asked before a finished visit is opened again from its board: another
    /// device may have opened the reward since the server last answered. A slow
    /// answer is not waited for, and with none the visit held here opens.
    func askBeforeReopening(for limit: Duration = .seconds(2)) async {
        guard settings.configuration != nil, now().timeIntervalSince(answeredAt) >= PhoneDiaryStore.moments else { return }
        let read = Task {
            if !awaitingAnswer { await refresh() }
            while awaitingAnswer, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
        }
        let wait = Task { try? await Task.sleep(for: limit) }
        Task { await read.value; wait.cancel() }
        await wait.value
        // Opening the visit has to wait for a read that is still on its way,
        // whoever began it, so the player is not kept standing by one.
        read.cancel()
        reading?.cancel()
        reading = nil
    }

    private func visible(_ event: RandomEventPayload, in payload: RandomEventsPayload) -> Bool {
        payload.shows(event.visitorID)
    }

    private let settings: ConnectionSettings
    private let cardioAwards: CardioAwardStore
    private let prayerAwards: PrayerAwardStore?
    private let persistence: PhoneRandomEventPersistence
    private let fetchEvents: FetchEvents
    private let submitCompletion: SubmitCompletion
    private let registerCapability: RegisterCapability
    private let declareVisitors: DeclareVisitors
    private let enableSmith: EnableVisitor
    private let enableRook: EnableVisitor
    private let replyToRook: ReplyToRook
    private let decideWager: DecideWager
    private let markSmithSeen: MarkSmithSeen
    private var smithExpiry: Task<Void, Never>?
    private let markSeen: MarkSeen
    private let now: @Sendable () -> Date
    private var document = PhoneRandomEventDocument()
    private var activeScope: String?
    private var active = true
    private var refreshing = false
    private var refreshQueued = false
    /// A read is on its way that will say who has gone.
    private var awaitingAnswer = false
    private var reading: Task<RandomEventsPayload, any Error>?
    /// Asked once a launch, so a server with the feature off is not asked for ever.
    private var askedForRoadwarden = false
    private var askedForVisitors: Set<RandomEventVisitorID> = []
    /// The rewards and farewells the server has been told of since launch.
    private var seenSent: Set<String> = []
    private var operationLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var serverClockAnchor: (date: Date, uptime: TimeInterval)?
    private var expiryTask: Task<Void, Never>?

    init(
        settings: ConnectionSettings, cardioAwards: CardioAwardStore, prayerAwards: PrayerAwardStore? = nil,
        persistence: PhoneRandomEventPersistence = .init(),
        fetchEvents: FetchEvents? = nil, submitCompletion: SubmitCompletion? = nil,
        registerCapability: RegisterCapability? = nil, declareVisitors: DeclareVisitors? = nil,
        markSeen: MarkSeen? = nil, enableSmith: EnableVisitor? = nil, decideWager: DecideWager? = nil,
        markSmithSeen: MarkSmithSeen? = nil, replyToRook: ReplyToRook? = nil,
        enableRook: EnableVisitor? = nil, now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.settings = settings
        self.cardioAwards = cardioAwards
        self.prayerAwards = prayerAwards
        self.persistence = persistence
        self.fetchEvents = fetchEvents ?? { url, key in
            try await Self.request(url: url.appendingPathComponent("events"), key: key, body: nil)
        }
        self.submitCompletion = submitCompletion ?? { url, key, id, body in
            try await Self.request(url: url.appendingPathComponent("events/\(id)/complete"), key: key, body: body)
        }
        self.registerCapability = registerCapability ?? { url, key, enabled in
            try await Self.request(url: url.appendingPathComponent("events/capability"), key: key,
                body: APIJSONCoding.encode(RandomEventCapabilityRequest(roadwardenHealth: enabled)))
        }
        self.declareVisitors = declareVisitors ?? { url, key, answers in
            try await Self.request(url: url.appendingPathComponent("events/capability"), key: key,
                body: APIJSONCoding.encode(RandomEventCapabilityRequest(answers)))
        }
        self.markSeen = markSeen ?? { url, key, id, rewarded in
            try await Self.request(url: url.appendingPathComponent("events/\(id)/seen"), key: key,
                body: APIJSONCoding.encode(RandomEventSeenRequest(rewarded: rewarded)))
        }
        self.enableSmith = enableSmith ?? { url, key in
            try await Self.request(url: url.appendingPathComponent("events/capability"), key: key,
                body: APIJSONCoding.encode(RandomEventCapabilityRequest([:], smithWager: true)))
        }
        self.enableRook = enableRook ?? { url, key in
            try await Self.request(url: url.appendingPathComponent("events/capability"), key: key,
                                   body: APIJSONCoding.encode(RandomEventCapabilityRequest([:], rookVisits: true)))
        }
        self.replyToRook = replyToRook ?? { url, key, reply in
            try await Self.request(url: url.appendingPathComponent("events/rook/reply"), key: key,
                                   body: APIJSONCoding.encode(reply))
        }
        self.decideWager = decideWager ?? { url, key, decision in
            try await Self.request(url: url.appendingPathComponent("events/wager"), key: key,
                body: APIJSONCoding.encode(decision))
        }
        self.markSmithSeen = markSmithSeen ?? { url, key, request in
            try await Self.request(url: url.appendingPathComponent("events/wager/seen"), key: key,
                body: APIJSONCoding.encode(request))
        }
        self.now = now
    }

    func setActive(_ value: Bool) {
        active = value
        // The server may have been updated since it was last told.
        if value { seenSent = [] }
        if !value { expiryTask?.cancel(); smithExpiry?.cancel() } else { scheduleExpiry() }
    }

    func refresh() async {
        guard active, !Task.isCancelled else { return }
        if refreshing { refreshQueued = true; return }
        await acquireOperation()
        defer { releaseOperation() }
        guard active else { return }
        refreshing = true
        defer {
            refreshing = false
            // A configuration/scene task can be cancelled while another caller
            // queues a refresh. Give that queued work its own uncancelled task;
            // the operation-lock defer runs before the task enters this actor.
            if refreshQueued && active {
                refreshQueued = false
                Task { [weak self] in await self?.refresh() }
            }
        }
        repeat {
            refreshQueued = false
            await performRefresh()
            // What waits for the lock is the player's; a queued read can follow it.
        } while active && refreshQueued && waiters.isEmpty && !Task.isCancelled
    }

    @discardableResult
    func setPresentationStage(_ stage: String, eventID: Int64? = nil) async -> Bool {
        await acquireForPlayer()
        defer { releaseOperation() }
        guard let event = currentEvent, eventID.map({ $0 == event.id }) ?? true,
              let scope = activeScope, permits(scope) else { return false }
        // A departure acknowledgement never consumes a completed reward's
        // presentation. A late authoritative grant must still reach stamp.
        if isDepartureFarewell {
            guard stage == "finished", let departedAt = event.departsAt,
                  let instant = presentationNow else { return false }
            var candidate = document
            var seen = candidate.seenFarewells ?? [:]
            seen[String(event.id)] = departedAt
            candidate.seenFarewells = RandomEventFarewellPolicy.retained(seen, at: instant)
            do {
                try await commit(candidate, scope: scope)
                publish()
                tellServerWhatWasSeen(scope: scope)
                return true
            }
            catch { errorMessage = "The visitor's farewell couldn't be saved. Try again."; return false }
        }
        // Reward pages are reachable only after authoritative completion.
        let rewardStages: Set<String> = ["stamp", "casket", "opening", "lamp", "cosmetic", "farewell", "finished"]
        let allStages = rewardStages.union(["arrival", "challenge", "board"])
        guard allStages.contains(stage), !rewardStages.contains(stage) || Self.hasGrantedReward(event) else { return false }
        var candidate = document
        var presentation = candidate.presentations[String(event.id)] ?? .init()
        presentation.stage = stage
        candidate.presentations[String(event.id)] = presentation
        do {
            try await commit(candidate, scope: scope)
            publish()
            if stage == "finished" { tellServerWhatWasSeen(scope: scope) }
            return true
        }
        catch { errorMessage = "The visitor's place couldn't be saved. Try again."; return false }
    }

    /// Nil records the journey beneath the panels. Remembering that it was
    /// captured prevents a relaunch from overwriting the original destination.
    @discardableResult
    func setReturnDestination(_ destination: String?, eventID: Int64? = nil) async -> Bool {
        await acquireForPlayer()
        defer { releaseOperation() }
        guard let event = currentEvent, eventID.map({ $0 == event.id }) ?? true,
              let scope = activeScope, permits(scope),
              destination.map({ ShellDestination(rawValue: $0) != nil }) ?? true else { return false }
        var candidate = document
        var presentation = candidate.presentations[String(event.id)] ?? .init()
        // The page opens next.
        let page = (id: event.id, saysFarewell: isDepartureFarewell)
        if presentation.returnDestinationRecorded == true { openPage = page; return true }
        presentation.returnDestination = destination
        presentation.returnDestinationRecorded = true
        candidate.presentations[String(event.id)] = presentation
        do { try await commit(candidate, scope: scope); publish(); openPage = page; return true }
        catch { errorMessage = "The return destination couldn't be saved. Try again."; return false }
    }

    private func performRefresh() async {
        let scope = currentScope
        var proofRetryPending = false
        awaitingAnswer = true
        defer {
            awaitingAnswer = false
            sendSmithFarewellIfNeeded(scope: scope)
        }
        do {
            if activeScope != scope {
                visitorReadReady = false
                payload = nil
                bestMetres = 0
                checking = false
                presentationStage = "arrival"
                askedForRoadwarden = false
                askedForVisitors = []
                seenSent = []
                serverClockAnchor = nil
                answeredAt = .distantPast
                openPage = nil
                let loaded = try await persistence.load(scope: scope)
                guard permits(scope) else { return }
                document = loaded
                activeScope = scope
                payload = loaded.cachedPayload
                if let clock = loaded.cachedPayload?.serverNow, let cachedAt = loaded.cachedAt, now() >= cachedAt {
                    serverClockAnchor = (clock.addingTimeInterval(now().timeIntervalSince(cachedAt)), ProcessInfo.processInfo.systemUptime)
                }
                capabilityUnavailable = !(payload?.enabled ?? false)
                publish()
                scheduleExpiry()
            }
            guard let read = settings.configuration else { return }
            var fetched = try await fetch(read.url, read.key)
            guard permits(scope) else { return }
            fetched = try await settleRoadwarden(fetched, readURL: read.url, scope: scope)
            guard permits(scope) else { return }
            fetched = try await settleOtherVisitors(fetched, readURL: read.url, scope: scope)
            guard permits(scope) else { return }
            if fetched.smithEnabled == false, let write = settings.writeConfiguration, read.url == write.url {
                // A lifting visitor needs no Health grant. Older servers omit the switch.
                fetched = (try? await enableSmith(write.url, write.key)) ?? fetched
                guard permits(scope) else { return }
            }
            if fetched.rookEnabled == false, let write = settings.writeConfiguration, read.url == write.url {
                fetched = (try? await enableRook(write.url, write.key)) ?? fetched
                guard permits(scope) else { return }
            }
            try await reconcile(fetched, scope: scope)
            visitorReadReady = true
            // Expiry removes a visit from GET active, but cannot erase a
            // qualifying pre-expiry outing already saved while offline.
            for eventID in document.proofs.values.filter({ fetched.shows($0.visitorID ?? .roadwarden) })
                .map(\.eventID).sorted() {
                if !(try await retrySavedProof(eventID: eventID, scope: scope)) { proofRetryPending = true }
                guard permits(scope) else { return }
            }
            for event in visitsToJudge() {
                if !(try await judge(event, scope: scope)) { proofRetryPending = true }
                guard permits(scope) else { return }
            }
            errorMessage = proofRetryPending ? "An outing is waiting for the server. Other visits can continue." : nil
        } catch {
            guard permits(scope) else { return }
            visitorReadReady = false
            errorMessage = "The visitor couldn’t refresh. Check the connection and try again."
            publish()
        }
    }

    /// The visitor who is here, and any who left since this phone last looked.
    /// What was done on their last days is judged now, or a challenge that was
    /// met would be kept as failed.
    private func visitsToJudge() -> [RandomEventPayload] {
        guard let payload else { return [] }
        let instant = payload.serverNow ?? now()
        let gone = payload.departed.filter { RandomEventFarewellPolicy.shouldPresent($0, at: instant, seen: [:]) }
        return ([payload.active].compactMap { $0 } + gone).filter {
            $0.completedAt == nil && payload.shows($0.visitorID)
                && RandomEventVisitors.visitor(for: $0.visitorID).path == .deviceHealth
        }
    }

    /// Keeps the best outing for this visitor and claims with it when it is
    /// enough. False while the claim waits for the server.
    private func judge(_ event: RandomEventPayload, scope: String) async throws -> Bool {
        let evidence = try await judged(event)
        guard permits(scope) else { return true }
        var candidate = document
        let id = String(event.id)
        var presentation = candidate.presentations[id] ?? .init()
        // The saved outing gives way only to a better one.
        func standing(_ awardID: String) -> Int { self.standing(of: awardID, for: event.visitorID).rawValue }
        for entry in evidence {
            guard candidate.rejectedProofs?.values.contains(where: {
                $0.proof.request.awardID == entry.awardID
            }) != true else { continue }
            presentation.bestMetres = max(presentation.bestMetres, entry.best)
            if entry.satisfied,
               candidate.proofs[id].map({ standing($0.request.awardID) < standing(entry.awardID) }) ?? true {
                candidate.proofs[id] = try .init(eventID: event.id, request: .init(
                    awardID: entry.awardID, startedAt: entry.start, endedAt: entry.end), visitorID: event.visitorID)
            }
        }
        candidate.presentations[id] = presentation
        try await commit(candidate, scope: scope)
        publish()
        return try await retrySavedProof(eventID: event.id, scope: scope)
    }

    /// One outing or sitting since a visitor arrived, judged on this phone.
    private struct Judged {
        let awardID: String
        let start: Date
        let end: Date
        /// Metres for the Roadwarden, minutes for the others.
        let best: Int
        let satisfied: Bool
    }

    private func judged(_ event: RandomEventPayload) async throws -> [Judged] {
        if event.visitorID == .roadwarden {
            return try await cardioAwards.randomEventEvidence(since: event.arrivedAt).compactMap { entry in
                RandomEventHealthProof.evaluate(
                    templateID: event.templateID, params: event.params,
                    arrivedAt: event.arrivedAt, departsAt: event.departsAt, workout: entry.workout,
                    awardedSkill: entry.skill, now: now(), previousBestMetres: 0
                ).map { Judged(awardID: $0.awardID, start: entry.workout.start, end: entry.workout.end,
                               best: $0.bestMetres, satisfied: $0.satisfied) }
            }
        }
        guard let skill = event.params.skill else { return [] }
        let sittings = event.visitorID == .floatingLlama
            ? prayerAwards?.visitorSittings(since: event.arrivedAt) ?? []
            : try await cardioAwards.visitorSittings(of: skill, since: event.arrivedAt)
        return sittings.compactMap { sitting in
            RandomEventHealthProof.evaluate(
                templateID: event.templateID, params: event.params, arrivedAt: event.arrivedAt,
                departsAt: event.departsAt, sitting: sitting, now: now(), previousBestMinutes: 0
            ).map { Judged(awardID: $0.awardID, start: sitting.start, end: sitting.end,
                           best: $0.bestMinutes, satisfied: $0.satisfied) }
        }
    }

    /// What the server has said of the outing or sitting this visitor was answered with.
    private func standing(of awardID: String, for visitorID: RandomEventVisitorID) -> RandomEventHealthProof.Standing {
        switch visitorID {
        case .roadwarden:
            cardioAwards.acceptedRandomEventAwardIDs.contains(awardID) ? .paid
                : cardioAwards.isRandomEventAwardUnpaid(awardID) ? .answeredWithoutPay : .onItsWay
        case .floatingLlama: prayerAwards?.visitorStanding(of: awardID) ?? .onItsWay
        default: cardioAwards.visitorStanding(of: awardID)
        }
    }

    private func fetch(_ url: URL, _ key: String) async throws -> RandomEventsPayload {
        let read = Task { try await fetchEvents(url, key) }
        reading = read
        defer { reading = nil }
        return try await withTaskCancellationHandler { try await read.value } onCancel: { read.cancel() }
    }

    /// The Roadwarden is one switch for the whole account, but each device
    /// knows only its own cardio setting. A device asks for him when its
    /// cardio is on and the server says he is off, and sends him away once,
    /// when the player turns cardio off here. The reply is the visit list, so
    /// it is shown as it is.
    private func settleRoadwarden(_ fetched: RandomEventsPayload, readURL: URL,
                                  scope: String) async throws -> RandomEventsPayload {
        if fetched.enabled { askedForRoadwarden = false }
        guard let choice = cardioAwards.settledChoice,
              let write = settings.writeConfiguration, write.url == readURL else { return fetched }
        var answer = fetched
        do {
            if choice, !fetched.enabled, !askedForRoadwarden {
                answer = try await registerCapability(write.url, write.key, true)
                // Asked again if another device sends him away after this.
                askedForRoadwarden = !answer.enabled
            } else if !choice, document.hasRoadwarden == true {
                answer = try await registerCapability(write.url, write.key, false)
            }
        } catch {
            return fetched // The visits still show; the next refresh asks again.
        }
        guard permits(scope) else { return answer }
        let has: Bool? = choice ? true : nil
        if document.hasRoadwarden != has {
            var candidate = document
            candidate.hasRoadwarden = has
            try await commit(candidate, scope: scope)
        }
        return answer
    }

    /// The same for the visitors who ask for minutes, each by the setting they
    /// are judged from: Mindful Minutes for the first, recorded workouts for
    /// the rest. A server that does not name one has them switched off, or is
    /// too old to know them, and is asked nothing.
    private func settleOtherVisitors(_ fetched: RandomEventsPayload, readURL: URL,
                                     scope: String) async throws -> RandomEventsPayload {
        guard let write = settings.writeConfiguration, write.url == readURL else { return fetched }
        var declared = document.declaredVisitors ?? []
        var answers: [RandomEventVisitorID: Bool] = [:]
        for visitor in RandomEventVisitors.healthMinutes where fetched.offers(visitor) {
            if fetched.shows(visitor) { askedForVisitors.remove(visitor) }
            let isMindful = visitor == .floatingLlama
            guard let choice = isMindful ? prayerAwards?.settledChoice : cardioAwards.settledChoice else { continue }
            if choice, !fetched.shows(visitor), !askedForVisitors.contains(visitor) { answers[visitor] = true }
            if !choice, declared.contains(visitor) { answers[visitor] = false }
            if choice { declared.insert(visitor) } else { declared.remove(visitor) }
        }
        var answer = fetched
        if !answers.isEmpty {
            do { answer = try await declareVisitors(write.url, write.key, answers) }
            catch { return fetched } // The visits still show; the next refresh asks again.
            for (visitor, isOn) in answers where isOn && !answer.shows(visitor) { askedForVisitors.insert(visitor) }
        }
        guard permits(scope) else { return answer }
        let kept = declared.isEmpty ? nil : declared
        if document.declaredVisitors != kept {
            var candidate = document
            candidate.declaredVisitors = kept
            try await commit(candidate, scope: scope)
        }
        return answer
    }

    /// Tells the server which rewards and farewells this device has shown, so
    /// no other device shows them again. Repeating it is harmless. It runs
    /// outside the operation lock: a slow server must never hold the next page up.
    private func tellServerWhatWasSeen(scope: String) {
        guard permits(scope), let payload, let read = settings.configuration,
              let write = settings.writeConfiguration, write.url == read.url else { return }
        var shown: [(id: Int64, rewarded: Bool)] = []
        for event in payload.completed where event.seenAt == nil {
            let presentation = document.presentations[String(event.id)]
            if presentation?.stage == "finished", presentation?.skipped != true { shown.append((event.id, true)) }
        }
        // A visit that ran out here is still the active one until the next read.
        for event in payload.departed + [payload.active].compactMap({ $0 }) where event.seenAt == nil
            && document.seenFarewells?[String(event.id)] != nil { shown.append((event.id, false)) }
        for mark in shown.filter({ !seenSent.contains("\($0.id):\($0.rewarded)") }).prefix(20) {
            let key = "\(mark.id):\(mark.rewarded)"
            seenSent.insert(key)
            Task { [weak self, markSeen] in
                do { _ = try await markSeen(write.url, write.key, mark.id, mark.rewarded) }
                catch PhoneRandomEventRequestError.httpStatus(404) {} // A server without this yet.
                catch { self?.forgetSeen(key, scope: scope) } // The next refresh tries again.
            }
        }
    }

    private func forgetSeen(_ key: String, scope: String) {
        if activeScope == scope { seenSent.remove(key) }
    }

    private func reconcile(_ fetched: RandomEventsPayload, scope: String) async throws {
        let isFirstRead = document.cachedAt == nil && document.cachedPayload == nil && document.presentations.isEmpty
        let instant = fetched.serverNow ?? now()
        var candidate = document
        var bagChanged = payload?.smithWager != fetched.smithWager
        candidate.seenFarewells = RandomEventFarewellPolicy.retained(candidate.seenFarewells ?? [:], at: instant)
        candidate.cachedPayload = fetched
        candidate.cachedAt = now()
        for event in fetched.completed where Self.hasGrantedReward(event) {
            let id = String(event.id)
            var presentation = candidate.presentations[id] ?? .init()
            // A casket already opened here is never taken away half way.
            let notBegun = ["arrival", "challenge", "board", "stamp"].contains(presentation.stage)
            if event.seenAt != nil, notBegun {
                presentation.stage = "finished"
                if !isFirstRead { bagChanged = true }
            } else if isFirstRead, let completedAt = event.completedAt,
                      instant.timeIntervalSince(completedAt) > Self.freshRewardWindow {
                presentation.stage = "finished"
                presentation.skipped = true
            } else if ["arrival", "challenge", "board"].contains(presentation.stage) {
                presentation.stage = "stamp"
                bagChanged = true
            }
            candidate.presentations[id] = presentation
            candidate.proofs.removeValue(forKey: id)
        }
        try await commit(candidate, scope: scope)
        guard permits(scope) else { return }
        // He left while this device was put away with his page open. It turns
        // to his farewell, or closes if another device has said it.
        if let page = openPage, !page.saysFarewell, let visit = fetched.departed.first(where: { $0.id == page.id }) {
            openPage = visit.seenAt == nil ? (id: page.id, saysFarewell: true) : nil
        }
        payload = fetched
        answeredAt = now()
        awaitingAnswer = false
        serverClockAnchor = (fetched.serverNow ?? now(), ProcessInfo.processInfo.systemUptime)
        scheduleExpiry()
        capabilityUnavailable = !fetched.enabled
        if bagChanged { completionRevision &+= 1 }
        publish()
        tellServerWhatWasSeen(scope: scope)
    }

    /// Each proof is independent. Permanent HTTP rejection moves its exact
    /// bytes to a durable receipt before removing the outbox entry. A transient
    /// failure remains queued and cannot stop another event from being judged.
    private func retrySavedProof(eventID: Int64, scope: String) async throws -> Bool {
        guard let proof = document.proofs[String(eventID)] else { return true }
        do {
            return try await submitSavedProof(eventID: eventID, scope: scope)
        } catch PhoneRandomEventRequestError.completionRejected(let status) {
            guard permits(scope) else { throw CancellationError() }
            var candidate = document
            let key = PhoneRandomEventDocument.rejectionKey(eventID: eventID, awardID: proof.request.awardID)
            if candidate.rejectedProofs == nil { candidate.rejectedProofs = [:] }
            candidate.rejectedProofs?[key] = .init(proof: proof, statusCode: status, rejectedAt: now())
            candidate.proofs.removeValue(forKey: String(eventID))
            try await commit(candidate, scope: scope)
            publish()
            return true
        } catch {
            guard permits(scope) else { throw CancellationError() }
            return false
        }
    }

    /// A saved attestation remains retryable independently of current Health access.
    private func submitSavedProof(eventID: Int64, scope: String) async throws -> Bool {
        guard let proof = document.proofs[String(eventID)],
              standing(of: proof.request.awardID, for: proof.visitorID ?? .roadwarden) == .paid,
              let read = settings.configuration, let write = settings.writeConfiguration,
              read.url == write.url else { return false }
        let receipt: RandomEventCompletionReceipt
        do {
            receipt = try await submitCompletion(write.url, write.key, proof.eventID, proof.body)
        } catch PhoneRandomEventRequestError.httpStatus(let status) where [400, 404, 409].contains(status) {
            throw PhoneRandomEventRequestError.completionRejected(status)
        }
        guard permits(scope), receipt.eventID == proof.eventID,
              receipt.rewardWorkoutID == proof.request.awardID else { throw SkillsAPIError.malformedResponse }
        let after = try await fetchEvents(read.url, read.key)
        guard permits(scope) else { return true }
        try await reconcile(after, scope: scope)
        return true
    }

    private static func hasGrantedReward(_ event: RandomEventPayload) -> Bool {
        event.completedAt != nil && !(event.rewardWorkoutID?.isEmpty ?? true)
            && !event.reward.isEmpty && event.reward.allSatisfy { $0.quantity > 0 && !$0.itemID.isEmpty }
    }

    /// While running, elapsed monotonic time advances the last server clock.
    /// Across relaunch, a backwards wall-clock change hides the active visit
    /// until another authoritative read; completed rewards never expire.
    private var presentationNow: Date? {
        guard let anchor = serverClockAnchor else { return nil }
        return anchor.date.addingTimeInterval(max(0, ProcessInfo.processInfo.systemUptime - anchor.uptime))
    }

    var smithNow: Date { presentationNow ?? now() }

    /// Time can close the window while the phone is offline. Keep the receipt
    /// untouched so a late, qualifying workout can still replace this farewell.
    private var smithStatus: SmithWager? {
        guard activeScope == currentScope, let wager = payload?.smithWager else { return nil }
        switch wager.state {
        case .declined: return nil
        case .offered, .accepted:
            guard let instant = presentationNow else { return nil }
            if instant >= wager.expiresAt {
                guard wager.state == .accepted, wager.acceptedAt != nil else { return nil }
                return wager.resolved(state: .expired, at: wager.expiresAt)
            }
        case .expired:
            guard wager.acceptedAt != nil else { return nil }
        case .won, .lost:
            guard let instant = presentationNow, let ended = wager.endedAt,
                  instant < ended.addingTimeInterval(Self.smithResultWindow) else { return nil }
        }
        return wager
    }

    var smithWager: SmithWager? {
        guard let wager = smithStatus else { return nil }
        if wager.state == .expired, document.seenSmithFarewellID == wager.id { return nil }
        return wager
    }

    var smithFarewell: SmithWager? {
        guard let wager = smithWager, wager.state == .expired else { return nil }
        return wager
    }

    var smithExpiryConfirmed: Bool {
        activeScope == currentScope && payload?.smithWager?.state == .expired && payload?.smithWager?.acceptedAt != nil
    }

    func dismissSmithFarewell(_ id: String) async -> Bool {
        await acquireForPlayer()
        defer { releaseOperation() }
        guard let scope = activeScope, permits(scope), smithFarewell?.id == id else { return false }
        var candidate = document
        candidate.seenSmithFarewellID = id
        do {
            try await commit(candidate, scope: scope)
            objectWillChange.send()
            sendSmithFarewellIfNeeded(scope: scope)
            return true
        } catch {
            if permits(scope) { errorMessage = "Couldn't save the smith's farewell. Try again." }
            return false
        }
    }

    /// The local acknowledgement is durable before sending. Like the other
    /// visitors' receipts, it travels outside the player's operation lock.
    private func sendSmithFarewellIfNeeded(scope: String) {
        guard permits(scope), activeScope == scope, let wager = smithStatus, wager.state == .expired,
              document.seenSmithFarewellID == wager.id, let write = settings.writeConfiguration,
              write.url == settings.configuration?.url else { return }
        let key = "smith:\(wager.id)"
        guard seenSent.insert(key).inserted else { return }
        Task { [weak self, markSmithSeen] in
            do {
                let receipt = try await markSmithSeen(write.url, write.key, .init(id: wager.id))
                if receipt.id != wager.id { self?.forgetSeen(key, scope: scope) }
            } catch { self?.forgetSeen(key, scope: scope) }
        }
    }

    var hasSmithVisit: Bool {
        guard let wager = smithWager else { return false }
        return wager.state == .offered || wager.state == .accepted
    }

    var smithOnHome: Bool { hasSmithVisit && smithWager?.id != document.dismissedSmithID }

    func hideSmith(_ id: String) async {
        await acquireForPlayer()
        defer { releaseOperation() }
        guard let scope = activeScope, permits(scope), smithWager?.id == id else { return }
        var candidate = document
        candidate.dismissedSmithID = id
        do {
            try await commit(candidate, scope: scope)
            objectWillChange.send()
        } catch { errorMessage = "Couldn't hide the wager. Try again." }
    }

    /// An inn reply fixes the terms of a free visit. Even after a timeout,
    /// read the board again in case the server already kept the reply.
    func answerRook(_ id: Int64, stretch: Bool) async -> Bool {
        let scope = currentScope
        await acquireForPlayer()
        defer { releaseOperation() }
        guard permits(scope), scope == activeScope, let event = currentEvent, event.id == id,
              event.visitorID == .rook, event.rook?.needsReply == true,
              event.completedAt == nil, let instant = presentationNow, !event.hasDeparted(at: instant),
              let write = settings.writeConfiguration, write.url == settings.configuration?.url else { return false }
        do {
            let receipt = try await replyToRook(write.url, write.key, .init(id: id, stretch: stretch))
            guard permits(scope), receipt.id == id, receipt.rook?.needsReply == false,
                  receipt.pitch == (stretch ? .stretch : .atLevel) else { return false }
        } catch {
            guard permits(scope) else { return false }
        }
        await performRefresh()
        guard permits(scope), let updated = currentEvent, updated.id == id else { return false }
        return updated.rook?.needsReply == false && updated.rook?.stretch == stretch
    }

    /// Accepting spends gear. Keep the authoritative receipt even if the
    /// follow-up read is interrupted, and never queue an offline decision.
    func answerSmith(_ id: String, accept: Bool) async -> Bool {
        await acquireForPlayer()
        defer { releaseOperation() }
        guard let scope = activeScope, permits(scope), var current = payload,
              smithWager?.id == id, smithWager?.state == .offered,
              let write = settings.writeConfiguration, write.url == settings.configuration?.url else { return false }
        do {
            let receipt = try await decideWager(write.url, write.key, .init(id: id, accept: accept))
            guard permits(scope), receipt.id == id else { return false }
            current.smithWager = receipt
            var candidate = document
            candidate.cachedPayload = current
            // Keep cachedAt paired with the original GET's serverNow.
            payload = current
            scheduleExpiry()
            completionRevision &+= 1
            try? await commit(candidate, scope: scope)
            await performRefresh()
            return receipt.state == (accept ? .accepted : .declined)
        } catch {
            if permits(scope) { await performRefresh() }
            return false
        }
    }

    /// Wins and losses leave the board after a week. Expired stakes wait for acknowledgement.
    private static let smithResultWindow: TimeInterval = 7 * 86_400

    private func scheduleSmithExpiry() {
        smithExpiry?.cancel()
        guard active, let wager = smithWager, wager.state != .expired else { return }
        let deadline = wager.endedAt?.addingTimeInterval(Self.smithResultWindow) ?? wager.expiresAt
        let delay = deadline.timeIntervalSince(smithNow)
        smithExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, delay))) } catch { return }
            guard let self, self.active, self.payload?.smithWager == wager else { return }
            self.objectWillChange.send()
            if wager.endedAt == nil { await self.refresh() }
        }
    }

    private func scheduleExpiry() {
        scheduleSmithExpiry()
        expiryTask?.cancel()
        guard active, let expiry = payload?.active?.departsAt, let instant = presentationNow else { return }
        let delay = max(0, expiry.timeIntervalSince(instant))
        guard delay.isFinite, delay < Double(UInt64.max) / 1_000_000_000 else { return }
        expiryTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            catch { return }
            guard let self, self.active else { return }
            // He leaves in front of the player, so no other device has said it yet.
            if delay > 0 { self.openPage?.saysFarewell = true }
            self.objectWillChange.send()
            self.publish()
        }
    }

    private func commit(_ candidate: PhoneRandomEventDocument, scope: String) async throws {
        guard permits(scope), activeScope == scope else { throw PhoneRandomEventPersistenceError.inactiveScope }
        if candidate != document { try await persistence.save(candidate, scope: scope) }
        guard permits(scope) else { throw PhoneRandomEventPersistenceError.inactiveScope }
        document = candidate
    }

    private func publish() {
        guard let event = currentEvent else {
            bestMetres = 0; checking = false; presentationStage = "arrival"
            returnDestination = nil; returnDestinationRecorded = false
            return
        }
        let id = String(event.id)
        let presentation = document.presentations[id] ?? .init()
        bestMetres = presentation.bestMetres
        presentationStage = isDepartureFarewell ? "farewell" : presentation.stage
        returnDestination = presentation.returnDestination
        returnDestinationRecorded = presentation.returnDestinationRecorded == true
        checking = event.completedAt == nil
            && document.proofs[id].map {
                standing(of: $0.request.awardID, for: event.visitorID) != .answeredWithoutPay
            } ?? false
    }

    private var currentScope: String {
        settings.accountScope
    }
    private func permits(_ scope: String) -> Bool { active && !Task.isCancelled && currentScope == scope }

    /// The player's next step does not wait for a read of the server that is
    /// on its way. That one is let go, and asked for again behind the step.
    private func acquireForPlayer() async {
        if let reading {
            refreshQueued = true
            reading.cancel()
            self.reading = nil
        }
        await acquireOperation()
    }
    private func acquireOperation() async {
        if !operationLocked { operationLocked = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }
    private func releaseOperation() {
        if waiters.isEmpty { operationLocked = false } else { waiters.removeFirst().resume() }
    }

    private nonisolated static func request<Response: Decodable>(url: URL, key: String, body: Data?) async throws -> Response {
        var request = URLRequest(url: url)
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Rook-Visits")
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        request.setValue(key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.serverData(for: request)
        guard let http = response as? HTTPURLResponse else { throw SkillsAPIError.malformedResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw PhoneRandomEventRequestError.httpStatus(http.statusCode)
        }
        return try APIJSONCoding.decode(Response.self, from: data)
    }
}
