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
            .scaleEffect(skill.iconScale)
    }
}

extension Skill {
    /// Display scale that gives every skill icon the same drawn area as
    /// Flexibility, so no single icon catches the eye. Flexibility is the
    /// reference and stays at 1.0. Each value is
    /// sqrt(opaque area of Flexibility / opaque area of the icon), capped at
    /// 256 / the icon's longest visible side so it never leaves its canvas.
    /// `SkillIconScaleTests` recomputes this from the committed PNGs, so
    /// adding or redrawing an icon means updating this table.
    var iconScale: CGFloat {
        switch self {
        case .chest: 0.90
        case .back: 1.00
        case .shoulders: 0.94
        case .biceps: 0.92
        case .triceps: 1.01
        case .forearms: 1.03
        case .quads: 0.91
        case .hamstrings: 0.85
        case .glutes: 0.87
        case .calves: 1.14
        case .core: 0.86
        case .endurance: 1.02
        case .conditioning: 0.89
        case .flexibility: 1.00
        case .prayer: 1.14
        }
    }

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
            .scaleEffect(subject.iconScale)
    }
}

extension LevelUpSubject {
    var iconScale: CGFloat {
        switch self {
        case .skill(let skill): skill.iconScale
        case .fitness: 1
        }
    }

    /// Lives in `SkillIcons.xcassets` so both notification extensions bundle it.
    var assetName: String {
        switch self {
        case .skill(let skill): skill.assetName
        case .fitness: "HeadlineFitness"
        }
    }
}

/// The rusted stone behind a fading skill. Three drawings of each, so tiles
/// beside each other do not match.
struct FadingStone: View {
    let skill: Skill
    let wear: SkillFading.Wear

    var body: some View {
        Image("FadingStone\(wear.rawValue)\((Skill.allCases.firstIndex(of: skill) ?? 0) % 3)")
            .resizable()
            .interpolation(.none)
            .antialiased(false)
    }
}
