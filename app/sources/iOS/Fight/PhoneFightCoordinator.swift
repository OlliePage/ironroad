import Foundation
import IronroadCore

/// What the encounter card shows. Decision 10: issuing a seed opens an
/// encounter that closes only by a win, a death or a Flee, and the fight
/// spec makes pressing Fight the commitment. So a fresh card is a seedless
/// preview that Walk On can leave without writing anything, and a card for
/// an encounter already open resumes it.
enum FightEncounter: Equatable {
    case preview(FightPreviewPayload)
    case resuming(FightTicketPayload)

    var species: Species {
        switch self {
        case .preview(let preview): preview.species
        case .resuming(let ticket): ticket.species
        }
    }

    var character: CombatStatistics {
        switch self {
        case .preview(let preview): preview.character
        case .resuming(let ticket): ticket.input.character
        }
    }

    var weapon: ItemID? {
        switch self {
        case .preview(let preview): preview.weapon
        case .resuming(let ticket): ticket.input.weapon
        }
    }

    /// Whose card it is, when it is the player's own former self.
    var formerSelf: FormerSelf? {
        switch self {
        case .preview(let preview): preview.formerSelf
        case .resuming(let ticket): ticket.input.formerSelf
        }
    }

    /// What `open` would snapshot right now, or already did. Lets the card's
    /// Flee lock line read the rules a real fight would, before one opens.
    var rulesVersion: Int {
        switch self {
        case .preview(let preview): preview.rulesVersion
        case .resuming(let ticket): ticket.input.rulesVersion
        }
    }

    var isResuming: Bool {
        if case .resuming = self { true } else { false }
    }

    /// When a fight already open is lost, if nobody goes back to it.
    var lostAt: Date? {
        if case .resuming(let ticket) = self { ticket.lostAt } else { nil }
    }
}

/// A fight the server has not said is over, as far as it has been played here.
/// Every play is written down as it is made, for those made with no signal, and
/// so that an app that closed at the end does not play it to another one.
struct FinishedFight: Codable, Equatable {
    let fightID: Int64
    let plays: [FightPlay]
}

/// One for each account, because the server has one open fight for each.
@MainActor
struct FinishedFightFile {
    let defaults: UserDefaults
    let scope: () -> String

    private var key: String { "ironroad.fight.finished.\(scope())" }

    func load() -> FinishedFight? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(FinishedFight.self, from: $0) }
    }

    func save(_ fight: FinishedFight) { defaults.set(try? JSONEncoder().encode(fight), forKey: key) }
    func clear() { defaults.removeObject(forKey: key) }
}

/// Owns the fight's phase and its network calls: the open-encounter check,
/// the preview, the seed on Fight, each play as it is made, then the submit.
/// The fight itself is `FightSession`, and waits for none of them.
@MainActor
final class PhoneFightCoordinator: ObservableObject {
    enum Phase: Equatable {
        case idle
        case opening(speciesID: String)
        case encounter(FightEncounter, RevealState)
        case fighting(FightSession)
        case submitting(FightSession)
        case submitFailed(FightSession, String)
        /// A nil result is the demo: the fight was local and nothing was recorded.
        case ended(FightSession, FightResultPayload?)
        case failed(String)

        /// A fight the traveller lost, whether or not the server has heard:
        /// they are on their way back to a campfire, so no walk goes on.
        var isKnockOut: Bool {
            switch self {
            case .ended(let session, _), .submitFailed(let session, _): session.outcome == .knockedOut
            default: false
            }
        }

        /// It went wrong, so the server may still hold a fight as open.
        var mayHaveLeftAFightOpen: Bool {
            switch self {
            case .submitFailed, .failed: true
            default: false
            }
        }
    }

    @Published private(set) var phase: Phase = .idle
    /// The last blow, and what comes of it, is still on the stage.
    @Published private(set) var isPlayingOut = false
    /// The leg the card now open is on. Nil for a fight taken up again, which
    /// may have begun on another.
    private(set) var leg: Int?
    /// How many plays of which fight the server is known to hold.
    private var held: (fightID: Int64, plays: Int) = (0, 0)
    private var sending: Task<Void, Never>?

    /// What may be shown over the stage. The server is told of an ending at
    /// once; the page that says what came of it waits until it has been seen.
    var shownPhase: Phase {
        if isPlayingOut, let session { .fighting(session) } else { phase }
    }

    private let makeClient: (() throws -> SkillsAPIClient)?
    private let finished: FinishedFightFile?
    private let isDemo: Bool

    convenience init(settings: ConnectionSettings) {
        self.init(makeClient: {
            guard let read = settings.configuration,
                  let write = settings.writeConfiguration,
                  write.url == read.url
            else { throw SkillsAPIError.writeNotConfigured }
            return SkillsAPIClient(baseURL: read.url, readKey: read.key, appWriteKey: write.key)
        }, finished: FinishedFightFile(defaults: .standard, scope: { ReadRequestIdentity.current(settings).scope }))
    }

    init(makeClient: @escaping () throws -> SkillsAPIClient, finished: FinishedFightFile? = nil) {
        self.makeClient = makeClient
        self.finished = finished
        isDemo = false
    }

    private init(demo session: FightSession) {
        makeClient = nil
        finished = nil
        isDemo = true
        phase = .fighting(session)
    }

    /// A local fight against a bandit for previews, the demo launch argument
    /// and the UI smoke test. No server, no seed issued, nothing recorded.
    static func demo(species: SpeciesID = "moor_bandit") -> PhoneFightCoordinator {
        PhoneFightCoordinator(demo: .preview(species: species, level: 40, revealState: .encountered))
    }

    var isInFight: Bool {
        switch phase {
        case .fighting, .submitting, .submitFailed, .ended: true
        case .idle, .opening, .encounter, .failed: false
        }
    }

    var session: FightSession? {
        switch phase {
        case .fighting(let session), .submitting(let session), .submitFailed(let session, _), .ended(let session, _):
            session
        default:
            nil
        }
    }

    // MARK: Opening

    /// A den was tapped, or a walk met something. An encounter already open on
    /// the server comes first, wherever it was: nothing else may begin until
    /// it ends.
    func beginEncounter(speciesID: String, leg: Int? = nil) async {
        guard case .idle = phase else { return }
        self.leg = leg
        phase = .opening(speciesID: speciesID)
        do {
            let client = try client()
            if let open = try await client.openEncounter() {
                self.leg = nil
                return await show(open, client: client)
            }
            // Nothing is open, so the server has whatever was waiting.
            finished?.clear()
            let preview = try await client.fightPreview(speciesID: speciesID)
            let reveal = await revealState(of: preview.species.id, client: client)
            guard case .opening = phase else { return }
            phase = .encounter(.preview(preview), reveal)
        } catch {
            phase = .failed(message(for: error))
        }
    }

    /// The road has said that a fight is still open. It is the first thing the
    /// traveller faces, and they walk nowhere until it ends.
    func resume(_ open: JourneyOpenFightPayload) async {
        guard case .idle = phase else { return }
        leg = open.leg
        phase = .opening(speciesID: open.speciesID)
        do {
            let client = try client()
            if let ticket = try await client.openEncounter() { return await show(ticket, client: client) }
            // It has ended since the road was read.
            finished?.clear()
            phase = .idle
        } catch {
            phase = .failed(message(for: error))
        }
    }

    /// The card of a fight already open, or its end if it was over when the app
    /// closed or the signal went.
    private func show(_ ticket: FightTicketPayload, client: SkillsAPIClient) async {
        var open = ticket
        let reveal = await revealState(of: open.species.id, client: client)
        guard case .opening = phase else { return }
        held = (open.fightID, open.plays?.count ?? 0)
        if let left = try? continued(open, reveal: reveal) {
            if left.isOver { return await submit(left) }
            // What was played with no signal goes now, before another device takes the fight up.
            let plays = left.state.plays
            if plays.count > held.plays, (try? await client.keepFightPlays(fightID: open.fightID, plays: plays)) != nil {
                guard case .opening = phase else { return }
                open = open.holding(plays)
            }
        }
        phase = .encounter(.resuming(open), reveal)
    }

    /// The ending of a fight that was lost because nobody came back to it.
    /// False when something else is on the screen.
    func show(_ lost: JourneyLostFightPayload) -> Bool {
        guard case .idle = phase, var session = try? FightSession(
            ticket: lost.ticket, revealState: .undiscovered, replaying: lost.ticket.plays ?? []
        ) else { return false }
        session.loseByLeaving()
        finished?.clear()
        phase = .ended(session, lost.result)
        return true
    }

    /// The fight as far as the server holds it, and past that as far as this
    /// phone had taken it. Where the two part, the server's stands.
    private func continued(_ ticket: FightTicketPayload, reveal: RevealState) throws -> FightSession {
        let known = ticket.plays ?? []
        if let kept = finished?.load(), kept.fightID == ticket.fightID, kept.plays.starts(with: known),
           let left = try? FightSession(ticket: ticket, revealState: reveal, replaying: kept.plays) { return left }
        return try FightSession(ticket: ticket, revealState: reveal, replaying: known)
    }

    /// Fight on a fresh card issues the seed; on a resuming card it goes on
    /// where the traveller left it, with its original seed and board.
    func fight() async {
        guard case .encounter(let encounter, let reveal) = phase else { return }
        switch encounter {
        case .resuming(let ticket):
            await start(ticket, reveal: reveal)
        case .preview(let preview):
            let speciesID = preview.species.id.rawValue
            phase = .opening(speciesID: speciesID)
            do {
                let client = try client()
                switch try await client.openFight(speciesID: speciesID, leg: leg) {
                case .opened(let ticket):
                    guard case .opening = phase else { return }
                    await start(ticket, reveal: reveal)
                case .bossDefeated:
                    // Beaten on another device, or by a win whose answer was lost.
                    phase = .failed("You have already beaten this boss.")
                case .notMet:
                    phase = .failed("It is not on the road any more.")
                case .encounterOpen:
                    // Another device, or an earlier launch, opened one first:
                    // show that encounter rather than start this one.
                    guard let open = try await client.openEncounter() else {
                        phase = .failed("A fight is still open. Try again in a moment.")
                        return
                    }
                    leg = nil
                    await show(open, client: client)
                }
            } catch {
                phase = .failed(message(for: error))
            }
        }
    }

    /// Walk On from a fresh card writes nothing. A fight already open cannot be
    /// walked away from: it ends by a win, a loss or a Flee.
    func cancelEncounter() {
        if case .encounter(.preview, _) = phase { phase = .idle }
        if case .failed = phase { phase = .idle }
    }

    /// Somebody else has signed in on this phone: this fight is not theirs.
    func leave() {
        phase = .idle
    }

    private func start(_ ticket: FightTicketPayload, reveal: RevealState) async {
        do {
            let session = try continued(ticket, reveal: reveal)
            held = (ticket.fightID, ticket.plays?.count ?? 0)
            if session.isOver { return await submit(session) }
            phase = .fighting(session)
            sendPlays()
        } catch {
            phase = .failed(message(for: error))
        }
    }

    /// Nothing is hidden about a former self: the player was it.
    private func revealState(of speciesID: SpeciesID, client: SkillsAPIClient) async -> RevealState {
        if speciesID == FormerSelf.speciesID { return .killedRepeatedly }
        return (try? await client.fightRecords())?
            .records.first { $0.speciesID == speciesID.rawValue }?.revealState ?? .undiscovered
    }

    // MARK: Plays

    func play(_ card: CardID) { mutate { try $0.play(card) } }
    func setPrayer(_ prayerID: PrayerID, lit: Bool) { mutate { try $0.setPrayer(prayerID, lit: lit) } }
    func endTurn() { mutate { try $0.endTurn() } }
    func flee() { mutate { try $0.flee() } }

    private func mutate(_ body: (inout FightSession) throws -> Void) {
        guard case .fighting(var session) = phase else { return }
        let before = session
        do {
            try body(&session)
        } catch {
            // The screen disables every illegal play; an error here is a race
            // between two taps and the state is unchanged.
            return
        }
        phase = .fighting(session)
        finished?.save(FinishedFight(fightID: session.fightID, plays: session.state.plays))
        sendPlays()
        if session.isOver {
            isPlayingOut = true
            let ending = FightPassage(from: before, to: session).seconds
            Task {
                try? await Task.sleep(for: .seconds(ending))
                isPlayingOut = false
            }
            Task { await submit(session) }
        }
    }

    /// Sends the server what it does not hold yet, one request at a time. With
    /// no answer the plays wait here, and go with the next one.
    private func sendPlays() {
        guard !isDemo, sending == nil else { return }
        sending = Task {
            defer { sending = nil }
            while case .fighting(let session) = phase, held.plays < session.state.plays.count {
                do {
                    try await keep(session)
                } catch {
                    guard case .fighting(let now) = phase, now.fightID == session.fightID, Self.isFinal(error) else { return }
                    finished?.clear()
                    phase = .failed(message(for: error))
                    return
                }
            }
        }
    }

    private func keep(_ session: FightSession) async throws {
        let plays = session.state.plays
        try await client().keepFightPlays(fightID: session.fightID, plays: plays)
        if held.fightID == session.fightID { held.plays = plays.count }
    }

    // MARK: Ending

    private func submit(_ session: FightSession) async {
        if isDemo {
            phase = .ended(session, nil)
            return
        }
        phase = .submitting(session)
        do {
            guard let request = try session.submitRequest() else { return }
            await sending?.value
            if held.plays < request.plays.count { try await keep(session) }
            let result = try await client().submitFight(
                fightID: session.fightID, plays: request.plays, fingerprint: request.fingerprint
            )
            // Left while it was being sent, what is kept is now another player's.
            guard case .submitting = phase else { return }
            finished?.clear()
            phase = .ended(session, result)
        } catch {
            guard case .submitting = phase else { return }
            if Self.isFinal(error) { finished?.clear() }
            // Some are missing after all, so the next try sends every one.
            if error as? SkillsAPIError == .stale { held.plays = 0 }
            phase = .submitFailed(session, message(for: error))
        }
    }

    /// The server has read this fight and will never take it, so it is not sent for ever.
    private static func isFinal(_ error: any Error) -> Bool {
        if error is FightNotRecorded || error is FightPlaysNotKept { return true }
        return switch error as? SkillsAPIError {
        case .conflict?, .replayMismatch?, .fightRetired?, .server(status: 404)?: true
        default: false
        }
    }

    func retrySubmit() {
        guard case .submitFailed(let session, _) = phase else { return }
        Task { await submit(session) }
    }

    func dismissEnding() {
        switch phase {
        case .ended, .submitFailed, .failed: phase = .idle
        default: break
        }
    }

    // MARK: Client

    private func client() throws -> SkillsAPIClient {
        guard let makeClient else { throw SkillsAPIError.writeNotConfigured }
        return try makeClient()
    }

    private func message(for error: Error) -> String {
        if let apiError = error as? SkillsAPIError {
            if apiError == .conflict { return "This fight has already been played." }
            if apiError == .stale { return FightCopy.playsMissing }
            return apiError.errorDescription ?? "Something went wrong."
        }
        return error.localizedDescription
    }
}
