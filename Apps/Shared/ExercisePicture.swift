import IronroadCore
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
/// Overhead Press is the seated dumbbell press). An exercise with no drawing of
/// its own may show another's: `ExerciseArtworkCoverage.sharedPictures`.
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
        "10347BAC": "ExerciseTricepsDip", // with weight added
        "4B4BF8C2": "ExerciseTricepsDip", // with help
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
        "9283BABA": "ExerciseTreadmill", // Sprints
        "33EDD7DB": "ExerciseWalking",
        "AC1BB830": "ExerciseRunner", // Running
        "D8F7F851": "ExerciseCyclist", // Cycling
        "213AB238": "ExerciseGymBike", // Spinning
        "7FD2EC3E": "ExerciseGymBike", // Cycling machine
        "outdoor-row": "ExerciseRowingBoat", // Hevy has no row outdoors

        // Owner-accepted lift artwork, 28 Sep 2026 (batches 3–25; exclusions in approval manifest)
        "F8356514": "ExerciseHangingLegRaise", // Hanging Leg Raise
        "567FB505": "ExerciseHeelTaps", // Heel Taps
        "970ADF87": "ExerciseHollowRock", // Hollow Rock
        "D410F649": "ExerciseJackKnife", // Jack Knife
        "32B0B590": "ExerciseJackknifeSitUp", // Jackknife Sit Up
        "98237BA2": "ExerciseKneeRaiseParallelBars", // Knee Raise Parallel Bars
        "6D54A050": "ExerciseLSitHold", // L-Sit Hold
        "923874CA": "ExerciseLandmine180", // Landmine 180
        "0482DA98": "ExerciseLegRaiseParallelBars", // Leg Raise Parallel Bars
        "BD5935CF": "ExerciseLyingKneeRaise", // Lying Knee Raise
        "09C9F635": "ExerciseLyingLegRaise", // Lying Leg Raise
        "DBE341AA": "ExerciseObliqueCrunch", // Oblique Crunch
        "7952B5CD": "ExerciseReverseCrunch", // Reverse Crunch
        "99B49684": "ExerciseReversePlank", // Reverse Plank
        "37F9EDA7": "ExerciseSideBend", // Side Bend
        "026FD047": "ExerciseSideBend", // Side Bend
        "E3EDA509": "ExerciseSidePlank", // Side Plank
        "022DF610": "ExerciseSitUp", // Sit Up
        "9237BA12": "ExerciseSitUp", // Sit Up
        "C10A5AC9": "ExerciseSpiderman", // Spiderman
        "75BAC5C3": "ExerciseToeTouch", // Toe Touch
        "B94E35E1": "ExerciseToesToBar", // Toes to Bar
        "FBB62888": "ExerciseTorsoRotation", // Torso Rotation
        "6BE68B62": "ExerciseVUp", // V Up
        "A05C064D": "ExerciseBackExtension", // Back Extension
        "4F5866F8": "ExerciseBackExtensionHyperextension", // Back Extension (Hyperextension)
        "091737FA": "ExerciseBackExtensionWeightedHyperextension", // Back Extension (Weighted Hyperextension)
        "6A8D3193": "ExerciseChestSupportedTBarRow", // Chest Supported T Bar Row
        "29083183": "ExerciseChinUp", // Chin Up
        "D23C609B": "ExerciseChinUp", // Chin Up
        "023943F1": "ExerciseChinUp", // Chin Up
        "B9380898": "ExerciseDeadHang", // Dead Hang
        "F1E57334": "ExerciseDumbbellRow", // Dumbbell Row
        "05487216": "ExerciseGorillaRow", // Gorilla Row
        "BC3492DA": "ExerciseIsoLateralHighRow", // Iso-Lateral High Row
        "91FAFBA3": "ExerciseIsoLateralLowRow", // Iso-Lateral Low Row
        "AA1EB7D8": "ExerciseIsoLateralRow", // Iso-Lateral Row
        "A91838C0": "ExerciseKippingPullUp", // Kipping Pull Up
        "D82EA543": "ExerciseKneelingPulldown", // Kneeling Pulldown
        "D7D7FCCE": "ExerciseLandmineRow", // Landmine Row
        "4E5257DE": "ExerciseLatPulldownCloseGrip", // Lat Pulldown - Close Grip
        "8A2E6481": "ExerciseLowRow", // Low Row
        "C732C341": "ExerciseMeadowsRows", // Meadows Rows
        "F60BDDF8": "ExerciseNegativePullUp", // Negative Pull Up
        "018ADC12": "ExercisePendlayRow", // Pendlay Row
        "FE389074": "ExerciseRackPull", // Rack Pull
        "1B89CA1B": "ExerciseRenegadeRow", // Renegade Row
        "046E25A2": "ExerciseReverseGripLatPulldown", // Reverse Grip Lat Pulldown
        "5F09F0FC": "ExerciseRingPullUp", // Ring Pull Up
        "9273BA17": "ExerciseRopeStraightArmPulldown", // Rope Straight Arm Pulldown
        "DF3BDB9C": "ExerciseSealRow", // Seal Row
        "7E93E23F": "ExerciseSealRow", // Seal Row
        "C3BCABB3": "ExerciseSeatedCableRowBarWideGrip", // Seated Cable Row - Bar Wide Grip
        "0393F233": "ExerciseSeatedCableRowVGrip", // Seated Cable Row - V Grip
        "1DF4A847": "ExerciseSeatedRow", // Seated Row
        "D0C4A899": "ExerciseSingleArmCableRow", // Single Arm Cable Row
        "2EE45F81": "ExerciseSingleArmLatPulldown", // Single Arm Lat Pulldown
        "EE2938D1": "ExerciseSternumPullUpGironda", // Sternum Pull up (Gironda)
        "D2387AB1": "ExerciseStraightArmLatPulldown", // Straight Arm Lat Pulldown
        "218DA87C": "ExerciseSuperman", // Superman
        "08A2974E": "ExerciseTBarRow", // T Bar Row
        "72880C57": "ExerciseVerticalTraction", // Vertical Traction
        "7C50F118": "ExerciseWidePullUp", // Wide Pull Up
        "5BFF35BA": "ExerciseAssistedPistolSquats", // Assisted Pistol Squats
        "3D1CDC75": "ExerciseBeltSquat", // Belt Squat
        "56092DD1": "ExerciseBoxJump", // Box Jump
        "38FC1AB9": "ExerciseBoxSquat", // Box Squat
        "D39EC9EB": "ExerciseCurtsyLunge", // Curtsy Lunge
        "BF6ECE89": "ExerciseDumbbellStepUp", // Dumbbell Step Up
        "207DC636": "ExerciseFrogJumps", // Frog Jumps
        "5046D0A9": "ExerciseFrontSquat", // Front Squat
        "1283BBA6": "ExerciseFullSquat", // Full Squat
        "AC5A4C58": "ExerciseHackSquat", // Hack Squat
        "1E42FD5F": "ExerciseHackSquat", // Hack Squat
        "70D4EBBF": "ExerciseJumpSquat", // Jump Squat
        "5CC07A1F": "ExerciseJumpingLunge", // Jumping Lunge
        "A127DA73": "ExerciseKettlebellGobletSquat", // Kettlebell Goblet Squat
        "07EBC4DC": "ExerciseLateralBoxJump", // Lateral Box Jump
        "F2A37357": "ExerciseLateralLunge", // Lateral Lunge
        "D731CCA8": "ExerciseLateralSquat", // Lateral Squat
        "0EB695C9": "ExerciseLegPressHorizontal", // Leg Press Horizontal
        "4C6721B9": "ExerciseOverheadDumbbellLunge", // Overhead Dumbbell Lunge
        "CE1054CE": "ExercisePauseSquat", // Pause Squat
        "30E293E3": "ExercisePendulumSquat", // Pendulum Squat
        "3FF6A22E": "ExercisePistolSquat", // Pistol Squat
        "C284D923": "ExerciseReverseLunge", // Reverse Lunge
        "818BA121": "ExerciseReverseLunge", // Reverse Lunge
        "FFDA283B": "ExerciseReverseLunge", // Reverse Lunge
        "629AE73D": "ExerciseSingleLegExtensions", // Single Leg Extensions
        "3FD83744": "ExerciseSingleLegPress", // Single Leg Press
        "F5DEF1EB": "ExerciseSissySquat", // Sissy Squat
        "20C1A3CB": "ExerciseSplitSquat", // Split Squat
        "128A2381": "ExerciseStepUp", // Step Up
        "3F5F8D40": "ExerciseSumoSquat", // Sumo Squat
        "6622E5A0": "ExerciseSumoSquat", // Sumo Squat
        "05293BCA": "ExerciseSumoSquat", // Sumo Squat
        "5E10D0E6": "ExerciseSumoSquat", // Sumo Squat
        "32HKJ34K": "ExerciseWalkingLunge", // Walking Lunge
        "A733CC5B": "ExerciseWalkingLunge", // Walking Lunge
        "F30A4F01": "ExerciseWalkingLunge", // Walking Lunge
        "C8706C80": "ExerciseWallSit", // Wall Sit
        "40C6A9FC": "ExerciseZercherSquat", // Zercher Squat
        "E644F828": "ExerciseBenchPressWideGrip", // Bench Press - Wide Grip
        "9DCE2D64": "ExerciseButterflyPecDeck", // Butterfly (Pec Deck)
        "10D76E8F": "ExerciseClapPushUps", // Clap Push Ups
        "DA0F0470": "ExerciseDeclineBenchPress", // Decline Bench Press
        "18487FA7": "ExerciseDeclineBenchPress", // Decline Bench Press
        "FAF31231": "ExerciseDeclineBenchPress", // Decline Bench Press
        "FFC106CB": "ExerciseDeclineBenchPress", // Decline Bench Press
        "A351AED7": "ExerciseDeclineChestFly", // Decline Chest Fly
        "C43825EA": "ExerciseDeclinePushUp", // Decline Push Up
        "F72FA239": "ExerciseDumbbellSqueezePress", // Dumbbell Squeeze Press
        "867AC3B6": "ExerciseFeetUpBenchPress", // Feet Up Bench Press
        "D53F2886": "ExerciseFloorPress", // Floor Press
        "756EE329": "ExerciseFloorPress", // Floor Press
        "BE89C631": "ExerciseHexPress", // Hex Press
        "D3E2AB55": "ExerciseInclineChestFly", // Incline Chest Fly
        "FBF92739": "ExerciseInclineChestPress", // Incline Chest Press
        "39C99849": "ExerciseInclinePushUps", // Incline Push Ups
        "24706DCD": "ExerciseIsoLateralChestPress", // Iso-Lateral Chest Press
        "B74A95BB": "ExerciseKneelingPushUp", // Kneeling Push Up
        "B140095E": "ExerciseOneArmPushUp", // One Arm Push Up
        "31436F5D": "ExercisePlankPushup", // Plank Pushup
        "982734D4": "ExercisePlatePress", // Plate Press
        "9373FSD1": "ExercisePlateSqueezeSvendPress", // Plate Squeeze (Svend Press)
        "947DAC23": "ExercisePushUpCloseGrip", // Push Up - Close Grip
        "51A0EDAA": "ExerciseRingDips", // Ring Dips
        "AEA56BDC": "ExerciseRingPushUp", // Ring Push Up
        "6B4C797E": "ExerciseSeatedChestFlys", // Seated Chest Flys
        "8372BBCC": "ExerciseSingleArmCableCrossover", // Single Arm Cable Crossover
        "BD0AD077": "ExerciseBirdDog", // Bird Dog
        "8C331CD8": "ExerciseCablePullThrough", // Cable Pull Through
        "CC016611": "ExerciseClamshell", // Clamshell
        "2AF8B552": "ExerciseFireHydrants", // Fire Hydrants
        "F6948F17": "ExerciseFrogPumps", // Frog Pumps
        "CDA23948": "ExerciseGluteBridge", // Glute Bridge
        "49C922A1": "ExerciseGluteBridge", // Glute Bridge
        "CBA02382": "ExerciseGluteKickback", // Glute Kickback
        "987234AB": "ExerciseGluteKickbackOnFloor", // Glute Kickback on Floor
        "92B8C7E1": "ExerciseHipThrust", // Hip Thrust
        "D57C2EC7": "ExerciseHipThrust", // Hip Thrust
        "DA5430FC": "ExerciseHipThrust", // Hip Thrust
        "68CE0B9B": "ExerciseHipThrust", // Hip Thrust
        "291ABA92": "ExerciseHipThrust", // Hip Thrust
        "EC02979E": "ExerciseLateralBandWalks", // Lateral Band Walks
        "DC59D143": "ExerciseLateralLegRaises", // Lateral Leg Raises
        "FBEE8279": "ExercisePartialGluteBridge", // Partial Glute Bridge
        "1ADF8723": "ExerciseRearKick", // Rear Kick
        "CBC0D834": "ExerciseSingleLegGluteBridge", // Single Leg Glute Bridge
        "487B3755": "ExerciseSingleLegHipThrust", // Single Leg Hip Thrust
        "D1CD146F": "ExerciseSingleLegHipThrust", // Single Leg Hip Thrust
        "ACB2751D": "ExerciseStandingCableGluteKickbacks", // Standing Cable Glute Kickbacks
        "D20D7BBE": "ExerciseSumoDeadlift", // Sumo Deadlift
        "3BC06AD3": "Exercise21sBicepCurl", // 21s Bicep Curl
        "2DBCA395": "ExerciseBehindTheBackCurl", // Behind the Back Curl
        "724CDE60": "ExerciseConcentrationCurl", // Concentration Curl
        "32C4D4A2": "ExerciseCrossBodyHammerCurl", // Cross Body Hammer Curl
        "4E239ED8": "ExerciseKettlebellCurl", // Kettlebell Curl
        "582ADA23": "ExerciseOverheadCurl", // Overhead Curl
        "942BAD12": "ExercisePinwheelCurl", // Pinwheel Curl
        "9283ABD5": "ExercisePlateCurl", // Plate Curl
        "112FC6B7": "ExerciseReverseCurl", // Reverse Curl
        "9F48F858": "ExerciseReverseCurl", // Reverse Curl
        "B567DD46": "ExerciseReverseCurl", // Reverse Curl
        "1FF4097B": "ExerciseReverseGripConcentrationCurl", // Reverse Grip Concentration Curl
        "234897AB": "ExerciseRopeCableCurl", // Rope Cable Curl
        "C01F58D1": "ExerciseSeatedInclineHammerCurl", // Seated Incline Hammer Curl
        "B33B526E": "ExerciseSingleArmCurl", // Single Arm Curl
        "72297E8C": "ExerciseWaiterCurl", // Waiter Curl
        "123EE239": "ExerciseZottmanCurl", // Zottman Curl
        "35B51B87": "ExerciseBenchPressCloseGrip", // Bench Press - Close Grip
        "6575F52D": "ExerciseDiamondPushUp", // Diamond Push Up
        "A57D38D5": "ExerciseFloorTricepsDip", // Floor Triceps Dip
        "74103F24": "ExerciseJMPress", // JM Press
        "B5EFBF9C": "ExerciseOverheadTricepsExtension", // Overhead Triceps Extension
        "8B5BED30": "ExerciseReverseGripTricepsPushdown", // Reverse Grip Triceps Pushdown
        "9ca4b1da-17cf-4bc1-b1ce-eb29c2a29998": "ExerciseReverseSkullCrusher", // Reverse Skull Crusher
        "5122E7D9": "ExerciseSeatedDipMachine", // Seated Dip Machine
        "234BC743": "ExerciseSeatedTricepsPress", // Seated Triceps Press
        "552AB030": "ExerciseSingleArmTricepsPushdown", // Single Arm Triceps Pushdown
        "2F8D3067": "ExerciseTricepsExtension", // Triceps Extension
        "21310F5F": "ExerciseTricepsExtension", // Triceps Extension
        "3765684D": "ExerciseTricepsExtension", // Triceps Extension
        "3092FADD": "ExerciseTricepsExtension", // Triceps Extension
        "6182EE83": "ExerciseTricepsExtension", // Triceps Extension
        "EC3B69A3": "ExerciseTricepsKickback", // Triceps Kickback
        "6127A3AD": "ExerciseTricepsKickback", // Triceps Kickback
        "CDC472B1": "ExerciseTricepsPressdown", // Triceps Pressdown
        "94B7239B": "ExerciseTricepsRopePushdown", // Triceps Rope Pushdown
        "90B04F96": "ExerciseHandstandPushUp", // Handstand Push Up
        "55BA475A": "ExerciseKettlebellAroundTheWorld", // Kettlebell Around the World
        "4288G454": "ExerciseKettlebellHalo", // Kettlebell Halo
        "6433CD93": "ExerciseKettlebellShoulderPress", // Kettlebell Shoulder Press
        "54E60954": "ExerciseOverheadPlateRaise", // Overhead Plate Raise
        "0EFE8162": "ExercisePikePushup", // Pike Pushup
        "DBF9273A": "ExercisePlateFrontRaise", // Plate Front Raise
        "542F3CD5": "ExercisePushPress", // Push Press
        "C315DC2A": "ExerciseRearDeltReverseFly", // Rear Delt Reverse Fly
        "E5988A0A": "ExerciseRearDeltReverseFly", // Rear Delt Reverse Fly
        "D8281C62": "ExerciseRearDeltReverseFly", // Rear Delt Reverse Fly
        "9264ADA1": "ExerciseReverseFlySingleArm", // Reverse Fly Single Arm
        "9237BAD1": "ExerciseSeatedShoulderPress", // Seated Shoulder Press
        "502FCE31": "ExerciseShoulderTaps", // Shoulder Taps
        "1837BA23": "ExerciseSingleArmLandminePress", // Single Arm Landmine Press
        "28927A36": "ExerciseStandingYRaise", // Standing Y Raise
        "7AB9A362": "ExerciseUprightRow", // Upright Row
        "286C1D0B": "ExerciseUprightRow", // Upright Row
        "797F0782": "ExerciseUprightRow", // Upright Row
        "68B83EE0": "ExerciseGluteHamRaise", // Glute Ham Raise
        "4180C405": "ExerciseGoodMorning", // Good Morning
        "108D7A14": "ExerciseNordicHamstringsCurls", // Nordic Hamstrings Curls
        "93472AC1": "ExerciseSingleLegRomanianDeadlift", // Single Leg Romanian Deadlift
        "937292AB": "ExerciseSingleLegRomanianDeadlift", // Single Leg Romanian Deadlift
        "6120CAAB": "ExerciseStandingLegCurls", // Standing Leg Curls
        "DDB29047": "ExerciseBehindTheBackWristCurl", // Behind the Back Wrist Curl
        "D8460FA6": "ExerciseReverseWristCurl", // Reverse Wrist Curl
        "1006DF48": "ExerciseSeatedPalmsUpWristCurl", // Seated Palms Up Wrist Curl

        // Owner-selected held lift artwork, 16 Oct 2026 (AD-045)
        "BB792A36": "ExerciseBurpee", // Burpee
        "115CC72C": "ExerciseBurpeeBroadJumps", // Burpee Broad Jumps
        "86B00DDE": "ExerciseBurpeeOverTheBar", // Burpee Over the Bar
        "D3095577": "ExerciseCleanAndPress", // Clean and Press
        "0E4523F4": "ExerciseWristRoller", // Wrist Roller
        "F51D9080": "ExerciseBallSlams", // Ball Slams
        "B3B1D947": "ExerciseBearCrawl", // Bear Crawl
        "062AB91A": "ExerciseSeatedCalfRaise", // Seated Calf Raise
        "7DA843A3": "ExerciseDownwardDog", // Downward Dog
        "50C613D0": "ExerciseFarmersWalk", // Farmers Walk
        "BE3615CF": "ExerciseHandstandHold", // Handstand Hold
        "F3717B0E": "ExerciseDumbbellSnatch", // Dumbbell Snatch

        // Exact additional owner selections, 19 Oct 2026 (AD-046)
        "91237BDD": "ExerciseCalfPress", // Calf Press
        "FA5D0DE1": "ExerciseDeadliftHighPull", // Deadlift High Pull

        // Approved 19 Oct 2026, added 22 Dec to be improved later (AD-047)
        "95F2E076": "ExerciseSeatedWristCurl", // Seated Wrist Curl
        "9202CC23": "ExerciseSeatedWristExtension", // Seated Wrist Extension
        "47B9DF13": "ExerciseCalfExtension", // Calf Extension
        "652FEA39": "ExerciseCleanPull", // Clean Pull
        "0E608350": "ExerciseFrontLeverHold", // Front Lever Hold
        "30F03BF0": "ExerciseFrontLeverRaise", // Front Lever Raise
        "9E09CEC3": "ExerciseCleanAndJerk", // Clean and Jerk
        "F4E77594": "ExerciseHangSnatch", // Hang Snatch

        // Put together from drawings already in the app, 28 Dec 2026 (AD-056)
        "3601968B": "ExerciseBenchPressDumbbell", // Bench Press (Dumbbell)
        "DDCC3821": "ExerciseSquatSmithMachine", // Squat (Smith Machine)
        "9694DA61": "ExerciseSquatBodyweight", // Squat (Bodyweight)
        "0B841777": "ExerciseShrugBarbell", // Shrug (Barbell)
        "DCFF3E9F": "ExerciseSquatDumbbell", // Squat (Dumbbell)
        "B09A1304": "ExerciseOverheadPressSmithMachine", // Overhead Press (Smith Machine)

        // The cleans and snatches, put together the same way (AD-056)
        "ABB00838": "ExerciseClean", // Clean
        "BD4E7E53": "ExerciseHangClean", // Hang Clean
        "FB09C938": "ExerciseSnatch", // Snatch
        "F99C211D": "ExerciseKettlebellClean", // Kettlebell Clean
        "89304423": "ExerciseKettlebellSnatch", // Kettlebell Snatch

        // More lifts put together the same way (AD-056)
        "F8A0FCCA": "ExerciseKettlebellSwing", // Kettlebell Swing
        "6E6EE645": "ExerciseLungeBarbell", // Lunge (Barbell)
        "91AF29E0": "ExerciseSeatedOverheadPressBarbell", // Seated Overhead Press (Barbell)
        "5F4E6DD3": "ExerciseDeadliftDumbbell", // Deadlift (Dumbbell)
        "20870ED5": "ExerciseDeadliftSmithMachine", // Deadlift (Smith Machine)
        "EB813C91": "ExerciseBentOverRowSmithMachine", // Bent Over Row (Smith Machine)
        "ADA8623C": "ExerciseBicepCurlCable", // Bicep Curl (Cable)
        "E53CCBE5": "ExerciseStandingCalfRaiseBarbell", // Standing Calf Raise (Barbell)
        "5DA40761": "ExerciseSingleLegStandingCalfRaiseDumbbell", // Single Leg Standing Calf Raise (Dumbbell)
        "7593855D": "ExerciseSuitcaseCarryDumbbell", // Suitcase Carry (Dumbbell)

        // Everyday exercises, put together the same way (AD-056)
        "DCF3B31B": "ExerciseCrunch", // Crunch
        "06745E58": "ExerciseStandingCalfRaise", // Standing Calf Raise
        "6DA40660": "ExerciseStandingCalfRaiseDumbbell", // Standing Calf Raise (Dumbbell)
        "BB83BDDE": "ExerciseRussianTwistBodyweight", // Russian Twist (Bodyweight)
        "991833C2": "ExerciseJumpingJack", // Jumping Jack
        "150E076B": "ExerciseHighKnees", // High Knees
        "040BA2E3": "ExerciseJumpRope", // Jump Rope
        "084A67CA": "ExerciseBattleRopes", // Battle Ropes
        "A1F47ACC": "ExerciseWallBall", // Wall Ball
        "5F8903BF": "ExerciseKettlebellTurkishGetUp", // Kettlebell Turkish Get Up

        // Machines and more barbell lifts, put together the same way (AD-056)
        "F4B4C6EE": "ExerciseHipAbductionMachine", // Hip Abduction (Machine)
        "8BEBFED6": "ExerciseHipAdductionMachine", // Hip Adduction (Machine)
        "E05C2C38": "ExerciseStandingCalfRaiseMachine", // Standing Calf Raise (Machine)
        "1E9A6B8E": "ExercisePreacherCurlMachine", // Preacher Curl (Machine)
        "0FBF7195": "ExerciseBenchPressSmithMachine", // Bench Press (Smith Machine)
        "B923B230": "ExerciseDeadliftTrapBar", // Deadlift (Trap bar)
        "D5D0354D": "ExerciseLateralRaiseMachine", // Lateral Raise (Machine)
        "0F24286A": "ExerciseBulgarianSplitSquatBarbell", // Bulgarian Split Squat (Barbell)
        "9F9C164B": "ExerciseMuscleUp", // Muscle Up
        "4377A52B": "ExerciseStairMachine", // Stair Machine (Floors)

        // Gym-floor cardio, sleds and cables, put together the same way (AD-056)
        "3303376C": "ExerciseEllipticalTrainer", // Elliptical Trainer
        "7757171F": "ExerciseSledPush", // Sled Push
        "AC0A1BF3": "ExerciseSledPush", // Sled Push, by weight and distance
        "7D1BD41D": "ExerciseSledPull", // Sled Pull
        "5D99A2FA": "ExerciseSkiErg", // Ski Erg
        "A0D8FA1B": "ExerciseBoxing", // Boxing
        "FFABC123": "ExerciseShrugCable", // Shrug (Cable)
        "DBB91A3C": "ExerciseFrontRaiseCable", // Front Raise (Cable)
        "BD86EFD5": "ExerciseFrontRaiseBarbell", // Front Raise (Barbell)
        "C469EA70": "ExerciseHipAbductionCable", // Hip Abduction (Cable)
        "22578A94": "ExerciseHipAdductionCable", // Hip Adduction (Cable)

        // Bands, put together the same way (AD-056)
        "47B036EF": "ExerciseFrontRaiseBand", // Front Raise (Band)
        "DF200976": "ExerciseLateralRaiseBand", // Lateral Raise (Band)
        "1D4B3D6B": "ExerciseHammerCurlBand", // Hammer Curl (Band)
        "99507114": "ExerciseDeadliftBand", // Deadlift (Band)
        "D2FE7B2E": "ExerciseLatPulldownBand", // Lat Pulldown (Band)
        "EA820646": "ExerciseBentOverRowBand", // Bent Over Row (Band)
        "F1258206": "ExerciseSquatBand", // Squat (Band)
        "EAC7D9C5": "ExerciseChestPressBand", // Chest Press (Band)
        "DDB7C19F": "ExerciseChestFlyBand", // Chest Fly (Band)
        "10313AFD": "ExerciseThrusterKettlebell", // Thruster (Kettlebell)

        // Suspension straps and the rest, put together the same way (AD-056)
        "9B13BA4B": "ExerciseKettlebellHighPull", // Kettlebell High Pull
        "983274DD": "ExerciseLandmineSquatAndPress", // Landmine Squat and Press
        "A8814C06": "ExerciseSquatRow", // Squat Row
        "B82D6418": "ExerciseSquatSuspension", // Squat (Suspension)
        "0B4C1902": "ExerciseBicepCurlSuspension", // Bicep Curl (Suspension)
        "796E8E2C": "ExerciseFrontRaiseSuspension", // Front Raise (Suspension)
        "720B0D70": "ExerciseChestFlySuspension", // Chest Fly (Suspension)
        "2348AB72": "ExerciseSpiderCurlBarbell", // Spider Curl (Barbell)
        "19A38071": "ExerciseShrugMachine", // Shrug (Machine)
        "B05C2C29": "ExerciseSingleLegStandingCalfRaiseMachine", // Single Leg Standing Calf Raise (Machine)
        "E51CCBE5": "ExerciseSingleLegStandingCalfRaiseBarbell", // Single Leg Standing Calf Raise (Barbell)
    ]

    static func assetName(templateID: String?) -> String? {
        ExerciseArtworkCoverage.pictureTemplateID(for: templateID).flatMap { assetNames[$0] }
    }
}

/// An exercise's picture, kept pixel-sharp at any size. Decorative: the
/// exercise's name is always beside it.
struct ExercisePictureImage: View {
    let assetName: String
    /// `WholePixelImage.inside` where a border or a name is close to it.
    var most: CGFloat = 1.2

    var body: some View { WholePixelImage(assetName: assetName, grid: 64, most: most) }
}

/// Pixel art in which every drawn pixel covers the same whole number of the
/// screen's. Stretched to just any size some come out wider than others, which
/// an iPad's larger pixels show. It may stand a little outside its frame.
struct WholePixelImage: View {
    /// For a picture close to a border or a name, which it must not touch.
    static let inside: CGFloat = 1

    let assetName: String
    /// How many pixels were drawn along a side, whatever the file's size.
    let grid: CGFloat
    /// How much larger than its room it may be drawn. A picture has clear space round it; an icon fills its own.
    var most: CGFloat = 1.2
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { proxy in
            let side = Self.side(within: min(proxy.size.width, proxy.size.height), grid: grid, displayScale: displayScale, most: most)
            Image(assetName)
                .resizable()
                .interpolation(.none)
                .frame(width: side, height: side)
                .offset(x: whole((proxy.size.width - side) / 2), y: whole((proxy.size.height - side) / 2))
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func whole(_ value: CGFloat) -> CGFloat { (value * displayScale).rounded() / displayScale }

    /// The nearest whole multiple that is no more than `most` times its room. Art shown smaller than it was drawn is left as it is.
    static func side(within room: CGFloat, grid: CGFloat, displayScale: CGFloat, most: CGFloat = 1.2) -> CGFloat {
        let times = room * displayScale / grid, up = times.rounded(.up)
        guard times > 0 else { return 0 }
        if up / times <= most { return up * grid / displayScale }
        let down = times.rounded(.down)
        // Between one and two, less than half of it would be left: it keeps its room.
        return down / times < 0.7 ? room : down * grid / displayScale
    }
}
