import SwiftUI

/// The pixel-art picture drawn for an exercise, where one exists.
///
/// Keyed by Hevy's exercise template ID, not its title: Hevy can rename a
/// standard exercise, but the ID is stable, and a workout carries both.
/// Custom exercises have Hevy-generated UUIDs instead of short IDs. The set
/// covers the exercises logged since joining Ironroad
/// (`design/concepts/records/exercises/sample-set.md`) and every exercise in
/// Ollie's Hevy routines as of 23 Sep 2026, plus approved lift-art batches;
/// anything else keeps the generic
/// weight icon until its picture is drawn. Two names for one lift share a
/// picture (Standing Military Press is the barbell overhead press; Seated
/// Overhead Press is the seated dumbbell press).
enum ExercisePicture {
    static let assetNames: [String: String] = [
        // Logged since joining Ironroad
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
        // Chest and dips
        "07B38369": "ExerciseInclineBenchPressDumbbell",
        "7EB3F7C3": "ExerciseChestPressMachine",
        "651F844C": "ExerciseCableFlyCrossovers",
        "293483AD": "ExerciseLowCableFlyCrossovers",
        "12017185": "ExerciseChestFlyDumbbell",
        "392887AA": "ExercisePushUp",
        "D4A2FE7E": "ExerciseAroundTheWorld",
        "28BB4A95": "ExerciseTricepsDip",
        "CD6DC8E5": "ExerciseBenchDip",
        // Shoulders
        "7B8D84E8": "ExerciseOverheadPressBarbell",
        "073032BB": "ExerciseOverheadPressBarbell",
        "6AC96645": "ExerciseOverheadPressDumbbell",
        "9930DF71": "ExerciseShoulderPressDumbbell",
        "422B08F1": "ExerciseLateralRaiseDumbbell",
        "9372FFAA": "ExerciseSeatedLateralRaiseDumbbell",
        "DE68C825": "ExerciseSingleArmLateralRaiseCable",
        "8293E554": "ExerciseFrontRaiseDumbbell",
        "A69FF221": "ExerciseArnoldPressDumbbell",
        "BE640BA0": "ExerciseFacePull",
        "B582299E": "ExerciseChestSupportedReverseFlyDumbbell",
        "F21D5693": "ExerciseChestSupportedYRaiseDumbbell",
        "f0c2ce1f-b157-433e-950f-83ff35718df2": "ExerciseBentOverRearDelts",
        "E8D86EE8": "ExerciseBandPullaparts",
        "e36cea47-97de-4ee6-aaec-f9ba52c9a36e": "ExerciseShoulderBarbellPlateRotation",
        "c77833f3-22c2-4e45-8c37-4d17dbf04ff5": "ExerciseArmCircles",
        // Back and traps
        "1B2B1E7C": "ExercisePullUp",
        "729237D1": "ExercisePullUpWeighted",
        "55E6546F": "ExerciseBentOverRowBarbell",
        "23E92538": "ExerciseBentOverRowDumbbell",
        "914F3A96": "ExerciseChestSupportedInclineRowDumbbell",
        "67280085": "ExercisePulloverDumbbell",
        "C7AE420A": "ExerciseScapularPullUps",
        "425805F4": "ExerciseInvertedRow",
        "ABEC557F": "ExerciseShrugDumbbell",
        "5f09865a-6411-4a91-86ea-d8829be2ca37": "ExerciseSeatedShrugDumbbell",
        "742E5BD5": "ExerciseShrugSmithMachine",
        // Arms
        "A5AC6449": "ExerciseBicepCurlBarbell",
        "37FCC2BB": "ExerciseBicepCurlDumbbell",
        "7E3BC8B6": "ExerciseHammerCurlDumbbell",
        "4F942934": "ExercisePreacherCurlBarbell",
        "8BAB2735": "ExerciseSeatedInclineCurlDumbbell",
        "90427D4A": "ExerciseSpiderCurlDumbbell",
        "01A35BF9": "ExerciseEzBarBicepsCurl",
        "D950429E": "ExerciseDragCurl",
        "13b1a5f7-31eb-4355-a795-09fde9036937": "ExerciseEzBarReverseGripPushdown",
        "93A552C6": "ExerciseTricepsPushdown",
        "8347DFD1": "ExerciseSingleArmTricepExtensionDumbbell",
        "875F585F": "ExerciseSkullcrusherBarbell",
        // Legs
        "D04AC939": "ExerciseSquatBarbell",
        "C7973E0E": "ExerciseLegPressMachine",
        "75A4F6C4": "ExerciseLegExtensionMachine",
        "B8127AD1": "ExerciseLyingLegCurlMachine",
        "11A123F3": "ExerciseSeatedLegCurlMachine",
        "B5D3A742": "ExerciseBulgarianSplitSquatDumbbell",
        "B537D09F": "ExerciseLungeDumbbell",
        "2B4B7310": "ExerciseRomanianDeadliftBarbell",
        "2A48E443": "ExerciseStraightLegDeadlift",
        "7C0028C3": "ExerciseReverseHyperextension",
        "238BA231": "ExerciseSingleLegStandingCalfRaise",
        "AA52E8D2": "ExerciseStandingCalfRaiseSmith",
        // Core, warm-ups, stretches and cardio
        "B4F2FF72": "ExerciseAbScissors",
        "99D5F10E": "ExerciseAbWheel",
        "A41C7261": "ExerciseBicycleCrunch",
        "594450D2": "ExerciseBicycleCrunchRaisedLegs",
        "CC55119B": "ExerciseCableCorePallofPress",
        "23A48484": "ExerciseCableCrunch",
        "92D858EA": "ExerciseCableTwistDownToUp",
        "A2D838BD": "ExerciseCableTwistUpToDown",
        "D8911FC4": "ExerciseDeadBug",
        "BC10A922": "ExerciseDeclineCrunch",
        "B2398CD1": "ExerciseDeclineCrunch",
        "a93618dd-a9e7-4157-9f2b-4dc27e02d19f": "ExerciseDeclineRussianTwist",
        "AFC29472": "ExerciseDragonFlag",
        "B7192800": "ExerciseDragonfly",
        "A01BE509": "ExerciseElbowToKnee",
        "2FA77B28": "ExerciseFlutterKicks",
        "08590920": "ExerciseHangingKneeRaise",
        "EB43ADD4": "ExerciseCrunchMachine",
        "4e659e86-0a64-4959-8156-650937c71d15": "ExerciseCatCow",
        "9eea2588-398c-4c4d-80f8-a1a6fd02bfe0": "ExerciseHipCircles",
        "6c1c8c61-1ab5-4ca3-ae1a-49b3956532ef": "ExerciseLegSwings",
        "527DA061": "ExerciseStretching",
        "94cbe081-234b-440a-afc9-5af53d895538": "ExerciseChestStretch",
        "a9e2f19f-312e-4c2e-b0eb-455bba1e5602": "ExerciseShoulderStretch",
        "B60A678F": "ExerciseSwimming",
        "243710DE": "ExerciseTreadmill",
        "33EDD7DB": "ExerciseWalking",
    ]

    static func assetName(templateID: String?) -> String? {
        templateID.flatMap { assetNames[$0] }
    }
}

/// An exercise's picture, kept pixel-sharp at any size. Decorative: the
/// exercise's name is always beside it.
struct ExercisePictureImage: View {
    let assetName: String

    var body: some View {
        Image(assetName)
            .resizable()
            .interpolation(.none)
            .scaledToFit()
            .accessibilityHidden(true)
    }
}
