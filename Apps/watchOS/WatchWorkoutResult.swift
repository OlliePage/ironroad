import Foundation
import IronroadCore

/// The result that one workout or outing came to, asked for by itself. The
/// server lists the unread ones oldest first and a page at a time, so the one
/// from a minute ago may be on no page the Watch reads.
enum WatchWorkoutResult {
    static func read(_ url: URL, _ readKey: String, _ workoutID: String,
                     send: @escaping SkillsAPIClient.Transport = { try await URLSession.shared.serverData(for: $0) })
        async throws -> ProgressionInboxItem? {
        let workout = try await SkillsAPIClient(baseURL: url, readKey: readKey, transport: send).workout(id: workoutID)
        guard let eventID = workout.resultID else { return nil }
        return try await WorkoutOutcomeClient(baseURL: url, readKey: readKey, transport: .init(send: send)).inboxItem(eventID: eventID)
    }
}
