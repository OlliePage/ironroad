import Foundation
import IronroadCore

enum FadingSpeedClientError: Error, LocalizedError, Equatable {
    case readNotConfigured, writeNotConfigured, invalidConfiguration
    case unauthorised, unavailable, malformedResponse, transport

    var errorDescription: String? {
        switch self {
        case .readNotConfigured: "Connect Ironroad in Settings to read your atrophy speed."
        case .writeNotConfigured: ConnectionCopy.needsFullAccess(to: "change how fast skills atrophy")
        case .invalidConfiguration: "Check the saved server connection in Settings."
        case .unauthorised: "The server rejected this connection. Check the saved keys in Settings."
        case .unavailable: "Atrophy speed is unavailable. Try again later."
        case .malformedResponse: "The server's reply could not confirm your atrophy speed."
        case .transport: "Couldn't reach the server. Try again."
        }
    }
}

protocol FadingSpeedAPI: Sendable {
    func speed() async throws -> DecaySpeedPayload
    func choose(_ speed: SkillDecay.Speed) async throws -> DecaySpeedPayload
}

struct FadingSpeedClient: FadingSpeedAPI, Sendable {
    let baseURL: URL
    let readKey: String
    let appWriteKey: String?
    var transport = WorkoutOutcomeHTTPTransport()

    func speed() async throws -> DecaySpeedPayload {
        try await fetch(request(key: readKey, method: "GET"))
    }

    func choose(_ speed: SkillDecay.Speed) async throws -> DecaySpeedPayload {
        var request = try request(key: appWriteKey, method: "PUT")
        request.httpBody = try JSONEncoder().encode(DecaySpeedRequest(speed: speed))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await fetch(request)
    }

    private func request(key: String?, method: String) throws -> URLRequest {
        guard let key, !key.isEmpty, key == key.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw method == "GET" ? FadingSpeedClientError.readNotConfigured : .writeNotConfigured
        }
        guard baseURL.scheme?.lowercased() == "https", baseURL.host?.isEmpty == false,
              baseURL.user == nil, baseURL.password == nil, baseURL.query == nil,
              baseURL.fragment == nil else { throw FadingSpeedClientError.invalidConfiguration }
        var request = URLRequest(url: baseURL.appendingPathComponent("decay").appendingPathComponent("speed"))
        request.httpMethod = method
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func fetch(_ request: URLRequest) async throws -> DecaySpeedPayload {
        let data: Data
        let response: URLResponse
        do { (data, response) = try await transport.data(for: request) }
        catch { throw FadingSpeedClientError.transport }
        guard data.count <= 4_096, let http = response as? HTTPURLResponse, let url = http.url,
              url.scheme?.lowercased() == "https", url.host?.lowercased() == baseURL.host?.lowercased(),
              (url.port ?? 443) == (baseURL.port ?? 443) else { throw FadingSpeedClientError.malformedResponse }
        switch http.statusCode {
        case 200:
            do { return try APIJSONCoding.decode(DecaySpeedPayload.self, from: data) }
            catch { throw FadingSpeedClientError.malformedResponse }
        case 401, 403: throw FadingSpeedClientError.unauthorised
        default: throw FadingSpeedClientError.unavailable
        }
    }
}

extension ReadSnapshotCache where Value == DecaySpeedPayload {
    static func fadingSpeed(rootURL: URL? = nil) -> Self {
        .init(kind: "fading-speed", rootURL: rootURL, validate: { _ in })
    }
}
