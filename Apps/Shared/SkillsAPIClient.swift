import FitnessXPCore
import Foundation

enum SkillsAPIError: Error, LocalizedError, Equatable {
    case notConfigured
    case unauthorised
    case server(status: Int)
    case transport(String)
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            "Add an HTTPS server address and access key in the iPhone app's Settings."
        case .unauthorised:
            "The server rejected the access key. Check it in Settings."
        case .server(let status):
            "The server returned an error (HTTP \(status))."
        case .transport(let detail):
            "Couldn't reach the server: \(detail)"
        case .malformedResponse:
            "The server's response couldn't be read."
        }
    }
}

struct SkillsAPIClient: Sendable {
    private let baseURL: URL
    private let readKey: String
    private let session: URLSession

    init(baseURL: URL, readKey: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.readKey = readKey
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

    private func get<Value: Decodable & Sendable>(
        _ url: URL,
        as type: Value.Type
    ) async throws -> Value {
        var request = URLRequest(url: url)
        request.setValue(readKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SkillsAPIError.transport(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw SkillsAPIError.malformedResponse
        }

        switch http.statusCode {
        case 200..<300:
            break
        case 401, 403:
            throw SkillsAPIError.unauthorised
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
