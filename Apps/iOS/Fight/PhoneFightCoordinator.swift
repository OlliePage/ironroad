import Foundation
import IronroadCore

/// Owns the fight's phase and its two network calls: open, then submit.
/// Everything in between is `FightSession`, offline.
@MainActor
final class PhoneFightCoordinator: ObservableObject {
    enum Phase: Equatable {
        case idle
        case opening(speciesID: String)
        case encounter(FightTicketPayload, RevealState)
        case fighting(FightSession)
        case submitting(FightSession)
        case submitFailed(FightSession, String)
        /// A nil result is the demo: the fight was local and nothing was recorded.
        case ended(FightSession, FightResultPayload?)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle

    private let settings: ConnectionSettings?
    private let isDemo: Bool

    init(settings: ConnectionSettings) {
        self.settings = settings
        isDemo = false
    }

    private init(demo session: FightSession) {
        settings = nil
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

    func beginEncounter(speciesID: String) async {
        guard case .idle = phase else { return }
        phase = .opening(speciesID: speciesID)
        do {
            let client = try client()
            let ticket = try await client.openFight(speciesID: speciesID)
            let reveal = (try? await client.fightRecords())?
                .records.first { $0.speciesID == speciesID }?.revealState ?? .undiscovered
            guard case .opening = phase else { return }
            phase = .encounter(ticket, reveal)
        } catch {
            phase = .failed(message(for: error))
        }
    }

    func fight() {
        guard case .encounter(let ticket, let reveal) = phase else { return }
        do {
            let session = try FightSession(ticket: ticket, revealState: reveal)
            phase = .fighting(session)
        } catch {
            phase = .failed(message(for: error))
        }
    }

    func cancelEncounter() {
        if case .encounter = phase { phase = .idle }
        if case .failed = phase { phase = .idle }
    }

    // MARK: Plays

    func play(_ card: CardID) { mutate { try $0.play(card) } }
    func setPrayer(_ prayerID: PrayerID, lit: Bool) { mutate { try $0.setPrayer(prayerID, lit: lit) } }
    func endTurn() { mutate { try $0.endTurn() } }
    func flee() { mutate { try $0.flee() } }

    private func mutate(_ body: (inout FightSession) throws -> Void) {
        guard case .fighting(var session) = phase else { return }
        do {
            try body(&session)
        } catch {
            // The screen disables every illegal play; an error here is a race
            // between two taps and the state is unchanged.
            return
        }
        phase = .fighting(session)
        if session.isOver {
            Task { await submit(session) }
        }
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
            let result = try await client().submitFight(
                fightID: session.fightID, plays: request.plays, fingerprint: request.fingerprint
            )
            phase = .ended(session, result)
        } catch {
            phase = .submitFailed(session, message(for: error))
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
        guard let settings,
              let read = settings.configuration,
              let write = settings.writeConfiguration,
              write.url == read.url
        else { throw SkillsAPIError.writeNotConfigured }
        return SkillsAPIClient(baseURL: read.url, readKey: read.key, appWriteKey: write.key)
    }

    private func message(for error: Error) -> String {
        if let apiError = error as? SkillsAPIError {
            if apiError == .conflict { return "This fight has already been played." }
            return apiError.errorDescription ?? "Something went wrong."
        }
        return error.localizedDescription
    }
}
