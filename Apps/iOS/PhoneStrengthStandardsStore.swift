import Combine
import Foundation
import IronroadCore

/// A dated in-memory read. Identity checks hide another account's response
/// immediately, even before a configuration observation or refresh runs.
@MainActor
final class PhoneStrengthStandardsStore: ObservableObject {
    typealias Fetch = @Sendable (URL, String) async throws -> StrengthStandardsPayload
    private struct Snapshot {
        let identity: ReadRequestIdentity
        let report: StrengthStandardsPayload
        let readAt: Date
    }
    private struct Failure {
        let identity: ReadRequestIdentity
        let message: String
    }
    @Published private var snapshot: Snapshot?
    @Published private var failure: Failure?
    @Published private var loadingIdentity: ReadRequestIdentity?
    private let settings: ConnectionSettings
    private let fetch: Fetch
    private let now: @Sendable () -> Date
    private var generation = 0
    private var observation: AnyCancellable?

    init(settings: ConnectionSettings, fetch: Fetch? = nil,
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.settings = settings
        self.fetch = fetch ?? { url, key in
            try await SkillsAPIClient(baseURL: url, readKey: key).strengthStandards()
        }
        self.now = now
        observation = settings.$configurationVersion.dropFirst().sink { [weak self] _ in
            guard let self else { return }
            self.generation &+= 1
            self.snapshot = nil
            self.failure = nil
            self.loadingIdentity = nil
        }
    }

    private var identity: ReadRequestIdentity { .current(settings) }
    var configurationVersion: Int { settings.configurationVersion }
    var isConfigured: Bool { settings.configuration != nil }
    var report: StrengthStandardsPayload? { snapshot?.identity == identity ? snapshot?.report : nil }
    var refreshedAt: Date? { snapshot?.identity == identity ? snapshot?.readAt : nil }
    var errorMessage: String? { failure?.identity == identity ? failure?.message : nil }
    var isLoading: Bool { loadingIdentity == identity }

    func refresh() async {
        guard !Task.isCancelled, let connection = settings.configuration else { return }
        generation &+= 1
        let owner = generation
        let requestedIdentity = identity
        loadingIdentity = requestedIdentity
        failure = nil
        defer { if generation == owner { loadingIdentity = nil } }
        do {
            let report = try await fetch(connection.url, connection.key)
            guard accepts(owner, requestedIdentity) else { return }
            try StrengthStandardsReadValidation.validate(report)
            snapshot = Snapshot(identity: requestedIdentity, report: report, readAt: now())
        } catch {
            guard accepts(owner, requestedIdentity) else { return }
            let message: String
            switch error {
            case SkillsAPIError.unauthorised:
                message = "Check your connection details in Settings, then try again."
            case SkillsAPIError.server(status: 404):
                message = "Strength standards are not available on this server yet."
            case SkillsAPIError.malformedResponse:
                message = "The strength standards report could not be read. Try again."
            default:
                message = "Strength standards could not be refreshed. Try again."
            }
            failure = Failure(identity: requestedIdentity, message: message)
        }
    }

    private func accepts(_ owner: Int, _ requestedIdentity: ReadRequestIdentity) -> Bool {
        !Task.isCancelled && owner == generation && requestedIdentity == identity && isConfigured
    }
}

/// Presentation reads the server's flags; it never derives or stores awards.
struct PhoneStrengthStandardPresentation {
    enum Status: Equatable { case confirmed, needsVerification, inProgress, noEvidence }
    let standard: StrengthStandardPayload
    init(_ standard: StrengthStandardPayload) { self.standard = standard }
    var status: Status {
        if standard.awarded { return .confirmed }
        if standard.achieved { return .needsVerification }
        return standard.bestLift == nil ? .noEvidence : .inProgress
    }
    var requiresBodyMass: Bool { standard.ratio != nil }
    var progressFraction: Double { min(1, max(0, standard.progress)) }
    /// Why sets of this movement on other equipment did not count (audit F48).
    var exclusionText: String? { standard.exclusionText }
    var statusText: String {
        switch status {
        case .confirmed: "Confirmed"
        case .needsVerification: "Needs body-mass verification"
        case .inProgress: "In progress"
        case .noEvidence: standard.noAssessedLiftText
        }
    }
}
