import Testing
import IronroadCore
import UIKit
@testable import Ironroad

@Suite("Exercise pictures")
struct ExercisePictureTests {
    @Test("Server artwork coverage agrees with the app's lookup")
    func serverCoverageMatchesApp() {
        #expect(Set(ExercisePicture.assetNames.keys) == ExerciseArtworkCoverage.knownTemplateIDs)
    }

    @Test("Every mapped exercise picture is bundled in the iPhone app")
    func everyPictureIsBundled() {
        for (templateID, asset) in ExercisePicture.assetNames {
            #expect(UIImage(named: asset) != nil, "\(templateID) maps to missing asset \(asset)")
        }
    }

    @Test("An exercise that shares a drawing shows that exercise's picture")
    func sharedPicturesAreShown() {
        for (templateID, drawn) in ExerciseArtworkCoverage.sharedPictures {
            #expect(ExercisePicture.assetName(templateID: templateID) != nil)
            #expect(ExercisePicture.assetName(templateID: templateID) == ExercisePicture.assetNames[drawn])
        }
    }

    @Test("An exercise without a picture, or with no template, falls back to the generic icon")
    func unknownExerciseHasNoPicture() {
        #expect(ExercisePicture.assetName(templateID: nil) == nil)
        #expect(ExercisePicture.assetName(templateID: "NOT-A-HEVY-ID") == nil)
    }
}
