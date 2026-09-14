import IronroadCore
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

extension Skill {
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

/// Artwork for a level-up subject: the skill's pixel illustration, or the
/// Fitness headline's weapon, the same art the Fitness guide and the Watch
/// complication already use for that level.
struct LevelUpSubjectIcon: View {
    let subject: LevelUpSubject

    var body: some View {
        Image(subject.assetName)
            .resizable()
            .interpolation(.none)
            .antialiased(false)
            .aspectRatio(contentMode: .fit)
            .accessibilityHidden(true)
    }
}

extension LevelUpSubject {
    /// Lives in `SkillIcons.xcassets` so both notification extensions bundle it.
    var assetName: String {
        switch self {
        case .skill(let skill): skill.assetName
        case .fitness: "HeadlineFitness"
        }
    }
}
