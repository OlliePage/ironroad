import Combine
import Foundation
import IronroadCore

protocol HevyConnectionAPI: Sendable {
    func hevyConnection() async throws -> HevyConnectionPayload
    func connectHevy(key: String) async throws -> HevyConnectionPayload
    func disconnectHevy() async throws -> HevyConnectionPayload
}

/// Only in the iPhone and iPad app, so a Watch never holds a Hevy key.
extension SkillsAPIClient: HevyConnectionAPI {
    private static let hevyPath = ["hevy", "connection"]

    func hevyConnection() async throws -> HevyConnectionPayload { try await askHevy(readRequest(path: Self.hevyPath)) }

    func connectHevy(key: String) async throws -> HevyConnectionPayload {
        var request = try writeRequest(path: Self.hevyPath, method: "PUT", body: HevyConnectionRequest(key: key))
        // The server asks Hevy before it answers.
        request.timeoutInterval = 45
        return try await askHevy(request)
    }

    func disconnectHevy() async throws -> HevyConnectionPayload {
        try await askHevy(try writeRequest(path: Self.hevyPath, method: "DELETE", body: nil as HevyConnectionRequest?))
    }

    private func askHevy(_ request: URLRequest) async throws -> HevyConnectionPayload {
        let data: Data, response: URLResponse
        do { (data, response) = try await transport(request) } catch { throw SkillsAPIError.transport }
        guard let http = response as? HTTPURLResponse else { throw SkillsAPIError.malformedResponse }
        guard http.statusCode == 200 else {
            struct Envelope: Decodable { struct Failure: Decodable { let code: String }; let error: Failure }
            if let code = (try? JSONDecoder().decode(Envelope.self, from: data))?.error.code,
               let refusal = HevyConnectionRefusal(rawValue: code) { throw HevyConnectionProblem(refusal: refusal) }
            switch http.statusCode {
            case 401: throw SkillsAPIError.unauthorised
            // A server from before players had a Hevy of their own.
            case 404: throw HevyConnectionProblem(refusal: .notTaken)
            default: throw SkillsAPIError.server(status: http.statusCode)
            }
        }
        do { return try APIJSONCoding.decode(HevyConnectionPayload.self, from: data) }
        catch { throw SkillsAPIError.malformedResponse }
    }
}

struct HevyConnectionProblem: Error, Equatable { let refusal: HevyConnectionRefusal }

/// How the player's own Hevy stands, as the server holds it. Nothing here keeps
/// a key: it is sent once and forgotten.
@MainActor
final class PhoneHevyConnectionStore: ObservableObject {
    typealias ClientProvider = @MainActor () -> (any HevyConnectionAPI)?

    enum Outcome: Equatable {
        case connected(HevyConnectionPayload)
        /// Hevy did not take the key, or it is not one.
        case refused
        case failed(String)
    }

    @Published private(set) var payload: HevyConnectionPayload?
    @Published private(set) var isBusy = false
    @Published private(set) var problem: String?
    @Published var asksToRemove = false

    /// Nil where there is nothing to give a key to: the server takes none, has
    /// not said yet, or reads this player's Hevy with a key of its own.
    var state: HevyConnectionPayload.State? {
        switch payload?.known {
        case .notConnected, .connected, .refused: payload?.known
        case .server, nil: nil
        }
    }

    private let settings: ConnectionSettings
    private let clientProvider: ClientProvider
    /// Counts changes of account and everything asked, so an answer that has
    /// been overtaken is dropped.
    private var generation = 0
    private var scope: String
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings, clientProvider: ClientProvider? = nil) {
        self.settings = settings
        self.scope = settings.accountScope
        self.clientProvider = clientProvider ?? {
            guard let connection = settings.configuration else { return nil }
            return SkillsAPIClient(baseURL: connection.url, readKey: connection.key,
                                   appWriteKey: settings.writeConfiguration?.key)
        }
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] _ in
            // Sent before the new value is in place.
            Task { @MainActor in self?.accountDidChange() }
        }
    }

    /// Keeps what it knows when there is no answer.
    func refresh() async {
        guard !isBusy else { return }
        let asked = begin()
        guard let client = clientProvider() else { return }
        do {
            let answer = try await client.hevyConnection()
            if isCurrent(asked) { payload = answer }
        } catch let problem as HevyConnectionProblem where problem.refusal == .notTaken {
            if isCurrent(asked) { payload = nil }
        } catch {}
    }

    @discardableResult
    func connect(key: String) async -> Outcome {
        await change { try await $0.connectHevy(key: key) }
    }

    func saysNothingToPaste() { problem = SettingsCopy.nothingToPaste }

    func remove() async {
        asksToRemove = false
        await change { try await $0.disconnectHevy() }
    }

    @discardableResult
    private func change(_ operation: (any HevyConnectionAPI) async throws -> HevyConnectionPayload) async -> Outcome {
        guard !isBusy else { return .failed(HevyConnectionCopy.connecting) }
        problem = nil
        let asked = begin()
        isBusy = true
        defer { if isCurrent(asked) { isBusy = false } }
        let outcome: Outcome
        do {
            guard let client = clientProvider() else { throw SkillsAPIError.writeNotConfigured }
            let answer = try await operation(client)
            guard isCurrent(asked) else { return .failed(HevyConnectionCopy.noSignal) }
            payload = answer
            return .connected(answer)
        } catch let problem as HevyConnectionProblem {
            outcome = [.notAKey, .refusedByHevy].contains(problem.refusal)
                ? .refused : .failed(HevyConnectionCopy.words(for: problem.refusal))
        } catch SkillsAPIError.writeNotConfigured, SkillsAPIError.unauthorised {
            outcome = .failed(HevyConnectionCopy.signInFirst)
        } catch {
            outcome = .failed(HevyConnectionCopy.noSignal)
        }
        if isCurrent(asked) {
            problem = if case .failed(let words) = outcome { words } else { HevyConnectionCopy.keyRefused }
        }
        return outcome
    }

    private func begin() -> Int {
        accountDidChange()
        generation &+= 1
        return generation
    }

    private func isCurrent(_ asked: Int) -> Bool { generation == asked && scope == settings.accountScope }

    private func accountDidChange() {
        guard scope != settings.accountScope else { return }
        scope = settings.accountScope
        generation &+= 1
        payload = nil
        problem = nil
        isBusy = false
        asksToRemove = false
    }
}
