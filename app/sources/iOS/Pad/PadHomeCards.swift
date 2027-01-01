import IronroadCore
import SwiftUI

/// What Home's iPad cards are made of: the stone of the iPhone's, and the dark
/// green of the one whose page is open beside it.
enum PadHomeStone {
    static let corner: CGFloat = 7
    static let rule = IronroadStyle.muted.opacity(0.28)
    static let divider = IronroadStyle.phoneBronze.opacity(0.5)
    static let slot = Color(red: 0.16, green: 0.18, blue: 0.145).opacity(0.42)
    static let slotEdge = IronroadStyle.muted.opacity(0.5)
    static let brown = IronroadStyle.phoneRail.opacity(0.9)
    static let brownEdge = IronroadStyle.phoneBronze.opacity(0.6)
    static let chosenDay = Color(hex: 0x5A4A2A)
}

private struct PadHomeIsShortKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// A page with little height, such as an 11-inch iPad's on its side: the
    /// same cards, closer together.
    var padHomeIsShort: Bool {
        get { self[PadHomeIsShortKey.self] }
        set { self[PadHomeIsShortKey.self] = newValue }
    }
}

private struct PadHomeCardSurface: ViewModifier {
    let isChosen: Bool
    let gap: CGFloat?
    let seed: UInt64
    let padding: CGFloat?
    @Environment(\.padHomeIsShort) private var isShort

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, padding ?? (isShort ? 13 : 16))
            .padding(.vertical, padding ?? (isShort ? 11 : 16))
            .background {
                if isChosen {
                    RoundedRectangle(cornerRadius: PadHomeStone.corner).fill(PadPanes.neck)
                } else {
                    Color.clear.stoneSurface(IronroadStyle.phoneRail.opacity(0.93), border: IronroadStyle.phoneBevelDark,
                                             cornerRadius: PadHomeStone.corner, seed: seed)
                }
            }
            .padChosen(isChosen, joins: gap == nil ? nil : .trailing, gap: gap ?? 0, cornerRadius: PadHomeStone.corner)
    }
}

extension View {
    /// `joins` is the gap to the pane the card opened. Where that pane is not
    /// beside it, a chosen card has only its outline.
    func padHomeCard(isChosen: Bool = false, joins gap: CGFloat? = nil, seed: UInt64, padding: CGFloat? = nil) -> some View {
        modifier(PadHomeCardSurface(isChosen: isChosen, gap: gap, seed: seed, padding: padding))
    }

    /// The bronze button of Home's pages: "Set up", "XP breakdown ›".
    func padHomeBronzeButton(height: CGFloat = 46) -> some View {
        foregroundStyle(IronroadStyle.figure)
            .shadow(color: .black, radius: 0, x: 1, y: 1)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(IronroadStyle.phoneSelectedTile, in: RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: 0xA67C45), lineWidth: 1.5) }
            .contentShape(Rectangle())
    }
}

/// "RECENT PROGRESS" with "CURRENT LEVELS" opposite.
struct PadHomeHeading: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 8) {
            SectionLabel(title, colour: IronroadStyle.muted, size: PadPanes.Size.caption)
            Spacer(minLength: 4)
            SectionLabel(detail, colour: IronroadStyle.muted, size: PadPanes.Size.caption)
        }
        .lineLimit(1)
    }
}

/// Power, what raises it next, and the workout that does.
struct PadHomeProgressCard: View {
    let home: PhoneHomeScreen
    @ObservedObject var viewModel: SkillGridViewModel
    /// Across the page: everything on one or two lines, for a stacked Home.
    let isAcross: Bool
    let openSession: (String) -> Void

    var body: some View {
        Group {
            if isAcross {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        heading
                        power
                    }
                    .padding(.trailing, 10)
                    Rectangle().fill(PadHomeStone.divider).frame(width: 1)
                    figures(badge: true).frame(maxWidth: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 10) {
                    HStack {
                        heading
                        Spacer(minLength: 4)
                        badge
                    }
                    HStack(spacing: 14) {
                        power.frame(width: 104, alignment: .leading).frame(maxHeight: .infinity, alignment: .top)
                        Rectangle().fill(PadHomeStone.divider).frame(width: 1)
                        figures(badge: false).frame(maxWidth: .infinity)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padHomeCard(seed: 4_100)
    }

    private var heading: some View {
        SectionLabel("Your progress", colour: IronroadStyle.muted, size: PadPanes.Size.caption).lineLimit(1).fixedSize()
    }

    private var badge: some View { PhoneHomeConnectionBadge(state: home.connectionState, textSize: PadPanes.Size.caption) }

    @ViewBuilder
    private var power: some View {
        let number = HStack(spacing: 10) {
            Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit().frame(width: 44, height: 44)
            Text("\(viewModel.headline.primaryValue)").font(IronroadStyle.gameFont(size: 40)).foregroundStyle(IronroadStyle.figure)
                .contentTransition(.numericText())
        }
        Group {
            if isAcross {
                HStack(spacing: 12) {
                    number
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(HomeHeadline.primaryTitle.split(separator: " "), id: \.self) { word in
                            SectionLabel(String(word), colour: IronroadStyle.muted, size: PadPanes.Size.caption)
                        }
                        best
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(HomeHeadline.primaryTitle, colour: IronroadStyle.muted, size: PadPanes.Size.caption)
                    number
                    best
                }
            }
        }
        .fixedSize()
        .accessibilityIdentifier("phone.home.fitness")
    }

    @ViewBuilder
    private var best: some View {
        if let best = viewModel.bestFitnessLevel {
            Text("best \(best)").font(IronroadStyle.gameFont(size: PadPanes.Size.body)).foregroundStyle(IronroadStyle.fadedLevel)
        }
    }

    @ViewBuilder
    private func figures(badge showsBadge: Bool) -> some View {
        if let forecast = home.forecast, let model = forecast.homeModel, let nextPower = model.nextPower {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(nextPower.uppercased()).font(IronroadStyle.gameFont(size: 18)).lineLimit(1).foregroundStyle(IronroadStyle.figure)
                    Spacer(minLength: 4)
                    if showsBadge { badge }
                }
                XPForecastProgressBar(earned: model.powerProgress, planned: model.powerPlannedGain)
                nextSession(model, in: forecast)
            }
            .containerIdentifier("phone.home.fitness-routes")
        } else {
            home.fitnessRoutes(isPad: true, headingHeight: showsBadge ? 34 : nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topTrailing) { if showsBadge { badge } }
                .containerIdentifier("phone.home.fitness-routes")
        }
    }

    @ViewBuilder
    private func nextSession(_ model: XPForecastHomeModel, in forecast: XPForecastPhoneStore) -> some View {
        if let when = model.nextSessionWhen, let title = model.nextSessionTitle, let levels = model.nextSessionLevels,
           let planID = model.nextSessionPlanID, forecast.thisWeek?.sessions.contains(where: { $0.planID == planID }) == true {
            Button { openSession(planID) } label: {
                let day = SectionLabel(when, colour: IronroadStyle.muted, size: PadPanes.Size.caption)
                let name = Text(title).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                let worth = HStack(spacing: 12) {
                    Text(levels).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.progress)
                    PhoneLinkChevron().foregroundStyle(IronroadStyle.cream)
                }
                .fixedSize()
                Group {
                    if isAcross {
                        HStack(spacing: 12) { day.fixedSize(); name; Spacer(minLength: 4); worth }
                    } else {
                        // A long name has the line below to itself but for the levels.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 4) { day; name }
                                Spacer(minLength: 0)
                                worth
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                day
                                HStack(spacing: 8) { name; Spacer(minLength: 0); worth }
                            }
                        }
                    }
                }
                .lineLimit(1)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padHover(cornerRadius: 5)
            .accessibilityIdentifier("phone.home.forecast.next-session")
        }
    }
}

/// The forecast in one line, on the left while its week is open beside it.
struct PadHomeForecastRow: View {
    let store: XPForecastPhoneStore
    let isChosen: Bool
    let gap: CGFloat
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                if store.isPlanned {
                    Text("XP FORECAST").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                    if let home = store.homeModel, home.hasPlan {
                        Spacer(minLength: 4)
                        Text(home.summaryLevels).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.progress)
                        Spacer(minLength: 4)
                        XPForecastKinetics(text: home.summaryKinetics, size: 18)
                        Spacer(minLength: 4)
                        Text(home.summaryTotal).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                    } else {
                        Spacer(minLength: 0)
                    }
                } else {
                    XPForecastBandTitle(size: 20).frame(maxWidth: .infinity)
                }
            }
            .lineLimit(1)
            .frame(minHeight: 24)
            .padHomeCard(isChosen: isChosen, joins: gap, seed: 4_150)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover()
        .accessibilityIdentifier("pad.home.forecast")
    }
}

/// Energy, its band and what the next workout earns, with the last change.
struct PadHomeEnergyCard: View {
    @ObservedObject var store: RecoveryEnergyStore
    let home: PhoneHomeScreen
    let isChosen: Bool
    let gap: CGFloat?
    /// When the balance is another device's and last night is not in it yet,
    /// the time it was read.
    var knownAt: Date?
    var isTight = false
    /// Too narrow for the last change to stand at the side.
    var changeIsBelow = false
    let open: () -> Void
    @Environment(\.padHomeIsShort) private var isShort

    var body: some View {
        Button(action: open) {
            HStack(spacing: isTight ? 10 : 14) {
                PadHomeEnergyRing(store: store, size: isTight ? 60 : 72, line: isTight ? 6 : 7, boot: isTight ? 40 : 44)
                VStack(alignment: .leading, spacing: 5) {
                    SectionLabel("Energy", colour: IronroadStyle.muted, size: PadPanes.Size.caption)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(verbatim: store.isKnown ? RecoveryEnergyBalanceDisplay.text(store.balance) : "—")
                            .font(IronroadStyle.gameFont(size: 30))
                            .foregroundStyle(RecoveryEnergyBalanceDisplay.colour(store.balance, otherwise: store.band.colour))
                            .contentTransition(.numericText())
                        Text("/100").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.muted)
                        if store.isKnown {
                            SectionLabel(store.band.displayName, colour: store.band.colour, size: PadPanes.Size.caption)
                                .padding(.leading, 9)
                        }
                    }
                    .lineLimit(1).fixedSize()
                    if let headline {
                        Text(headline.words).font(IronroadStyle.font(.label, size: PadPanes.Size.caption)).foregroundStyle(headline.colour)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    if home.energyNeedsConnection {
                        Text(EnergyExplainer.connectionRequired)
                            .font(IronroadStyle.font(.label, size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.muted)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    if changeIsBelow { changeLine }
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                if !changeIsBelow { change }
                if !isChosen { PhoneLinkChevron().foregroundStyle(IronroadStyle.cream) }
            }
            .frame(minHeight: isShort ? 74 : 84)
            .frame(maxHeight: .infinity)
            .padHomeCard(isChosen: isChosen, joins: gap, seed: 4_160)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover()
        .accessibilityIdentifier("phone.energy.card")
    }

    private var headline: (words: String, colour: Color)? { home.energyHeadline(balance: store.balance) }

    @ViewBuilder
    private var changeLine: some View {
        if let knownAt {
            Text(EnergyFollowingCopy.asOf(knownAt)).font(IronroadStyle.font(.label, size: PadPanes.Size.caption))
                .foregroundStyle(IronroadStyle.muted)
        } else if let latest = store.latestMaterialEntry {
            HStack(spacing: 6) {
                RecoveryEnergySourceIcon(kind: latest.kind).frame(width: 20, height: 20)
                IronroadStyle.numberText(latest.cardLine, size: PadPanes.Size.caption).foregroundStyle(IronroadStyle.cream).lineLimit(1)
            }
        } else {
            Text(PhoneEnergyCopy.noChangeYet).font(IronroadStyle.font(.label, size: PadPanes.Size.caption))
                .foregroundStyle(IronroadStyle.muted).multilineTextAlignment(.leading)
        }
    }

    @ViewBuilder
    private var change: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if let knownAt {
                Text(EnergyFollowingCopy.asOf(knownAt)).foregroundStyle(IronroadStyle.muted).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
            } else if let latest = store.latestMaterialEntry {
                RecoveryEnergySourceIcon(kind: latest.kind).frame(width: 25, height: 25)
                IronroadStyle.numberText(latest.cardLine, size: PadPanes.Size.caption).foregroundStyle(IronroadStyle.cream).lineLimit(3)
            } else {
                Text(PhoneEnergyCopy.noChangeYet).foregroundStyle(IronroadStyle.muted).lineLimit(2).minimumScaleFactor(0.8)
            }
        }
        .font(IronroadStyle.font(.label, size: PadPanes.Size.caption))
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: knownAt != nil ? 96 : isTight ? 102 : 118, alignment: .trailing)
    }
}

struct PadHomeEnergyRing: View {
    @ObservedObject var store: RecoveryEnergyStore
    let size: CGFloat
    let line: CGFloat
    let boot: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(IronroadStyle.inset, lineWidth: line)
            Circle().trim(from: 0, to: store.isKnown ? RecoveryEnergyBalanceDisplay.ringFraction(store.balance) : 0)
                .stroke(store.band.colour, style: StrokeStyle(lineWidth: line, lineCap: .butt))
                .rotationEffect(.degrees(-90))
            RecoveryEnergyBootIcon().frame(width: boot, height: boot)
        }
        .padding(line / 2)
        .frame(width: size, height: size)
    }
}

/// The three skills the last workout moved, or the strongest before there is one.
struct PadHomeSkills: View {
    let home: PhoneHomeScreen
    @ObservedObject var history: PhoneAdventureLogViewModel
    @ObservedObject var viewModel: SkillGridViewModel
    var tileHeight: CGFloat = 128
    /// Three abreast in half a page.
    var isTight = false

    var body: some View {
        VStack(spacing: 8) {
            PadHomeHeading(title: home.latestWorkout == nil ? "Strongest skills" : "Recent progress", detail: "Current levels")
            HStack(spacing: 8) {
                ForEach(home.highlightedSkills) { PadHomeSkillTile(item: $0, height: tileHeight, isTight: isTight) }
            }
        }
    }
}

private struct PadHomeSkillTile: View {
    let item: PhoneHomeSkillHighlight
    let height: CGFloat
    let isTight: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(item.snapshot.skill.displayName).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.figure)
                .lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 0) {
                SkillIcon(skill: item.snapshot.skill).frame(width: isTight ? 46 : 60, height: 60)
                Spacer(minLength: 0)
                StackedLevel(current: item.snapshot.displayedCurrentLevel, base: item.snapshot.level, size: isTight ? 20 : 22)
                    .frame(width: isTight ? 45 : 50, height: 42)
            }
            Group {
                if let xp = item.recentXP {
                    IronroadStyle.numberText("+\(XPFormat.whole(xp)) XP", size: PadPanes.Size.caption).foregroundStyle(IronroadStyle.progress)
                } else {
                    Text("\(Int(item.snapshot.progress * 100))% TO NEXT").font(IronroadStyle.gameFont(size: PadPanes.Size.caption))
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.horizontal, 9).padding(.top, 7).padding(.bottom, 10)
        .frame(minHeight: height, maxHeight: height)
        .background(PadHomeStone.slot)
        .overlay(alignment: .bottom) {
            GeometryReader { proxy in
                Rectangle().fill(IronroadStyle.inset.opacity(0.5))
                Rectangle().fill(IronroadStyle.progress).frame(width: proxy.size.width * item.snapshot.progress)
            }
            .frame(height: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(PadHomeStone.slotEdge, lineWidth: 1) }
    }
}

/// The latest workout with every skill it paid, or why there is none yet.
struct PadHomeWorkoutCard: View {
    let home: PhoneHomeScreen
    @ObservedObject var history: PhoneAdventureLogViewModel
    /// Across the page: the cost beside the title and the skills in columns.
    let columns: Int
    let isChosen: Bool
    let gap: CGFloat?
    let open: (String) -> Void
    @Environment(\.padHomeIsShort) private var isShort

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PadHomeHeading(title: "Latest workout",
                           detail: history.isLoading && history.lastSuccessfulUpdate == nil ? "Syncing" : "Adventure log")
            if let workout = home.latestWorkout {
                Button { open(workout.id) } label: {
                    details(PhoneHomeLatestWorkoutCard(workout: workout))
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padHomeCard(isChosen: isChosen, joins: gap, seed: 4_300)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padHover()
                .accessibilityIdentifier("phone.home.latest-workout")
            } else {
                waiting
            }
        }
    }

    private var waiting: some View {
        let wait = home.workoutWait
        return VStack(spacing: 14) {
            if wait.showsProgress {
                ProgressView().tint(IronroadStyle.progress).controlSize(.large)
            } else {
                IconAsset(.logBook).frame(width: 88, height: 88)
            }
            VStack(spacing: 6) {
                Text(wait.title).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                Text(wait.message).font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 340)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: .infinity)
        .padHomeCard(seed: 4_400)
    }

    @ViewBuilder
    private func details(_ card: PhoneHomeLatestWorkoutCard) -> some View {
        let workout = card.workout
        VStack(alignment: .leading, spacing: isShort ? 9 : 14) {
            HStack(spacing: 12) {
                Group {
                    if let skill = card.dominantSkill { SkillIcon(skill: skill).padding(6) } else { IconAsset(.lift).padding(8) }
                }
                .frame(width: 56, height: 56)
                .background(IronroadStyle.inset.opacity(0.35), in: RoundedRectangle(cornerRadius: 5))
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(PadHomeStone.brownEdge, lineWidth: 1) }
                VStack(alignment: .leading, spacing: 5) {
                    Text(workout.title).font(IronroadStyle.gameFont(size: 20))
                        .foregroundStyle(IronroadStyle.cream).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    IronroadStyle.numberText(card.metadata, size: PadPanes.Size.caption).foregroundStyle(IronroadStyle.muted)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if columns > 1 { cost(workout, isAcross: true) }
                VStack(alignment: .trailing, spacing: 3) {
                    if workout.recoveryEnergyXP?.status == .pending {
                        Text("PENDING").font(IronroadStyle.gameFont(size: 22))
                        SectionLabel("XP RECORDED", colour: IronroadStyle.muted, size: PadPanes.Size.caption)
                    } else {
                        XPAmount(value: workout.totalXPIncludingMuscleMemory, size: .medium,
                                 colour: workout.recoveryEnergyXP?.colour ?? IronroadStyle.progress)
                    }
                }
                .foregroundStyle(workout.recoveryEnergyXP?.colour ?? IronroadStyle.progress)
                .fixedSize()
                if let badge = workout.importMark() { LogBadgeMark(badge: badge) }
            }
            WorkoutBestSetLine(workout: workout, showsRosette: true)
            if columns == 1 { cost(workout, isAcross: false) }
            if let note = workout.recoveryEnergyXP?.receiptCopy.explanation {
                Text(note).font(IronroadStyle.gameFont(size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.home.energy-note")
            }
            if workout.recoveryEnergyXP?.status != .pending {
                Rectangle().fill(PadHomeStone.rule).frame(height: 1)
                if card.attributions.isEmpty {
                    Text("This saved workout does not include a skill breakdown.")
                        .font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
                } else {
                    skills(card)
                }
            }
        }
    }

    @ViewBuilder
    private func cost(_ workout: WorkoutSummaryPayload, isAcross: Bool) -> some View {
        if let debit = workout.recoveryEnergyDebit {
            let row = isAcross ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
            row {
                HStack(spacing: 6) {
                    RecoveryEnergyBootIcon().frame(width: 23, height: 23)
                    SectionLabel("\(debit.cost) Energy cost", colour: IronroadStyle.levelUp, size: PadPanes.Size.caption)
                }
                if !isAcross { Spacer(minLength: 0) }
                if let outcome = workout.recoveryEnergyXP, outcome.showsHomeEnergyContext {
                    HStack(spacing: 6) {
                        SectionLabel("Workout XP", colour: IronroadStyle.muted, size: PadPanes.Size.caption)
                        Text(outcome.multiplierLabel).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(outcome.multiplierColour)
                    }
                    .accessibilityIdentifier("phone.home.energy-multiplier")
                }
            }
            .lineLimit(1)
        }
    }

    /// The most XP first, line by line, sharing what height there is.
    private func skills(_ card: PhoneHomeLatestWorkoutCard) -> some View {
        let all = card.attributions
        let columns = min(columns, all.count)
        return VStack(spacing: 0) {
            ForEach(Array(stride(from: 0, to: all.count, by: columns)), id: \.self) { first in
                HStack(spacing: 24) {
                    ForEach(0..<columns, id: \.self) { column in
                        if all.indices.contains(first + column) {
                            PadHomeSkillShare(attribution: all[first + column], total: card.workout.totalXPIncludingMuscleMemory)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
                .frame(minHeight: isShort ? 38 : 44, maxHeight: 64)
            }
        }
    }
}

private struct PadHomeSkillShare: View {
    let attribution: WorkoutXPAttributionPayload
    let total: Double

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let skill = Skill(rawValue: attribution.skill) { SkillIcon(skill: skill) } else { IconAsset(.fist) }
            }
            .frame(width: 36, height: 36)
            VStack(spacing: 6) {
                HStack {
                    Text(attribution.displayName.uppercased()).font(IronroadStyle.gameFont(size: 16)).lineLimit(1)
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 4)
                    IronroadStyle.numberText("+\(XPFormat.whole(attribution.xp)) XP", size: 16).foregroundStyle(IronroadStyle.progress)
                }
                .lineLimit(1)
                XPForecastProgressBar(earned: total > 0 ? attribution.xp / total : 0, height: 4)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
