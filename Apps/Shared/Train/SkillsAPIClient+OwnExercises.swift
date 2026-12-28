import Foundation
import IronroadCore

/// Why the server would not keep an exercise the player made.
enum OwnExerciseRefusal: Error, Equatable, Sendable {
    /// What it counts was changed, which nothing on this phone lets anybody do.
    case countedIsFixed
    /// The player has as many of their own as one may keep.
    case tooMany
    /// The name of the field the server would not have, where it gave one.
    case invalid(reason: String?)
}

/// The exercises a player made. Sending one again, after an answer that was
/// lost or after it was removed, is the same `PUT`.
extension SkillsAPIClient {
    /// Gives back what the server now has. Throws `OwnExerciseRefusal`.
    func saveOwnExercise(_ exercise: OwnExercise) async throws -> OwnExercise {
        let (status, data) = try await send(writeRequest(path: ["train", "exercises", exercise.id], method: "PUT",
                                                         body: OwnExercisePayload(exercise: exercise)))
        guard (200..<300).contains(status) else { throw Self.ownExerciseFailure(status, data) }
        do { return try APIJSONCoding.decode(OwnExercisePayload.self, from: data).exercise } catch { throw SkillsAPIError.malformedResponse }
    }

    /// One the server does not have is no error.
    func removeOwnExercise(id: String) async throws {
        let (status, data) = try await send(writeRequest(path: ["train", "exercises", id], method: "DELETE", body: nil as OwnExercisePayload?))
        // A 404 without its code comes from a server that is older than this route.
        guard !(200..<300).contains(status), !(status == 404 && Self.refusal(data)?.code == "exercise_not_found") else { return }
        throw Self.ownExerciseFailure(status, data)
    }

    private struct Refusal: Decodable { let code: String, reason: String? }

    private static func refusal(_ data: Data) -> Refusal? {
        struct Envelope: Decodable { let error: Refusal }
        return (try? JSONDecoder().decode(Envelope.self, from: data))?.error
    }

    private static func ownExerciseFailure(_ status: Int, _ data: Data) -> any Error {
        let refusal = refusal(data)
        return switch (status, refusal?.code) {
        case (409, "counted_is_fixed"): OwnExerciseRefusal.countedIsFixed
        case (409, "too_many_exercises"): OwnExerciseRefusal.tooMany
        case (400, _), (413, _): OwnExerciseRefusal.invalid(reason: refusal?.reason)
        case (401, _), (403, _): SkillsAPIError.unauthorised
        default: SkillsAPIError.server(status: status)
        }
    }
}
