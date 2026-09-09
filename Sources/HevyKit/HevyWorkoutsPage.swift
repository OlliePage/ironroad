import Foundation

/// The workouts endpoint has a stricter envelope than the compatibility
/// decoder used by the other list endpoints: an empty page completes import
/// discovery, so malformed data must never become an empty list.
struct HevyWorkoutsPage: Decodable, Sendable {
    let value: HevyPage<HevyWorkout>

    private enum CodingKeys: String, CodingKey {
        case page
        case pageCount = "page_count"
        case workouts
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let page = try container.decode(Int.self, forKey: .page)
        let pageCount = try container.decode(Int.self, forKey: .pageCount)
        let workouts = try container.decode([HevyWorkout].self, forKey: .workouts)

        guard page > 0 else {
            throw DecodingError.dataCorruptedError(
                forKey: .page, in: container,
                debugDescription: "A workouts page number must be positive."
            )
        }
        guard pageCount >= 0 else {
            throw DecodingError.dataCorruptedError(
                forKey: .pageCount, in: container,
                debugDescription: "A workouts page count cannot be negative."
            )
        }
        guard workouts.count <= 10 else {
            throw DecodingError.dataCorruptedError(
                forKey: .workouts, in: container,
                debugDescription: "The workouts endpoint permits at most ten entries per page."
            )
        }
        // A source deletion can make an already-requested page fall beyond
        // the new count. Preserve an explicit empty response so discovery
        // can finish or restart its scan instead of retrying that page forever.
        guard workouts.isEmpty || page <= pageCount else {
            throw DecodingError.dataCorruptedError(
                forKey: .pageCount, in: container,
                debugDescription: "A nonempty workouts page must be within its page count."
            )
        }

        value = HevyPage(page: page, pageCount: pageCount, items: workouts)
    }
}
