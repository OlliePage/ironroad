import Foundation

/// The pixel-art picture drawn for an exercise, where one exists.
///
/// Keyed by Hevy's exercise template ID, not its title: Hevy can rename a
/// standard exercise, but the ID is stable, and a workout carries both. The
/// first set covers the exercises logged since joining Ironroad
/// (`design/concepts/records/exercises/sample-set.md`); anything else keeps
/// the generic weight icon until its picture is drawn.
enum ExercisePicture {
    static let assetNames: [String: String] = [
        "79D0BB3A": "ExerciseBenchPressBarbell",
        "50DFDFAB": "ExerciseInclineBenchPressBarbell",
        "6FCD7755": "ExerciseChestDip",
        "56808FD2": "ExercisePullUpBand",
        "C6272009": "ExerciseDeadliftBarbell",
        "3D0C7C75": "ExerciseGobletSquat",
        "6A6C31A5": "ExerciseLatPulldownCable",
        "F1D60854": "ExerciseSeatedCableRowBarGrip",
        "878CD1D0": "ExerciseShoulderPressDumbbell",
        "C6C9B8A0": "ExercisePlank",
        "72CFFAD5": "ExerciseRomanianDeadliftDumbbell",
        "0222DB42": "ExerciseRowingMachine",
        "2982AA23": "ExerciseRussianTwistWeighted",
    ]

    static func assetName(templateID: String?) -> String? {
        templateID.flatMap { assetNames[$0] }
    }
}
