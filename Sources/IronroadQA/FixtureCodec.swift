import Foundation
import HevyKit

/// Why `FixtureCodec` could not treat some JSON as a usable fixture.
///
/// Mirrors `WebhookPayloadError`'s shape (`Sources/IronroadServer/WebhookPayload.swift`):
/// unknown *extra* fields are tolerated, because Hevy adds fields without a
/// version bump, but JSON carrying no field this codec recognises at all
/// fails loudly and typed rather than decoding to a workout with every
/// field nil.
public enum FixtureCodecError: Error, Equatable, CustomStringConvertible {
    /// The JSON decoded without error as `HevyWorkout`'s all-optional shape,
    /// but both `id` and `exercises` came back nil. This is what a
    /// mis-wired `capture` or a Hevy **list envelope**
    /// (`{"page":1,"page_count":1,"workouts":[...]}`) decodes to: no error,
    /// no signal, and — left unchecked — a fixture `send` would happily
    /// replay as an empty, scoreable workout.
    case notAWorkout(keysSeen: [String])
    case emptyExerciseTemplateLibrary

    public var description: String {
        switch self {
        case .emptyExerciseTemplateLibrary:
            return "The exercise-template library is empty. Every workout would "
                + "then match no template, score zero XP, and still commit - and "
                + "because XP is append-only that run is terminal and cannot be "
                + "retried. Capture a real library before stashing."
        case .notAWorkout(let keys):
            return "Fixture JSON decoded with no id and no exercises, so it is not a usable "
                + "workout. Top-level keys: \(keys.joined(separator: ", "))."
        }
    }
}

/// The on-disk shape of a captured Hevy workout or exercise-template
/// library, shared by `ironroad-qa capture` (which writes fixtures) and
/// `ironroad-qa send` (which reads them back), so the two commands can never
/// drift on encoding.
///
/// Fixture fidelity is the entire point of the QA rig: a fixture that
/// round-trips into something the scorer treats differently from the live
/// Hevy payload makes every QA result recorded against it a lie. `HevyWorkout`
/// and `HevyExerciseTemplate` already carry `Codable` conformances with
/// Hevy's snake-case `CodingKeys`, so this type adds no field mapping of its
/// own — only the encoder configuration and file-naming conventions a
/// fixture needs to be inspectable and reproducible on disk.
public enum FixtureCodec {

    /// The extension every fixture file, including the exercise-template
    /// library, is written with.
    public static let fileExtension = "json"

    /// The fixed file name for the account's exercise-template library
    /// within a fixtures directory, distinct from the per-workout fixtures
    /// it shares that directory with.
    public static let exerciseTemplatesFileName = "exercise-templates.json"

    /// A fresh `JSONEncoder` per call rather than a shared instance, so this
    /// enum carries no mutable state to reason about under Swift's strict
    /// concurrency checking.
    ///
    /// `[.sortedKeys, .prettyPrinted]`: sorted so a fixture's keys land in a
    /// stable order under version control — a diff shows only what actually
    /// changed, never a reordering — and pretty printed so a committed
    /// fixture is readable and diffable by a person. No date strategy is
    /// set: Hevy timestamps are plain strings in `HevyWorkout`, parsed on
    /// demand by `HevyTimestamp` rather than by the decoder itself.
    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        JSONDecoder()
    }

    /// Encodes a captured workout in the committed-fixture format.
    public static func encode(_ workout: HevyWorkout) throws -> Data {
        try makeEncoder().encode(workout)
    }

    /// Decodes a workout fixture written by `encode(_:)`.
    ///
    /// Throws `FixtureCodecError.notAWorkout` when the JSON decodes cleanly
    /// but carries neither `id` nor `exercises` — see that case's
    /// documentation. Any other decode failure (invalid JSON, a type
    /// mismatch on a field this decoder does check) surfaces as the
    /// `JSONDecoder` throws it: a `DecodingError`.
    public static func decodeWorkout(_ data: Data) throws -> HevyWorkout {
        let workout = try makeDecoder().decode(HevyWorkout.self, from: data)
        guard workout.id != nil || workout.exercises != nil else {
            throw FixtureCodecError.notAWorkout(keysSeen: topLevelKeys(of: data))
        }
        return workout
    }

    /// The top-level JSON object keys `data` carries, sorted, for
    /// `FixtureCodecError.notAWorkout`'s diagnostic message — the same
    /// `root.keys.sorted()` `WebhookPayloadError.noWorkoutIdentifier` uses.
    /// `data` has already decoded successfully as `HevyWorkout` by the time
    /// this is called, so it is valid JSON; this only fails to find keys if
    /// the top level was not a JSON object, in which case an empty list is
    /// returned rather than raising a second, more confusing error.
    private static func topLevelKeys(of data: Data) -> [String] {
        guard
            let object = try? JSONSerialization.jsonObject(with: data),
            let root = object as? [String: Any]
        else {
            return []
        }
        return root.keys.sorted()
    }

    /// Encodes the account's exercise-template library in the
    /// committed-fixture format.
    public static func encode(_ templates: [HevyExerciseTemplate]) throws -> Data {
        try makeEncoder().encode(templates)
    }

    /// Decodes an exercise-template library fixture written by
    /// `encode(_:)`.
    /// Throws `FixtureCodecError.emptyExerciseTemplateLibrary` for an empty
    /// array. An empty library is decodable but useless: `WorkoutAdapter`
    /// skips every exercise, `ScoringWorkoutProcessor` commits the empty
    /// result anyway, and the ingest row reaches `completed`. The operator
    /// then sees a successful run that awarded nothing, and cannot retry it
    /// because XP is append-only. Loud beats terminal.
    public static func decodeExerciseTemplates(_ data: Data) throws -> [HevyExerciseTemplate] {
        let templates = try makeDecoder().decode([HevyExerciseTemplate].self, from: data)
        guard !templates.isEmpty else {
            throw FixtureCodecError.emptyExerciseTemplateLibrary
        }
        return templates
    }

    /// `<directory>/<name>.<fileExtension>` — a fixture's path is always
    /// derived from the name it was captured under, never guessed from a
    /// directory listing, so `send` reads back exactly the file `capture`
    /// wrote.
    ///
    /// `name` is reduced to its last path component before use, so a value
    /// smuggling directory traversal (`../../etc/passwd`, plausible given
    /// Task 9 passes a `--fixture` CLI argument straight into this) cannot
    /// walk the result outside `directory`. An existing `.<fileExtension>`
    /// suffix is stripped first, so a caller who types the extension out of
    /// habit (`send --fixture heavy-legs.json`) still reads back the exact
    /// file `capture` wrote, rather than a distinct `heavy-legs.json.json`.
    public static func fixtureURL(named name: String, in directory: URL) -> URL {
        let singleComponent = (name as NSString).lastPathComponent
        let base: String
        if (singleComponent as NSString).pathExtension == fileExtension {
            base = (singleComponent as NSString).deletingPathExtension
        } else {
            base = singleComponent
        }
        return directory
            .appendingPathComponent(base)
            .appendingPathExtension(fileExtension)
    }

    /// The one fixed location for the exercise-template library within a
    /// fixtures directory.
    public static func exerciseTemplatesURL(in directory: URL) -> URL {
        directory.appendingPathComponent(exerciseTemplatesFileName)
    }
}
