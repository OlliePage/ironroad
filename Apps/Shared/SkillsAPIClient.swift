import IronroadCore
import Foundation

enum SkillsAPIError: Error, LocalizedError, Equatable {
    case notConfigured
    case writeNotConfigured
    case unauthorised
    case conflict
    case stale
    case invalidRequest
    case server(status: Int)
    case transport
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            "Add an HTTPS server address and access key in the iPhone app's Settings."
        case .writeNotConfigured:
            "Add the separate app write key in Settings to use Energy and equipment actions."
        case .unauthorised:
            "The server rejected the access key. Check it in Settings."
        case .conflict:
            "This Energy XP result conflicts with an outcome already stored by the server."
        case .stale:
            "Energy changed while XP was being finalized. Refreshing will safely retry it."
        case .invalidRequest:
            "The server rejected an invalid Energy XP claim. No XP adjustment was applied."
        case .server(let status):
            "The server returned an error (HTTP \(status))."
        case .transport:
            "Couldn't reach the server."
        case .malformedResponse:
            "The server's response couldn't be read."
        }
    }
}

struct SkillsAPIClient: Sendable {
    private let baseURL: URL
    private let readKey: String
    private let appWriteKey: String?
    private let session: URLSession

    init(
        baseURL: URL,
        readKey: String,
        appWriteKey: String? = nil,
        session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.readKey = readKey
        self.appWriteKey = appWriteKey
        self.session = session
    }

    func skills() async throws -> SkillsPayload {
        try await get(
            baseURL.appendingPathComponent("skills"),
            as: SkillsPayload.self
        )
    }

    func workouts() async throws -> WorkoutListPayload {
        try await get(
            baseURL.appendingPathComponent("workouts"),
            as: WorkoutListPayload.self
        )
    }

    func workout(id: String) async throws -> WorkoutDetailPayload {
        try await get(
            baseURL
                .appendingPathComponent("workouts")
                .appendingPathComponent(id),
            as: WorkoutDetailPayload.self
        )
    }

    func ledger(for skill: Skill) async throws -> SkillLedgerPayload {
        try await get(
            baseURL
                .appendingPathComponent("skills")
                .appendingPathComponent(skill.rawValue)
                .appendingPathComponent("ledger")
                .appending(queryItems: [
                    URLQueryItem(name: "limit", value: "100")
                ]),
            as: SkillLedgerPayload.self
        )
    }

    func equipment() async throws -> EquipmentStatePayload {
        try await get(
            baseURL.appendingPathComponent("equipment"),
            as: EquipmentStatePayload.self
        )
    }

    func updateEquipment(
        slot: EquipmentSlot,
        itemID: EquipmentItemID?
    ) async throws -> EquipmentStatePayload {
        guard let appWriteKey,
              !appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SkillsAPIError.writeNotConfigured }
        let url = baseURL
            .appendingPathComponent("equipment")
            .appendingPathComponent("slots")
            .appendingPathComponent(slot.rawValue)
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(appWriteKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        request.httpBody = try JSONEncoder().encode(
            EquipmentSlotUpdateRequest(itemID: itemID)
        )
        return try await send(request, as: EquipmentStatePayload.self)
    }

    func recoveryEnergyWorkoutDebits(
        after sequence: Int64,
        limit: Int = 50
    ) async throws -> RecoveryEnergyWorkoutDebitPagePayload {
        try await get(
            baseURL
                .appendingPathComponent("energy")
                .appendingPathComponent("workout-debits")
                .appending(queryItems: [
                    URLQueryItem(name: "after", value: String(sequence)),
                    URLQueryItem(name: "limit", value: String(limit))
                ]),
            as: RecoveryEnergyWorkoutDebitPagePayload.self
        )
    }

    func recoveryEnergyXPChallenges() async throws
        -> RecoveryEnergyXPChallengeListPayload {
        try await get(
            baseURL
                .appendingPathComponent("energy")
                .appendingPathComponent("xp-challenges"),
            as: RecoveryEnergyXPChallengeListPayload.self
        )
    }

    func applyRecoveryEnergyXP(
        _ queuedRequest: RecoveryEnergyXPOutboxRequest
    ) async throws -> RecoveryEnergyXPOutcomePayload {
        guard let appWriteKey,
              !appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SkillsAPIError.writeNotConfigured }
        let queuedRequest = try queuedRequest.validated()
        let attestation = queuedRequest.attestation
        let url = baseURL
            .appendingPathComponent("energy")
            .appendingPathComponent("workouts")
            .appendingPathComponent(attestation.workoutID)
            .appendingPathComponent("xp-finalisation")
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(appWriteKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        // Never re-encode a durable mutation. A prior response may have been
        // lost after server commit, so retries must use the byte-identical body.
        request.httpBody = queuedRequest.body
        let outcome = try await send(
            request,
            as: RecoveryEnergyXPOutcomePayload.self
        )
        return try outcome.validated()
    }

    private func get<Value: Decodable & Sendable>(
        _ url: URL,
        as type: Value.Type
    ) async throws -> Value {
        var request = URLRequest(url: url)
        // Challenge/cursor reads are synchronization facts. A URL cache must
        // never replay an already-finalized challenge or an old high-water.
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(readKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        return try await send(request, as: type)
    }

    private func send<Value: Decodable & Sendable>(
        _ request: URLRequest,
        as type: Value.Type
    ) async throws -> Value {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            // Transport errors can include request descriptions. Do not retain
            // arbitrary provider text beside credential-bearing requests.
            throw SkillsAPIError.transport
        }

        guard let http = response as? HTTPURLResponse else {
            throw SkillsAPIError.malformedResponse
        }

        switch http.statusCode {
        case 200..<300:
            break
        case 400:
            throw SkillsAPIError.invalidRequest
        case 401, 403:
            throw SkillsAPIError.unauthorised
        case 409:
            throw SkillsAPIError.conflict
        case 412:
            throw SkillsAPIError.stale
        default:
            throw SkillsAPIError.server(status: http.statusCode)
        }

        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw SkillsAPIError.malformedResponse
        }
    }
}
