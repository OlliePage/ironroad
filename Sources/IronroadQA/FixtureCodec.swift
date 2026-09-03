import Foundation
import HevyKit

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
    public static func decodeWorkout(_ data: Data) throws -> HevyWorkout {
        try makeDecoder().decode(HevyWorkout.self, from: data)
    }

    /// Encodes the account's exercise-template library in the
    /// committed-fixture format.
    public static func encode(_ templates: [HevyExerciseTemplate]) throws -> Data {
        try makeEncoder().encode(templates)
    }

    /// Decodes an exercise-template library fixture written by
    /// `encode(_:)`.
    public static func decodeExerciseTemplates(_ data: Data) throws -> [HevyExerciseTemplate] {
        try makeDecoder().decode([HevyExerciseTemplate].self, from: data)
    }

    /// `<directory>/<name>.<fileExtension>` — a fixture's path is always
    /// derived from the name it was captured under, never guessed from a
    /// directory listing, so `send` reads back exactly the file `capture`
    /// wrote.
    public static func fixtureURL(named name: String, in directory: URL) -> URL {
        directory
            .appendingPathComponent(name)
            .appendingPathExtension(fileExtension)
    }

    /// The one fixed location for the exercise-template library within a
    /// fixtures directory.
    public static func exerciseTemplatesURL(in directory: URL) -> URL {
        directory.appendingPathComponent(exerciseTemplatesFileName)
    }
}
