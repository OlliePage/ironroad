import Foundation
import IronroadCore

/// Another device has changed the routine since this one last had it.
struct RoutineChangedElsewhere: Error {
    let routine: RoutineDocument
}

/// The server will not keep the routine as it is.
struct RoutineRefused: Error {}

/// The player's own routines. A 404 without its code comes from a server that
/// is older than these routes, so it is no answer about the routine.
extension SkillsAPIClient {
    /// Gives back the revision the server now has. Throws
    /// `RoutineChangedElsewhere`, `RoutineRefused` or `XPForecastRoutineIsGone`.
    func saveRoutine(_ routine: RoutineDocument, baseRevision: Int) async throws -> Int {
        try await answer(["train", "routines", routine.id], "PUT", RoutineSaveRequest(baseRevision: baseRevision, routine: routine)).revision
    }

    /// One already deleted is no error.
    func deleteRoutine(id: String) async throws {
        let request = try writeRequest(path: ["train", "routines", id], method: "DELETE", body: nil as RoutineSaveRequest?)
        let (status, data) = try await send(request)
        guard !(200..<300).contains(status) else { return }
        do { throw Self.failure(status, data) } catch is XPForecastRoutineIsGone {}
    }

    func restoreRoutine(id: String) async throws -> RoutineDocument {
        try await answer(["train", "routines", id, "restore"], "POST", nil)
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
        case (400, _), (409, _), (413, _): return RoutineRefused()
        case (401, _), (403, _): return SkillsAPIError.unauthorised
        default: return SkillsAPIError.server(status: status)
        }
    }
}
