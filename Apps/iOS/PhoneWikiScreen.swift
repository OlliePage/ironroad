import IronroadCore
import SwiftUI

enum PhoneWikiTopic: String, CaseIterable, Identifiable {
    case fitness, skills, kinetics, energy, movement, equipment
    var id: Self { self }
    var title: String {
        switch self {
        case .fitness: "Fitness & total level"
        case .skills: "Skills & XP"
        case .kinetics: "Kinetics"
        case .energy: "Energy"
        case .movement: "Move Points"
        case .equipment: "Equipment"
        }
    }
    var subtitle: String {
        switch self {
        case .fitness: "Why the two numbers are different"
        case .skills: "Training, levels and progress"
        case .kinetics: "Forging coins and filling your pouch"
        case .energy: "Recovery and your reserves"
        case .movement: "Movement and your journey"
        case .equipment: "Your bag, worn items and bonuses"
        }
    }
    var icon: String {
        switch self {
        case .fitness: "EquipmentWeapon"
        case .skills: "SkillChest"
        case .kinetics: "KineticCoin"
        case .energy: "RecoveryEnergyBoot"
        case .movement: "NavMap"
        case .equipment: "NavEquipment"
        }
    }
}

struct PhoneWikiScreen: View {
    @ObservedObject var skills: SkillGridViewModel
    @Binding var topic: PhoneWikiTopic?
    private var levels: [Skill: Int] { Dictionary(uniqueKeysWithValues: skills.snapshots.map { ($0.skill, $0.level) }) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let topic {
                    Button { self.topic = nil } label: {
                        Text("‹ Wiki").font(IronroadStyle.gameFont(size: 16))
                    }.buttonStyle(.plain).foregroundStyle(IronroadStyle.header)
                        .accessibilityIdentifier("phone.wiki.back")
                    Text(topic.title).font(IronroadStyle.gameFont(size: 27)).foregroundStyle(IronroadStyle.figure)
                    if topic == .fitness { fitnessArticle }
                    else { topicArticle(topic) }
                } else {
                    HStack(spacing: 14) {
                        PhoneWikiIcon().frame(width: 49, height: 43)
                        Text("A guide to Ironroad").font(IronroadStyle.gameFont(size: 21))
                    }.foregroundStyle(IronroadStyle.header).padding(.bottom, 3)
                    ForEach(PhoneWikiTopic.allCases) { item in
                        Button { topic = item } label: {
                            HStack(spacing: 12) {
                                Image(item.icon).resizable().interpolation(.none).scaledToFit().frame(width: 32, height: 32)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                                    Text(item.subtitle).font(.system(size: 11)).foregroundStyle(IronroadStyle.muted)
                                }
                                Spacer(minLength: 0)
                            }.frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("phone.wiki.topic.\(item.rawValue)")
                        Divider().overlay(IronroadStyle.phoneBronze.opacity(0.3))
                    }
                }
            }.padding(.horizontal, 15).padding(.vertical, 10)
        }
        .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        .background { PhoneDestinationBackground() }
        .accessibilityIdentifier(topic.map { "phone.wiki.article.\($0.rawValue)" } ?? "phone.wiki.index")
    }

    private var fitnessArticle: some View {
        VStack(alignment: .leading, spacing: 14) {
            paragraph("All fifteen skills contribute to Fitness, including Chest and Prayer. Total level simply adds them; Fitness weights them, with extra emphasis on your lowest lifting skill.")
            HStack {
                number("Total level", skills.totalLevel)
                Divider()
                number("Fitness level", skills.fitnessLevel)
            }.frame(height: 62)
            heading("How your Fitness is calculated")
            paragraph("A quarter comes from your lifting average, a quarter from your lowest lifting skill, 40% from Endurance and Conditioning, and 10% from Flexibility and Prayer. The result is rounded down.")
            VStack(spacing: 8) {
                contribution("Lifting average · 25%", Double(Skill.lifting.reduce(0) { $0 + (levels[$1] ?? 1) }) / Double(Skill.lifting.count) * 0.25)
                contribution("Lowest lifting · 25%", Double(Skill.lifting.map { levels[$0] ?? 1 }.min() ?? 1) * 0.25)
                contribution("Cardio average · 40%", Double((levels[.endurance] ?? 1) + (levels[.conditioning] ?? 1)) * 0.2)
                contribution("Flexibility / Prayer · 10%", Double((levels[.flexibility] ?? 1) + (levels[.prayer] ?? 1)) * 0.05)
            }
            let guide = FitnessLevelGuide(levelsBySkill: levels)
            if let next = guide.nextLevel {
                heading("Reach Fitness level \(next)")
                paragraph(guide.routes.isEmpty
                    ? "No single skill can reach the next Fitness level alone. Keep building several skills together."
                    : "These are all the single-skill routes to your next level. Home and the compact guide suggest the three needing the fewest levels. Smaller gains across several skills also combine; a skill already at 99 still contributes, but cannot gain more levels.")
                ForEach(guide.routes) { route in
                    HStack {
                        SkillIcon(skill: route.skill).frame(width: 25, height: 25)
                        Text(route.skill.displayName)
                        Spacer()
                        Text("\(route.currentLevel) → \(route.targetLevel)").foregroundStyle(IronroadStyle.figure)
                    }.font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.cream)
                }
            } else {
                heading("Fitness level 99")
                paragraph("You have reached the highest Fitness level.")
            }
        }
    }

    private func topicArticle(_ topic: PhoneWikiTopic) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            switch topic {
            case .skills:
                paragraph("Training earns XP in the skills used by that workout. Open a skill to see the workouts behind its progress and the XP needed for its next level.")
                heading("Levels 1–99")
                paragraph("Each new level needs more XP than the last. Total level is the sum of all fifteen skill levels, up to 1,485. Corrections to a workout can also correct its XP.")
            case .kinetics:
                paragraph("Every 4,000 eligible workout XP forges one Kinetic. Your skill XP stays with your skills, and unfinished forge progress carries into the next workout.")
                heading("Coins and pouches")
                paragraph("Your coins share one inventory slot. Small balances show coins; above 15 they become a light pouch. At 60 the pouch is full, and at 250 it overflows. Drag that slot to arrange your bag.")
            case .energy:
                paragraph("Energy is a game resource from 0 to 100. It represents your recovery reserves, separately from health, Kinetics and Move Points.")
                heading("Recovery")
                paragraph("Energy can recover over time and through sleep when sleep sharing is enabled. Sleep restores this resource; it does not earn skill XP. You can inspect recovery in the Energy detail view.")
            case .movement:
                paragraph("Move Points are the resource for travelling through the world. They are separate from the Kinetics in your inventory.")
                heading("The road ahead")
                paragraph("The map is currently locked. Its dimmed tab means world travel is not yet available.")
            case .equipment:
                paragraph("Inventory holds the items you carry. Equipped items move out of the bag and appear in Equipment, where you can inspect their active bonuses.")
                heading("Arrange your bag")
                paragraph("Drag an item to an empty slot to move it. Drop it on another item to swap positions. Your arrangement is saved.")
            case .fitness: EmptyView()
            }
        }
    }
    private func heading(_ text: String) -> some View { Text(text).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.header) }
    private func paragraph(_ text: String) -> some View { Text(text).font(.system(size: 13)).foregroundStyle(IronroadStyle.cream).lineSpacing(4).fixedSize(horizontal: false, vertical: true) }
    private func number(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(IronroadStyle.gameFont(size: 31)).foregroundStyle(IronroadStyle.figure)
            Text(label).font(.system(size: 11)).foregroundStyle(IronroadStyle.header)
        }.frame(maxWidth: .infinity)
    }
    private func contribution(_ label: String, _ amount: Double) -> some View {
        HStack { Text(label); Spacer(); Text(String(format: "%.2f", amount)).foregroundStyle(IronroadStyle.figure) }
            .font(.system(size: 11)).foregroundStyle(IronroadStyle.cream)
    }
}
