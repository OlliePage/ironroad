import Testing
import UIKit
@testable import Ironroad

@Suite("Exercise pictures")
struct ExercisePictureTests {
    @Test("Every mapped exercise picture is bundled in the iPhone app")
    func everyPictureIsBundled() {
        for (templateID, asset) in ExercisePicture.assetNames {
            #expect(UIImage(named: asset) != nil, "\(templateID) maps to missing asset \(asset)")
        }
    }

    @Test("An exercise without a picture, or with no template, falls back to the generic icon")
    func unknownExerciseHasNoPicture() {
        #expect(ExercisePicture.assetName(templateID: nil) == nil)
        #expect(ExercisePicture.assetName(templateID: "NOT-A-HEVY-ID") == nil)
    }
}
