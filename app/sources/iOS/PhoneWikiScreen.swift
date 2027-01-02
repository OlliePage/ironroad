import IronroadCore
import SwiftUI

enum PhoneWikiTopic: String, CaseIterable, Identifiable {
    case fitness, skills, kinetics, energy, movement, equipment
    var id: Self { self }
    /// Move Points are left out while the world is closed.
    static func shown(withWorld: Bool) -> [Self] { allCases.filter { $0 != .movement || withWorld } }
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let topic {
                    Button { self.topic = nil } label: {
                        Text("‹ Wiki").font(IronroadStyle.gameFont(size: 16))
                    }.buttonStyle(.plain).foregroundStyle(IronroadStyle.header)
                        .accessibilityIdentifier("phone.wiki.back")
                        .swipesBack { self.topic = nil }
                    Text(topic.title).font(IronroadStyle.gameFont(size: 27)).foregroundStyle(IronroadStyle.figure)
                    if topic == .fitness { fitnessArticle }
                    else { topicArticle(topic) }
                } else {
                    HStack(spacing: 14) {
                        PhoneWikiIcon().frame(width: 49, height: 43)
                        Text(WikiArticle.guideTitle).font(IronroadStyle.gameFont(size: 21))
                    }.foregroundStyle(IronroadStyle.header).padding(.bottom, 3)
                    ForEach(PhoneWikiTopic.shown(withWorld: showsWorldTopics)) { item in
                        Button { topic = item } label: {
                            HStack(spacing: 12) {
                                Image(item.icon).resizable().interpolation(.none).scaledToFit().frame(width: 32, height: 32)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                                    Text(item.subtitle).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.muted)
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
            paragraph(WikiArticle.powerIsMadeOf)
            HStack {
                number(WikiArticle.totalLevel, skills.totalLevel)
                Divider()
                number(WikiArticle.powerLevel, skills.fitnessLevel)
            }.frame(height: 62)
            heading(WikiArticle.howPowerIsCalculated)
            ForEach(Skill.PowerGroup.allCases, id: \.self) { group in
                heading(WikiArticle.title(of: group))
                paragraph(group.skills.map(\.displayName).joined(separator: ", "))
            }
            paragraph(WikiArticle.howGroupsCombine)
            paragraph(WikiArticle.whatPowerIsFor)
            let guide = WikiArticle.guide(from: skills.snapshots)
            if let next = guide.nextLevel {
                heading(WikiArticle.reach(next))
                paragraph(WikiArticle.routes(isEmpty: guide.routes.isEmpty))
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
                heading(WikiArticle.highest)
                paragraph(WikiArticle.highestReached)
            }
        }
    }

    private func topicArticle(_ topic: PhoneWikiTopic) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(WikiArticle.sections(of: topic, showsOutfits: showsOutfits, showsMixing: showsMixing)) { section in
                if let title = section.heading { heading(title) }
                switch section.identifier {
                case nil: paragraphs(section)
                case let identifier?: paragraphs(section).accessibilityIdentifier(identifier)
                }
            }
        }
    }
    private func paragraphs(_ section: WikiArticle.Section) -> some View {
        ForEach(section.paragraphs, id: \.self) { paragraph($0) }
    }
    private func heading(_ text: String) -> some View { Text(text).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.header) }
    private func paragraph(_ text: String) -> some View { Text(text).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.cream).lineSpacing(4).fixedSize(horizontal: false, vertical: true) }
    private func number(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(IronroadStyle.gameFont(size: 31)).foregroundStyle(IronroadStyle.figure)
            Text(label).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.header)
        }.frame(maxWidth: .infinity)
    }
    private func contribution(_ label: String, _ amount: Double) -> some View {
        HStack { Text(label); Spacer(); Text(String(format: "%.2f", amount)).foregroundStyle(IronroadStyle.figure) }
            .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.cream)
    }
}
