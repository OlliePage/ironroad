import Foundation
import IronroadCore

enum DecayPauseClientError: Error, LocalizedError, Equatable {
    case readNotConfigured, writeNotConfigured, invalidConfiguration
    case unauthorised, unavailable, allowanceExhausted, malformedResponse, transport, payloadTooLarge

    var errorDescription: String? {
        switch self {
        case .readNotConfigured: "Connect Ironroad in Settings to read Atrophy's pause."
        case .writeNotConfigured: "Save an app write key in Settings to pause decay."
        case .invalidConfiguration: "Check the saved server connection in Settings."
        case .unauthorised: "The server rejected this connection. Check the saved keys in Settings."
        case .unavailable: "Decay pause is unavailable on this server. Try again later."
        case .allowanceExhausted: "No pause allowance remains this year."
        case .malformedResponse: "The server's reply could not confirm the pause state."
        case .transport: "Couldn't reach the server. Try again."
        case .payloadTooLarge: "The server's response was too large."
        }
    }
}

protocol DecayPauseAPI: Sendable {
    func state() async throws -> DecayPauseStatePayload
    func start() async throws -> DecayPauseStatePayload
    func end() async throws -> DecayPauseStatePayload
}

struct DecayPauseClient: DecayPauseAPI, Sendable {
    let baseURL: URL
    let readKey: String
    let appWriteKey: String?
    let transport: WorkoutOutcomeHTTPTransport

    init(baseURL: URL, readKey: String, appWriteKey: String? = nil,
         transport: WorkoutOutcomeHTTPTransport = .init()) {
        self.baseURL = baseURL
        self.readKey = readKey
        self.appWriteKey = appWriteKey
        self.transport = transport
    }

    func state() async throws -> DecayPauseStatePayload {
        try await fetch(request(key: readKey, path: ["decay", "pause"], method: "GET"))
    }

    func start() async throws -> DecayPauseStatePayload {
        try await fetch(request(key: appWriteKey, path: ["decay", "pause"], method: "POST"))
    }

    func end() async throws -> DecayPauseStatePayload {
        try await fetch(request(key: appWriteKey, path: ["decay", "pause", "end"], method: "POST"))
    }

    private func fetch(_ request: URLRequest) async throws -> DecayPauseStatePayload {
        let data = try await response(for: request)
        do {
            let value = try APIJSONCoding.decode(DecayPauseStatePayload.self, from: data)
            try DecayPausePayloadValidation.state(value)
            return value
        } catch { throw DecayPauseClientError.malformedResponse }
    }

    private func request(key: String?, path: [String], method: String) throws -> URLRequest {
        guard let key, !key.isEmpty, key == key.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw method == "GET" ? DecayPauseClientError.readNotConfigured : .writeNotConfigured
        }
        guard baseURL.scheme?.lowercased() == "https", baseURL.host?.isEmpty == false,
              baseURL.user == nil, baseURL.password == nil, baseURL.query == nil,
              baseURL.fragment == nil else { throw DecayPauseClientError.invalidConfiguration }
        var request = URLRequest(url: path.reduce(baseURL) { $0.appendingPathComponent($1) })
        request.httpMethod = method
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func response(for request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do { (data, response) = try await transport.data(for: request) }
        catch { throw DecayPauseClientError.transport }
        guard data.count <= 32 * 1_024 else { throw DecayPauseClientError.payloadTooLarge }
        guard let http = response as? HTTPURLResponse, let url = http.url,
              url.scheme?.lowercased() == "https", url.host?.lowercased() == baseURL.host?.lowercased(),
              (url.port ?? 443) == (baseURL.port ?? 443) else { throw DecayPauseClientError.malformedResponse }
        switch http.statusCode {
        case 200: return data
        case 401, 403: throw DecayPauseClientError.unauthorised
        case 409: throw DecayPauseClientError.allowanceExhausted
        case 413: throw DecayPauseClientError.payloadTooLarge
        default: throw DecayPauseClientError.unavailable
        }
    }
}

enum DecayPausePayloadValidation {
    static func state(_ value: DecayPauseStatePayload) throws {
        guard value.allowanceSeconds.isFinite, value.allowanceSeconds >= 0,
              value.remainingSeconds.isFinite, value.remainingSeconds >= 0,
              value.remainingSeconds <= value.allowanceSeconds else {
            throw DecayPauseClientError.malformedResponse
        }
        if let active = value.active {
            guard !active.pauseID.isEmpty else { throw DecayPauseClientError.malformedResponse }
            if let endsByAllowanceAt = active.endsByAllowanceAt {
                guard endsByAllowanceAt >= active.startedAt else { throw DecayPauseClientError.malformedResponse }
            }
        }
        for summary in value.pausesThisYear {
            if let endedAt = summary.endedAt {
                guard endedAt >= summary.startedAt else { throw DecayPauseClientError.malformedResponse }
            }
        }
    }
}

extension ReadSnapshotCache where Value == DecayPauseStatePayload {
    static func decayPause(rootURL: URL? = nil) -> Self {
        .init(kind: "decay-pause", rootURL: rootURL, validate: DecayPausePayloadValidation.state)
    }
}
