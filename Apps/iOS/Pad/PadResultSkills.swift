import IronroadCore
import SwiftUI

/// The raised skills. A few are pictures the height the panel has to spare;
/// many are lines, so that all of them are seen at once.
struct PadLevelCards: View {
    let rows: [WorkoutOutcomeSkillProgression]
    let width: CGFloat
    let boosted: Set<Skill>

    var body: some View {
        let grid = LevelCardGrid.make(count: rows.count, width: width)
        let isSmall = grid.cardWidth(in: width) < 225
        VStack(alignment: .leading, spacing: 12) {
            Text("SKILLS GROWN")
                .font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.figure)
            PadRows(items: rows, columns: grid.columns) { row in
                card(row, look: grid.card, isSmall: isSmall)
                    .stoneSurface(IronroadStyle.well, border: IronroadStyle.phoneBronze, cornerRadius: 6,
                                  seed: 9_500 + UInt64(Skill.allCases.firstIndex(of: row.skill) ?? 0))
                    .muscleMemoryEdge(boosted.contains(row.skill), cornerCut: 5)
                    .accessibilityIdentifier("phone.outcome.level-reward.\(row.skill.rawValue)")
            }
        }
    }

    @ViewBuilder
    private func card(_ row: WorkoutOutcomeSkillProgression, look: LevelCardGrid.Card, isSmall: Bool) -> some View {
        switch look {
        case .tall:
            VStack(spacing: 10) {
                name(row, size: 24)
                SkillIcon(skill: row.skill)
                    .frame(minWidth: 72, maxWidth: 192, minHeight: 72, maxHeight: 192)
                levels(row, size: 40)
                gained(row, size: 16)
            }
            .padding(.vertical, 16).padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 206, maxHeight: 337)
        case .banner:
            HStack(spacing: 32) {
                SkillIcon(skill: row.skill)
                    .frame(minWidth: 110, maxWidth: 192, minHeight: 110, maxHeight: 192)
                VStack(alignment: .leading, spacing: 12) {
                    name(row, size: 28)
                    levels(row, size: 56)
                    gained(row, size: 18)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 160, maxHeight: 230)
        case .line:
            HStack(spacing: isSmall ? 10 : 14) {
                SkillIcon(skill: row.skill)
                    .frame(minWidth: 48, maxWidth: isSmall ? 56 : 88, minHeight: 48, maxHeight: 88)
                VStack(alignment: .leading, spacing: 6) {
                    name(row, size: 20)
                    levels(row, size: isSmall ? 28 : 34)
                    gained(row, size: 15)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, isSmall ? 10 : 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 112, maxHeight: 150)
        }
    }

    private func name(_ row: WorkoutOutcomeSkillProgression, size: CGFloat) -> some View {
        Text(row.skill.displayName).font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.cream)
            .lineLimit(1).minimumScaleFactor(0.7)
    }

    private func levels(_ row: WorkoutOutcomeSkillProgression, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.2) {
            Text("\(row.levelBefore)").foregroundStyle(IronroadStyle.muted)
            Text("→").font(IronroadStyle.gameFont(size: size * 0.6)).foregroundStyle(IronroadStyle.header)
            Text("\(row.levelAfter)").foregroundStyle(IronroadStyle.figure)
        }
        .font(IronroadStyle.gameFont(size: size))
        .fixedSize()
    }

    private func gained(_ row: WorkoutOutcomeSkillProgression, size: CGFloat) -> some View {
        Text(PhoneWorkoutOutcomeScreen.levelsGained(row))
            .font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.levelUp)
            .lineLimit(1).fixedSize()
    }
}

/// What the workout paid each skill, all of it in view.
struct PadSkillXP: View {
    let title: String
    let awards: [WorkoutOutcomeSkillAward]
    let width: CGFloat

    var body: some View {
        let columns = LevelCardGrid.tileColumns(count: awards.count, width: width)
        let tile = (width - LevelCardGrid.gap * CGFloat(columns - 1)) / CGFloat(columns)
        VStack(alignment: .leading, spacing: 12) {
            PadMomentLabel(title)
            PadRows(items: awards, columns: columns) { award in
                HStack(spacing: 12) {
                    SkillIcon(skill: award.skill).frame(width: 38, height: 38)
                    if tile >= 236 {
                        name(award)
                        Spacer(minLength: 4)
                        xp(award)
                    } else {
                        VStack(alignment: .leading, spacing: 4) { name(award); xp(award) }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 62)
                .stoneSurface(IronroadStyle.well, border: IronroadStyle.phoneBronze.opacity(0.64), cornerRadius: 5,
                              seed: UInt64(9_200 + (Skill.allCases.firstIndex(of: award.skill) ?? 0)))
                .muscleMemoryEdge(award.muscleMemoryBonusXP > 0, cornerCut: 4)
                .accessibilityIdentifier("phone.outcome.skill-award.\(award.skill.rawValue)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func name(_ award: WorkoutOutcomeSkillAward) -> some View {
        Text(award.skill.displayName).font(IronroadStyle.gameFont(size: PadPanes.Size.body))
            .foregroundStyle(IronroadStyle.cream).lineLimit(1).minimumScaleFactor(0.7)
    }

    private func xp(_ award: WorkoutOutcomeSkillAward) -> some View {
        IronroadStyle.numberText("+\(XPFormat.whole(award.xpAwarded)) XP", size: PadPanes.Size.body)
            .foregroundStyle(IronroadStyle.figure).fixedSize()
    }
}

/// Equal cards in rows. Not a lazy grid, which gives every row the height it
/// asks for and so cannot let the cards fill what is left of a panel.
struct PadRows<Item, Card: View>: View {
    let items: [Item]
    let columns: Int
    var spacing = LevelCardGrid.gap
    @ViewBuilder let card: (Item) -> Card

    var body: some View {
        VStack(spacing: spacing) {
            ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { start in
                HStack(spacing: spacing) {
                    ForEach(start..<min(start + columns, items.count), id: \.self) { index in card(items[index]) }
                    ForEach(0..<max(0, start + columns - items.count), id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
            }
        }
    }
}

/// The recorded changes, for a workout, a stats update or a fading warning.
struct PadSkillChanges {
    var rows: [WorkoutOutcomeSkillProgression] = []
    var showsRows = true
    var isForecast = false
    var forecastAt: Date?
    var before: String?
    var after: [String] = []
    var wallet: KineticsWallet?
}

struct PadDetails: View {
    let title: String?
    let bonuses: [SessionBonus]
    let facts: PadSkillChanges
    let width: CGFloat

    /// The pouch stands beside a short list and beneath a long one.
    private static let walletWidth: CGFloat = 226
    private var isWide: Bool { width >= 580 }
    private var columns: Int { isWide && facts.rows.count > 3 ? 2 : 1 }
    private var walletIsBeside: Bool { isWide && columns == 1 && facts.showsRows }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(bonuses) { PhoneBonusWeekendReceiptLine(bonus: $0, nameSize: PadPanes.Size.caption) }
            if facts.showsRows || facts.wallet != nil {
                if let title { PadMomentLabel(title) }
                Group {
                    if walletIsBeside {
                        HStack(spacing: 24) {
                            changes
                            if let wallet = facts.wallet {
                                pouch(wallet, fills: true).frame(width: Self.walletWidth)
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 16) {
                            if facts.showsRows { changes }
                            if let wallet = facts.wallet { pouch(wallet, fills: false) }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze.opacity(0.5),
                              cornerRadius: 6, seed: 9_180)
                .containerIdentifier("phone.outcome.details")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var changes: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let before = facts.before {
                Text(before).font(IronroadStyle.gameFont(size: PadPanes.Size.small)).foregroundStyle(IronroadStyle.cream)
            }
            Text(PhoneWorkoutOutcomeScreen.changesHeading(isForecast: facts.isForecast, forecastAt: facts.forecastAt))
                .font(IronroadStyle.gameFont(size: PadPanes.Size.caption)).tracking(0.6)
                .foregroundStyle(IronroadStyle.header)
            if facts.rows.isEmpty {
                Text(PhoneWorkoutOutcomeScreen.noChanges)
                    .font(IronroadStyle.gameFont(size: PadPanes.Size.small)).foregroundStyle(IronroadStyle.muted)
            }
            // Down one column and then the other, as a list is read.
            let perColumn = (facts.rows.count + columns - 1) / columns
            HStack(alignment: .top, spacing: 28) {
                ForEach(0..<columns, id: \.self) { column in
                    VStack(spacing: 12) {
                        ForEach(facts.rows.dropFirst(column * perColumn).prefix(perColumn), id: \.skill, content: change)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if !facts.after.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(facts.after, id: \.self) { Text($0) }
                }
                .font(IronroadStyle.gameFont(size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func change(_ row: WorkoutOutcomeSkillProgression) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.4)).frame(height: 1).padding(.bottom, 5)
            HStack(spacing: 8) {
                Text(row.skill.displayName).foregroundStyle(IronroadStyle.cream).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Text(PhoneWorkoutOutcomeScreen.levelLine(row))
                    .foregroundStyle(row.levelChange < 0 ? IronroadStyle.decayText : IronroadStyle.cream)
                    .fixedSize()
            }
            .font(IronroadStyle.gameFont(size: PadPanes.Size.body))
            IronroadStyle.numberText(PhoneWorkoutOutcomeScreen.xpLine(row, isForecast: facts.isForecast),
                                     size: PadPanes.Size.small)
                .foregroundStyle(IronroadStyle.muted)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func pouch(_ wallet: KineticsWallet, fills: Bool) -> some View {
        HStack(spacing: 16) {
            KineticCoin().frame(width: 44, height: 44)
                .shadow(color: .orange.opacity(0.3), radius: 7)
            VStack(alignment: .leading, spacing: 8) {
                IronroadStyle.numberText(KineticsWalletView.balance(wallet), size: PadPanes.Size.body)
                    .foregroundStyle(IronroadStyle.figure)
                ProgressView(value: wallet.progress).tint(IronroadStyle.figure)
                IronroadStyle.numberText(KineticsWalletView.progress(wallet), size: PadPanes.Size.caption)
                    .foregroundStyle(IronroadStyle.cream)
            }
        }
        .padding(14)
        .frame(maxWidth: fills ? .infinity : 420, maxHeight: fills ? .infinity : nil)
        .background(IronroadStyle.well, in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).stroke(IronroadStyle.phoneBronze.opacity(0.7)) }
        .accessibilityIdentifier("kinetics.wallet")
    }
}
