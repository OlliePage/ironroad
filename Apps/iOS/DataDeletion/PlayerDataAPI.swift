import Foundation
import IronroadCore

/// `/weigh-ins` and `/my-data`. A refusal is a `PlayerDataRefusal`.
protocol PlayerDataAPI: Sendable {
    func weighIns() async throws -> WeighInsPayload
    func deletionPreview(of target: PlayerDataTarget) async throws -> PlayerDataDeletionPayload
    func delete(_ target: PlayerDataTarget, stamp: String) async throws -> PlayerDataDeletionPayload
}

extension SkillsAPIClient: PlayerDataAPI {
    func weighIns() async throws -> WeighInsPayload {
        try await sendAPI(readRequest(path: ["weigh-ins"]), as: WeighInsPayload.self)
    }

    func deletionPreview(of target: PlayerDataTarget) async throws -> PlayerDataDeletionPayload {
        try await answer(to: readRequest(path: ["my-data"] + target.path))
    }

    func delete(_ target: PlayerDataTarget, stamp: String) async throws -> PlayerDataDeletionPayload {
        var request = try writeRequest(path: ["my-data"] + target.path, method: "DELETE", body: nil as PlayerDataDeletionPayload?)
        request.url?.append(queryItems: [URLQueryItem(name: "stamp", value: stamp)])
        return try await answer(to: request)
    }

    private struct RefusalEnvelope: Decodable {
        struct Body: Decodable { let code: String }
        let error: Body
    }

    private func answer(to request: URLRequest) async throws -> PlayerDataDeletionPayload {
        var request = request
        // The server works the player's whole history out again before it answers.
        request.timeoutInterval = 90
        let data: Data, response: URLResponse
        do { (data, response) = try await transport(request) } catch { throw SkillsAPIError.transport }
        guard let http = response as? HTTPURLResponse else { throw SkillsAPIError.malformedResponse }
        switch http.statusCode {
        case 200..<300: break
        case 401, 403: throw SkillsAPIError.unauthorised
        default:
            if let code = (try? JSONDecoder().decode(RefusalEnvelope.self, from: data))?.error.code,
               let refusal = PlayerDataRefusal(rawValue: code) { throw refusal }
            throw SkillsAPIError.server(status: http.statusCode)
        }
        do { return try APIJSONCoding.decode(PlayerDataDeletionPayload.self, from: data) } catch { throw SkillsAPIError.malformedResponse }
    }
}
