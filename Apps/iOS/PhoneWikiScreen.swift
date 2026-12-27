import IronroadCore
import SwiftUI

enum PhoneWikiTopic: String, CaseIterable, Identifiable {
    case fitness, skills, kinetics, energy, movement, equipment
    var id: Self { self }
    var title: String {
        switch self {
        case .fitness: "Power & total level"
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
        case .kinetics: "Forging Kinetics and filling your pouch"
        case .energy: "Recovery, workout XP and Energy checks"
        case .movement: "Movement and your journey"
        case .equipment: "Your inventory, worn items and bonuses"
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
    /// Move Points cannot be earned or spent in a release build, so their
    /// topic only appears where the world is previewed.
    var showsWorldTopics = false
    var showsMixing = false
    var showsOutfits = false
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
                    ForEach(PhoneWikiTopic.allCases.filter { $0 != .movement || showsWorldTopics }) { item in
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
            paragraph("Power combines your primary and ancillary skills. Primary skills contribute 70%; ancillary skills contribute 30%. Every skill counts, including skills still at level 1. Total level adds all fifteen levels together.")
            HStack {
                number("Total level", skills.totalLevel)
                Divider()
                number("Power level", skills.fitnessLevel)
            }.frame(height: 62)
            heading("How your Power is calculated")
            ForEach(Skill.PowerGroup.allCases, id: \.self) { group in
                heading("\(group.displayName) · \(group.sharePercent)%")
                paragraph(group.skills.map(\.displayName).joined(separator: ", "))
            }
            paragraph("Average the levels within each group. Multiply the primary average by 70% and the ancillary average by 30%, add them, then round once to the nearest whole number. Each primary skill has about 2.67 times the influence of an ancillary skill. If every skill is level 40, Power is 40.")
            paragraph("Power ranges from 1 to 99. It describes your skill progression; it does not change the XP you earn or your combat stats.")
            let guide = FitnessLevelGuide(
                levelsBySkill: levels,
                totalXPBySkill: Dictionary(uniqueKeysWithValues: skills.snapshots.map { ($0.skill, $0.totalXP) }))
            if let next = guide.nextLevel {
                heading("Reach Power level \(next)")
                paragraph(guide.routes.isEmpty
                    ? "No single skill can reach the next Power level alone. Keep building several skills together."
                    : "These are all the single-skill routes to your next level. Home and the compact guide suggest the three needing the least experience. Smaller gains across several skills also combine; a skill already at 99 still contributes, but cannot gain more levels.")
                ForEach(guide.routes) { route in
                    HStack {
                        SkillIcon(skill: route.skill).frame(width: 25, height: 25)
                        Text(route.skill.displayName)
                        Spacer()
                        IronroadStyle.numberText("\(XPFormat.whole(route.xpNeeded)) XP", size: 13).foregroundStyle(IronroadStyle.muted)
                        Text("\(route.currentLevel) → \(route.targetLevel)").foregroundStyle(IronroadStyle.figure)
                    }.font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.cream)
                }
            } else {
                heading("Power level 99")
                paragraph("You have reached the highest Power level.")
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
                heading("Kinetics and pouches")
                paragraph("Your Kinetics share one inventory slot. Small balances show a few coins; above 15 they become a light pouch. At 60 the pouch is full, and at 250 it overflows. Drag that slot to arrange your inventory.")
            case .energy:
                paragraph("Energy runs up to 100 and represents your recovery reserves in Ironroad. Workouts use Energy; time and recorded sleep help restore it. After several long days without rest it can go below zero, down to -25, and rest brings it back. It is a game resource, separate from health and Kinetics.")
                heading("How Energy changes workout XP")
                paragraph("Your Energy at the start of a workout sets its XP multiplier. The workout then uses Energy, so the cost of that session does not lower its own starting tier.")
                paragraph("100 · Fresh legs: 110% of normal XP\n30–99 · Normal: 100% of normal XP\n10–29 · Low Energy: 75% of normal XP\n0–9 · Exhausted: 25% of normal XP")
                paragraph("For example, 1,000 XP before the Energy multiplier becomes 1,100 with Fresh legs, 1,000 at Normal, 750 at Low Energy or 250 at Exhausted. Even at zero Energy, a workout can still earn XP.")
                heading("Restoring your Energy")
                paragraph("Energy recovers by one point every three hours, up to 100. When you share sleep through Apple Health, recorded sleep restores more. With Sleep recovery off, Iron Road counts a standard 8-hour night (+24) each morning instead. Sleep restores Energy; it does not award skill XP.")
                paragraph("Longer workouts use more Energy. A workout costs between 8 and 35 points, set by how long it lasts, so a hard day on one muscle group does not hold back training a different one the next day. Below zero counts as Exhausted. Tap the Energy card to see your balance and recovery history. The card shows your reserves now; an earlier workout uses the balance at its own start.")
                heading("XP straight away")
                paragraph("When a workout arrives, Ironroad uses the latest Energy information it has to award XP straight away. If it cannot estimate your starting Energy, it awards normal XP provisionally, ready for a later check. With Sleep recovery on, that includes any workout that starts more than three days after you last opened Ironroad on your iPhone.")
                heading("Why XP can change later")
                paragraph("Sleep or workout information can arrive late. An Energy check can then correct the balance you had when you started and adjust the XP up or down. Look for Energy checks in your training history to see those changes.")
                paragraph("A downward Energy correction can reduce progress towards your next level, but it protects the skill levels you have already reached. This protection applies to Energy checks; it does not prevent every other kind of XP change.")
            case .movement:
                paragraph("Move Points are the resource for travelling through the world. They are separate from the Kinetics in your inventory.")
                heading("The road ahead")
                paragraph("The map is currently locked. Its dimmed tab means world travel is not yet available.")
            case .equipment:
                paragraph("Inventory holds the items you carry. Equipped items move out of your inventory and appear in Equipment, where you can inspect their active bonuses.")
                heading("Arrange your inventory")
                paragraph("Drag an item to an empty slot to move it. Drop it on another item to swap positions. Your arrangement is saved.")
                if showsOutfits {
                    heading("Lifting outfits")
                    ForEach(OutfitCopy.guide(), id: \.self) { paragraph($0) }
                        .accessibilityIdentifier("phone.wiki.outfits")
                }
                if showsMixing {
                    heading("Mixing")
                    paragraph("Choose Use on an ingredient, then tap another item in your inventory. Each recipe uses one of each ingredient. Mixing gives no XP or Kinetics, and shakes never pause decay.")
                    ForEach(ItemRecipeBook.builtIn.recipes) { recipe in
                        paragraph(recipe.inputs.map { ItemCatalog.name(of: $0.itemID) }.joined(separator: " + ")
                            + " → " + ItemCatalog.name(of: recipe.outputID))
                    }
                    .accessibilityIdentifier("phone.wiki.mixing.recipes")
                    heading("Drinks")
                    ForEach(ItemDrinking.guide, id: \.self) { paragraph($0) }
                        .accessibilityIdentifier("phone.wiki.drinks")
                }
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
