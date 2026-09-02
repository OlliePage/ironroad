import FitnessXPCore
import SwiftUI

struct SkillIcon: View {
    let skill: Skill

    var body: some View {
        Image(skill.assetName)
            .resizable()
            .interpolation(.none)
            .antialiased(false)
            .aspectRatio(contentMode: .fit)
            .accessibilityHidden(true)
    }
}

private extension Skill {
    var assetName: String {
        switch self {
        case .chest: "SkillChest"
        case .back: "SkillBack"
        case .shoulders: "SkillShoulders"
        case .biceps: "SkillBiceps"
        case .triceps: "SkillTriceps"
        case .forearms: "SkillForearms"
        case .quads: "SkillQuads"
        case .hamstrings: "SkillHamstrings"
        case .glutes: "SkillGlutes"
        case .calves: "SkillCalves"
        case .core: "SkillCore"
        case .endurance: "SkillEndurance"
        case .conditioning: "SkillConditioning"
        case .flexibility: "SkillFlexibility"
        case .prayer: "SkillPrayer"
        }
    }
}
