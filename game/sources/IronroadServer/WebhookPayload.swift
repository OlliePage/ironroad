import Foundation

/// The workout ID carried by a Hevy workout-completion webhook.
///
/// The real shape, confirmed against the Hevy developer settings page:
///
/// ```json
/// { "workoutId": "f1085cdb-32b2-4003-967d-53a3af8eaecb" }
/// ```
///
/// `topLevelWorkoutID` is therefore the known-good path and is tried first.
/// The remaining shapes are kept as fallbacks rather than deleted: the
/// payload is not part of the published API documentation, which carries no
/// webhook schema at all, so Hevy can change it without a version bump. A
/// fallback that never fires costs nothing; a session dropped at ingest is
/// never revisited, because XP is append-only.
///
/// The raw body is archived regardless, so a payload this does not understand
/// is recoverable rather than lost.
public struct WebhookPayload: Sendable, Equatable {
    public let workoutID: String
    public let matchedShape: Shape

    public enum Shape: String, Sendable, Equatable {
        /// `{"id": "..."}`
        case topLevelID
        /// `{"workoutId": "..."}` or `{"workout_id": "..."}`
        case topLevelWorkoutID
        /// `{"payload": {"workoutId": "..."}}`
        case nestedPayload
        /// `{"data": {"id": "..."}}`
        case nestedData
        /// `{"workout": {"id": "..."}}`
        case nestedWorkout
    }

    public init(workoutID: String, matchedShape: Shape) {
        self.workoutID = workoutID
        self.matchedShape = matchedShape
    }
}

public enum WebhookPayloadError: Error, Equatable, CustomStringConvertible {
    case notJSON
    case noWorkoutIdentifier(keysSeen: [String])

    public var description: String {
        switch self {
        case .notJSON:
            "Webhook body was not JSON."
        case .noWorkoutIdentifier(let keys):
            "Webhook body contained no recognisable workout ID. Top-level keys: \(keys.joined(separator: ", ")). The raw body has been archived — pin the decoder to the real shape."
        }
    }
}

extension WebhookPayload {

    /// Try each known shape in order of likelihood.
    ///
    /// Deliberately not a `Codable` conformance: the point is to try several
    /// shapes and report which matched, so an unexpected payload produces a
    /// diagnosable error rather than a decode failure with no detail.
    public static func decode(from data: Data) throws -> WebhookPayload {
        guard
            let object = try? JSONSerialization.jsonObject(with: data),
            let root = object as? [String: Any]
        else {
            throw WebhookPayloadError.notJSON
        }

        // A UUID-shaped string is a stronger signal than key name alone, but
        // Hevy IDs are not guaranteed to be UUIDs, so any non-empty string in
        // a plausibly-named key is accepted.
        func string(_ value: Any?) -> String? {
            guard let string = value as? String, !string.isEmpty else { return nil }
            return string
        }

        func nested(_ key: String) -> [String: Any]? {
            root[key] as? [String: Any]
        }

        if let id = string(root["workoutId"]) ?? string(root["workout_id"]) {
            return WebhookPayload(workoutID: id, matchedShape: .topLevelWorkoutID)
        }

        if let payload = nested("payload"),
           let id = string(payload["workoutId"])
            ?? string(payload["workout_id"])
            ?? string(payload["id"]) {
            return WebhookPayload(workoutID: id, matchedShape: .nestedPayload)
        }

        if let workout = nested("workout"), let id = string(workout["id"]) {
            return WebhookPayload(workoutID: id, matchedShape: .nestedWorkout)
        }

        if let dataObject = nested("data"),
           let id = string(dataObject["id"]) ?? string(dataObject["workoutId"]) {
            return WebhookPayload(workoutID: id, matchedShape: .nestedData)
        }

        // Checked last: a bare `id` is the weakest signal, since it could be
        // an event ID rather than a workout ID.
        if let id = string(root["id"]) {
            return WebhookPayload(workoutID: id, matchedShape: .topLevelID)
        }

        throw WebhookPayloadError.noWorkoutIdentifier(keysSeen: root.keys.sorted())
    }
}
