import Foundation
import IronroadCore

/// Another device has changed the routine since this one last had it.
struct RoutineChangedElsewhere: Error {
    let routine: RoutineDocument
}

/// The server will not keep the routine as it is.
struct RoutineRefused: Error {}

/// Changing the player's routines. A 404 without its code comes from a server that
/// is older than these routes, so it is no answer about the routine.
extension SkillsAPIClient {
    /// Gives back the revision the server now has. Throws
    /// `RoutineChangedElsewhere`, `RoutineRefused` or `XPForecastRoutineIsGone`.
    func saveRoutine(_ routine: RoutineDocument, baseRevision: Int) async throws -> Int {
        try await answer(["train", "routines", routine.id], "PUT", RoutineSaveRequest(baseRevision: baseRevision, routine: routine)).revision
    }

    /// With the one of Hevy's that it stands over. One already deleted is no error.
    func deleteRoutine(id: String) async throws {
        var request = try writeRequest(path: ["train", "routines", id], method: "DELETE", body: nil as RoutineSaveRequest?)
        request.url = request.url?.appending(queryItems: [URLQueryItem(name: "hevys", value: "true")])
        let (status, data) = try await send(request)
        guard !(200..<300).contains(status) else { return }
        do { throw Self.failure(status, data) } catch is XPForecastRoutineIsGone {}
    }

    func restoreRoutine(id: String) async throws -> RoutineDocument {
        try await answer(["train", "routines", id, "restore"], "POST", nil)
    }

    /// Any routine, by any ID it goes by. Gives back where it is now: nil is in no folder.
    func moveRoutine(id: String, to place: RoutineMoveRequest.Place) async throws -> RoutineFolder? {
        let (status, data) = try await send(writeRequest(path: ["train", "routines", id, "folder"], method: "PUT", body: RoutineMoveRequest(place: place)))
        guard (200..<300).contains(status) else { throw Self.failure(status, data) }
        do { return try APIJSONCoding.decode(RoutineMovedPayload.self, from: data).folder } catch { throw SkillsAPIError.malformedResponse }
    }

    /// Hevy's newer version of a routine the player has changed too. Throws
    /// `XPForecastRoutineIsGone` when none waits.
    func hevysVersion(id: String, energy: RecoveryEnergyXPTier?) async throws -> HevyVersionPayload {
        var request = readRequest(path: ["train", "routines", id, "hevy"])
        if let energy { request.url = request.url?.appending(queryItems: [URLQueryItem(name: "energy", value: energy.rawValue)]) }
        let (status, data) = try await send(request)
        guard (200..<300).contains(status) else { throw Self.failure(status, data) }
        do { return try APIJSONCoding.decode(HevyVersionPayload.self, from: data) } catch { throw SkillsAPIError.malformedResponse }
    }

    /// Throws `RoutineRefused` when Hevy's has changed again since it was read.
    func answerHevy(id: String, takes: Bool, revision: String) async throws {
        let (status, data) = try await send(writeRequest(path: ["train", "routines", id, "hevy"], method: "PUT",
                                                         body: HevyVersionAnswer(takes: takes, revision: revision)))
        guard (200..<300).contains(status) else { throw Self.failure(status, data) }
    }

    private func answer(_ path: [String], _ method: String, _ body: RoutineSaveRequest?) async throws -> RoutineDocument {
        let (status, data) = try await send(writeRequest(path: path, method: method, body: body))
        guard (200..<300).contains(status) else { throw Self.failure(status, data) }
        do { return try APIJSONCoding.decode(RoutinePayload.self, from: data).routine } catch { throw SkillsAPIError.malformedResponse }
    }

    private func send(_ request: URLRequest) async throws -> (Int, Data) {
        let data: Data, response: URLResponse
        do { (data, response) = try await transport(request) } catch { throw SkillsAPIError.transport }
        guard let http = response as? HTTPURLResponse else { throw SkillsAPIError.malformedResponse }
        return (http.statusCode, data)
    }

    private static func failure(_ status: Int, _ data: Data) -> any Error {
        struct Envelope: Decodable { struct Failure: Decodable { let code: String }; let error: Failure }
        if status == 409, let changed = try? APIJSONCoding.decode(RoutineChangedPayload.self, from: data) {
            return RoutineChangedElsewhere(routine: changed.routine)
        }
        switch (status, (try? JSONDecoder().decode(Envelope.self, from: data))?.error.code) {
        case (404, "routine_not_found"): return XPForecastRoutineIsGone()
        case (400, _), (404, "folder_not_found"), (409, _), (413, _): return RoutineRefused()
        case (401, _), (403, _): return SkillsAPIError.unauthorised
        default: return SkillsAPIError.server(status: status)
        }
    }
}
