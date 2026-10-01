#if DEBUG
import IronroadCore
import RealityKit
import Testing
@testable import Ironroad

@MainActor
@Suite("Isolated live-avatar proof")
struct AvatarProofTests {
    @Test func cameraAndMotionCannotChangeAppearance() {
        var sample = AvatarProofConfiguration()
        let key = sample.appearanceKey
        sample.treatment = .fight
        sample.motion = .walk
        sample.paused = true
        sample.turned = true
        #expect(sample.appearanceKey == key)
        sample.armour = true
        #expect(sample.appearanceKey != key)
    }

    @Test func correctiveWeightsUseDisplayedChannels() {
        var sample = AvatarProofConfiguration()
        sample.upper = 0.511
        sample.lower = 0.76
        sample.lean = 0.26
        #expect(sample.growthWeights == [
            "ir_mass_upper": 0.5, "ir_mass_lower": 0.75, "ir_lean": 0.25,
            "ir_mass_upper_x_lean": 0.125, "ir_mass_lower_x_lean": 0.1875
        ])
    }

    @Test func nonFiniteAndOutOfRangeInputCannotEscapeBounds() {
        #expect(AvatarProofConfiguration.displayed(.nan) == 0)
        #expect(AvatarProofConfiguration.displayed(.infinity) == 0)
        #expect(AvatarProofConfiguration.displayed(-1) == 0)
        #expect(AvatarProofConfiguration.displayed(2) == 1000)
    }

    @Test func presetsPreserveEquipmentAndPresentation() {
        var sample = AvatarProofConfiguration()
        sample.armour = true
        sample.treatment = .fight
        sample.apply(.asymmetric)
        #expect(sample.upper == 1 && sample.lower == 0 && sample.lean == 0.5)
        #expect(sample.armour && sample.treatment == .fight)
        sample.apply(.untrained)
        #expect(sample.growthWeights.values.allSatisfy { $0 == 0 })
        sample.apply(.trained)
        #expect(sample.growthWeights.values.allSatisfy { $0 == 1 })
    }

    @Test func lifecycleAndAccessibilityOverridePlayback() {
        var sample = AvatarProofConfiguration()
        #expect(sample.shouldAnimate(active: true, reduceMotion: false))
        #expect(!sample.shouldAnimate(active: false, reduceMotion: false))
        #expect(!sample.shouldAnimate(active: true, reduceMotion: true))
        sample.paused = true
        #expect(!sample.shouldAnimate(active: true, reduceMotion: false))
    }

    @Test func proofAndSmokeLaunchAreIsolatedEvenWithConflictingFlags() {
        #expect(DeveloperLaunchMode.isIsolated(["--ironroad-avatar-proof", "--ironroad-live-demo"]))
        #expect(DeveloperLaunchMode.isIsolated(["--ironroad-ui-smoke"]))
        #expect(DeveloperLaunchMode.isIsolated(["--ironroad-mindful-detail-proof"]))
        #expect(DeveloperLaunchMode.isIsolated(["--ironroad-mindful-detail-proof", "--ironroad-live-demo"]))
        #expect(DeveloperLaunchMode.isIsolated(["--ironroad-visitor-qualification"]))
        #expect(DeveloperLaunchMode.isIsolated(["--ironroad-visitor-qualification", "--ironroad-live-demo"]))
        #expect(DeveloperLaunchMode.isIsolated(["--ironroad-pause-curtain-shell-proof"]))
        #expect(DeveloperLaunchMode.isIsolated(["--ironroad-pause-curtain-shell-proof", "--ironroad-live-demo"]))
        #expect(!DeveloperLaunchMode.isIsolated([]))
        #expect(!DeveloperLaunchMode.isIsolated(["--ironroad-live-demo"]))
    }

    @Test func importedAssetsKeepRigMorphsAndAnimation() async throws {
        var sample = AvatarProofConfiguration()
        sample.apply(.asymmetric)
        for kind in ["Body", "Armour", "Weapon"] {
            let root = try await AvatarProofAssets.load(kind)
            #expect(!root.availableAnimations.isEmpty)
            AvatarProofAssets.applyGrowth(sample.growthWeights, to: root)
            let models = AvatarProofAssets.models(in: root)
            #expect(!models.isEmpty)
            for model in models {
                #expect(model.jointNames.count == 26)
                let component = try #require(model.model)
                #expect(component.materials.allSatisfy { $0.name?.isEmpty == false })
                for mesh in component.mesh.contents.models {
                    #expect(mesh.parts.allSatisfy { $0.materialIndex < component.materials.count })
                }
                if kind != "Weapon" {
                    let component = try #require(model.components[BlendShapeWeightsComponent.self])
                    for data in component.weightSet {
                        for (index, name) in data.weightNames.enumerated() {
                            #expect(data.weights[index] == sample.growthWeights[name])
                        }
                    }
                }
            }
        }
    }
}
#endif
