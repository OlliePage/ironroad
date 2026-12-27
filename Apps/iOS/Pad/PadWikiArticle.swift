import IronroadCore
import SwiftUI

/// One article of the guide, in two columns that scroll by themselves where
/// there is room for them. A short one is only as tall as its words.
struct PadWikiArticle: View {
    static let headingColour = Color(hex: 0xB3A680)

    let topic: PhoneWikiTopic
    @ObservedObject var skills: SkillGridViewModel
    let showsMixing: Bool
    let showsOutfits: Bool
    let width: CGFloat
    let least: CGFloat
    let most: CGFloat
    @State private var wordsHeight: CGFloat = 0

    private var padding: CGFloat { width >= 640 ? 18 : 14 }
    private var inner: CGFloat { width - 2 * padding }
    private var hasTwoColumns: Bool { inner >= 600 }
    private var besideWidth: CGFloat { inner >= 780 ? 332 : 310 }

    private var sections: [WikiArticle.Section] {
        WikiArticle.sections(of: topic, showsOutfits: showsOutfits, showsMixing: showsMixing)
    }

    var body: some View {
        switch topic {
        case .fitness:
            columns { PadWikiPower(part: hasTwoColumns ? .words : .all, skills: skills) } beside: {
                if hasTwoColumns { PadWikiPower(part: .levels, skills: skills) }
            }
        case .energy:
            // The table and what leads to it first, then what changes afterwards.
            let split = sections.firstIndex { $0.kind == .energyTiers }.map { $0 + 2 } ?? sections.count
            columns(besideShare: inner >= 780 ? 0.58 : 0.5, isRuled: true) { sectionViews(sections.prefix(split)) } beside: {
                sectionViews(sections.dropFirst(split))
            }
        case .equipment where showsMixing:
            let split = sections.firstIndex { $0.heading == "Mixing" } ?? sections.count
            columns { sectionViews(sections.prefix(split)) } beside: {
                PadWikiMixing(sections: Array(sections.dropFirst(split)))
            }
        default: short
        }
    }

    private var title: some View {
        PadSettingsWords(topic.title, size: PadPanes.Size.cardTitle, colour: IronroadStyle.figure)
    }

    /// A few paragraphs stop growing at a comfortable line, however wide the page.
    private var short: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                title
                sectionViews(sections[...])
            }
            .frame(maxWidth: PadPanes.readingWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsHeight = $0 }
        }
        .articleScroll(padding)
        .padWorkPane(padding: 0)
        .frame(height: max(0, min(most, max(least, wordsHeight + 2 * padding))))
    }

    @ViewBuilder
    private func columns<Words: View, Beside: View>(
        besideShare: CGFloat? = nil, isRuled: Bool = false,
        @ViewBuilder words: () -> Words, @ViewBuilder beside: () -> Beside
    ) -> some View {
        if hasTwoColumns {
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) { title; words() }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .articleScroll(padding)
                if isRuled {
                    Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.5)).frame(width: 1).padding(.vertical, padding)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: isRuled ? 22 : 14) { beside() }
                        .frame(maxWidth: .infinity, minHeight: most - 2 * padding, alignment: .topLeading)
                }
                .articleScroll(padding, leading: isRuled ? 22 : 4)
                .frame(width: besideShare.map { inner * $0 + padding } ?? besideWidth + padding + 4)
            }
            .padWorkPane(padding: 0)
            .frame(height: most)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) { title; words(); beside() }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .articleScroll(padding)
            .padWorkPane(padding: 0)
            .frame(height: most)
        }
    }

    private func sectionViews(_ sections: ArraySlice<WikiArticle.Section>) -> some View {
        ForEach(sections) { section in
            if let heading = section.heading { PadWikiHeading(heading) }
            switch section.kind {
            case .energyTiers: PadWikiEnergyTable()
            case .outfits:
                ForEach(section.paragraphs, id: \.self) { words in
                    // The one paragraph that lists the outfits is set as a table.
                    if words.contains("\n") { PadWikiOutfitTable() } else { PadSettingsWords(words) }
                }
                .accessibilityIdentifier(section.identifier ?? "")
            case .text, .recipes, .drinks: ForEach(section.paragraphs, id: \.self) { PadSettingsWords($0) }
            }
        }
    }
}

private extension View {
    func articleScroll(_ padding: CGFloat, leading: CGFloat? = nil) -> some View {
        scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .contentMargins(.vertical, padding, for: .scrollContent)
            .contentMargins(.leading, leading ?? padding, for: .scrollContent)
            .contentMargins(.trailing, padding, for: .scrollContent)
            .clipShape(RoundedRectangle(cornerRadius: PadPanes.cornerRadius))
    }
}

struct PadWikiHeading: View {
    let words: String
    init(_ words: String) { self.words = words }
    var body: some View { PadSettingsWords(words, size: 22, colour: PadWikiArticle.headingColour) }
}

// MARK: - Power & total level

private struct PadWikiPower: View {
    /// One column holds it all, with the two numbers near the top as on iPhone.
    enum Part { case words, levels, all }
    let part: Part
    @ObservedObject var skills: SkillGridViewModel

    var body: some View {
        switch part {
        case .words: words
        case .levels: numbers; routes
        case .all: words; routes
        }
    }

    @ViewBuilder
    private var words: some View {
        PadSettingsWords(WikiArticle.powerIsMadeOf)
        if part == .all { numbers }
        PadWikiHeading(WikiArticle.howPowerIsCalculated)
        ForEach(Skill.PowerGroup.allCases, id: \.self) { group in
            PadWikiHeading(WikiArticle.title(of: group))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 8)], alignment: .leading, spacing: 6) {
                ForEach(group.skills, id: \.self) { skill in
                    HStack(spacing: 8) {
                        SkillIcon(skill: skill).frame(width: 30, height: 30)
                        PadSettingsWords(skill.displayName).lineLimit(1)
                    }
                    .frame(height: 39)
                }
            }
            .padSettingsCard(padding: 12)
        }
        PadSettingsWords(WikiArticle.howGroupsCombine)
        PadSettingsWords(WikiArticle.whatPowerIsFor)
    }

    private var numbers: some View {
        HStack(spacing: 0) {
            number(WikiArticle.totalLevel, skills.totalLevel)
            Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.6)).frame(width: 1, height: 52)
            number(WikiArticle.powerLevel, skills.fitnessLevel)
        }
        .padding(.vertical, 12)
        .padSettingsStone()
    }

    @ViewBuilder
    private var routes: some View {
        let guide = WikiArticle.guide(from: skills.snapshots)
        VStack(alignment: .leading, spacing: 10) {
            if let next = guide.nextLevel {
                PadWikiHeading(WikiArticle.reach(next))
                PadSettingsWords(WikiArticle.routes(isEmpty: guide.routes.isEmpty), size: PadPanes.Size.small)
                // The routes share whatever height the card is given.
                VStack(spacing: 0) {
                    ForEach(guide.routes) { route($0).frame(minHeight: 34, maxHeight: 48) }
                }
            } else {
                PadWikiHeading(WikiArticle.highest)
                PadSettingsWords(WikiArticle.highestReached)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padSettingsCard()
    }

    private func number(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            IronroadStyle.numberText(XPFormat.whole(Double(value)), size: 32).foregroundStyle(IronroadStyle.figure)
            IronroadStyle.numberText(label, size: PadPanes.Size.caption).foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private func route(_ route: FitnessLevelGuide.Route) -> some View {
        HStack(spacing: 7) {
            SkillIcon(skill: route.skill).frame(width: 28, height: 28)
            IronroadStyle.numberText(route.skill.displayName, size: PadPanes.Size.body).foregroundStyle(IronroadStyle.cream)
                .layoutPriority(1)
            Spacer(minLength: 0)
            IronroadStyle.numberText("\(XPFormat.whole(route.xpNeeded)) XP", size: PadPanes.Size.caption)
                .foregroundStyle(IronroadStyle.muted)
                .minimumScaleFactor(0.8)
            HStack(spacing: 0) {
                level("\(route.currentLevel)").frame(width: 22, alignment: .trailing)
                level("→").frame(width: 24)
                level("\(route.targetLevel)").frame(width: 22, alignment: .trailing)
            }
        }
        .lineLimit(1)
        .frame(maxHeight: .infinity)
    }

    private func level(_ words: String) -> some View {
        IronroadStyle.numberText(words, size: PadPanes.Size.body).foregroundStyle(IronroadStyle.figure)
    }
}

// MARK: - Tables

private struct PadWikiEnergyTable: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(WikiArticle.energyTiers) { tier in
                if tier.id != WikiArticle.energyTiers.first?.id { PadSettingsLine() }
                HStack(spacing: 6) {
                    PadSettingsWords(tier.range, colour: IronroadStyle.figure).frame(minWidth: 52, alignment: .leading)
                        .fixedSize(horizontal: true, vertical: false)
                    PadSettingsWords(tier.name).fixedSize()
                    Spacer(minLength: 0)
                    PadSettingsWords(tier.share, colour: IronroadStyle.figure).multilineTextAlignment(.trailing)
                }
                .frame(minHeight: 48)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .padSettingsStone()
    }
}

private struct PadWikiOutfitTable: View {
    var body: some View {
        let rows = OutfitCopy.guideRows()
        VStack(spacing: 0) {
            ForEach(rows) { row in
                if row.id != rows.first?.id { PadSettingsLine() }
                ViewThatFits(in: .horizontal) {
                    line(row) {
                        HStack(spacing: 12) {
                            gain(row.piece).fixedSize()
                            gain(row.allFive).fixedSize().frame(minWidth: 134, alignment: .trailing)
                        }
                    }
                    line(row) { VStack(alignment: .trailing, spacing: 2) { gain(row.piece); gain(row.allFive) } }
                }
                .frame(minHeight: 60)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .padSettingsStone()
    }

    private func line<Gains: View>(_ row: OutfitCopy.GuideRow, @ViewBuilder gains: () -> Gains) -> some View {
        HStack(spacing: 12) {
            // The body piece stands for the outfit.
            if let piece = OutfitLadder.live.pieces(in: row.grade).first(where: { $0.slot == .body }) {
                ItemArtwork(itemID: piece.id).frame(width: 44, height: 44)
            }
            VStack(alignment: .leading, spacing: 1) {
                IronroadStyle.numberText(row.grade.displayName, size: PadPanes.Size.body).foregroundStyle(IronroadStyle.cream)
                IronroadStyle.numberText(row.opensAt, size: PadPanes.Size.caption).foregroundStyle(IronroadStyle.muted)
            }
            .fixedSize()
            Spacer(minLength: 0)
            gains()
        }
    }

    private func gain(_ words: String) -> some View {
        IronroadStyle.numberText(words, size: PadPanes.Size.body).foregroundStyle(IronroadStyle.figure)
    }
}

// MARK: - Mixing and drinks

private struct PadWikiMixing: View {
    let sections: [WikiArticle.Section]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(sections.filter { $0.kind != .drinks }) { section in
                if let heading = section.heading { PadWikiHeading(heading) }
                if section.kind == .recipes {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(ItemRecipeBook.builtIn.recipes) { recipe in
                            PadSettingsLine()
                            pictures(of: recipe).padding(.top, 12)
                            PadSettingsWords(WikiArticle.words(for: recipe), size: PadPanes.Size.small)
                                .padding(.top, 4).padding(.bottom, 12)
                        }
                    }
                    .accessibilityIdentifier(section.identifier ?? "")
                } else {
                    ForEach(section.paragraphs, id: \.self) { PadSettingsWords($0) }
                }
            }
        }
        .padSettingsCard()
        ForEach(sections.filter { $0.kind == .drinks }) { section in
            VStack(alignment: .leading, spacing: 12) {
                if let heading = section.heading { PadWikiHeading(heading) }
                ForEach(section.paragraphs, id: \.self) { PadSettingsWords($0) }
                    .accessibilityIdentifier(section.identifier ?? "")
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .padSettingsCard()
        }
    }

    private func pictures(of recipe: ItemRecipe) -> some View {
        HStack(spacing: 10) {
            ForEach(Array(recipe.inputs.enumerated()), id: \.offset) { index, input in
                if index > 0 { sign("+") }
                ItemArtwork(itemID: input.itemID).frame(width: 36, height: 36)
            }
            sign("→")
            ItemArtwork(itemID: recipe.outputID).frame(width: 36, height: 36)
        }
    }

    private func sign(_ words: String) -> some View {
        IronroadStyle.numberText(words, size: 22).foregroundStyle(IronroadStyle.muted)
    }
}
