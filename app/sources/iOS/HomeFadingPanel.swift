import IronroadCore
import SwiftUI

/// The skills in atrophy, the soonest to drop first, with the planned workouts
/// that save some and the player's own that would save the rest. With none in
/// atrophy it says so, and names what comes first.
struct HomeFadingPanel: View {
    @ObservedObject var grid: SkillGridViewModel
    let forecast: XPForecastPhoneStore?
    /// Changes when a workout has been scored, so its skills are read again.
    let revision: Int
    var columns = 5
    /// iPad: the workout that is open beside the list, and how far away it is.
    var chosen: String?
    var gap: CGFloat = 0
    /// iPad opens a workout beside Home. On iPhone it is a page of Home's own.
    var open: ((String) -> Void)?

    private static let padding: CGFloat = 11

    private struct ReadKey: Equatable {
        let scope: String?
        let revision: Int
        let isFading: Bool
    }

    private var fading: [Skill: SkillFading] { grid.fading }

    var body: some View {
        Group {
            if !fading.isEmpty {
                atrophyCard
            } else if !firstToGo.isEmpty {
                holdingCard
            }
        }
        .task(id: ReadKey(scope: forecast?.connection?.scope, revision: revision, isFading: !fading.isEmpty)) {
            if !fading.isEmpty { await forecast?.readHolding() }
        }
    }

    // MARK: Atrophy

    private var atrophyCard: some View {
        let board = AtrophyBoard(fading: fading, answer: forecast?.holdingAnswer ?? .init(workouts: []), now: Date())
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("ATROPHY").font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.fadedLevel)
                Spacer(minLength: 4)
                if let line = board.line {
                    if !board.isAllInTime { FadingArrow(size: 11) }
                    Text(line).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.cream).minimumScaleFactor(0.8)
                }
            }
            .lineLimit(1)
            .padding(.bottom, 9)
            if !board.uncovered.isEmpty {
                tiles { ForEach(board.uncovered, id: \.self) { tile($0) } }
            }
            ForEach(board.planned) { card in
                planned(card).padding(.top, card.id == board.planned.first?.id && board.uncovered.isEmpty ? 0 : 8)
            }
            if !board.suggestions.isEmpty {
                Text(board.planned.isEmpty ? "SAVE THEM WITH" : "SAVE THE REST WITH")
                    .font(IronroadStyle.gameFont(size: 14)).tracking(1.6).foregroundStyle(Color(hex: 0xC98F7E))
                    .padding(.top, 13).padding(.bottom, 7)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns > 5 ? 2 : 1), spacing: 6) {
                    ForEach(board.suggestions) { row($0) }
                }
            }
        }
        .padding(Self.padding)
        .background {
            Color.clear.stoneSurface(Color(hex: 0x251410), border: Color(hex: 0xA4553F), cornerRadius: 5, seed: 4_105)
        }
        .containerIdentifier("phone.home.fading")
    }

    private func tile(_ skill: Skill, height: CGFloat = 54, icon: CGFloat = 26, text: CGFloat = 19) -> some View {
        let snapshot = grid.snapshots.first { $0.skill == skill }
        return AtrophyTile(skill: skill, level: snapshot?.level ?? 1, wear: fading[skill]?.wear ?? .plain, dropsAt: fading[skill]?.dropsAt,
                           progress: snapshot?.progress ?? 0, height: height, icon: icon, text: text)
    }

    private func row(_ suggestion: AtrophyBoard.Suggestion) -> some View {
        let isChosen = chosen == suggestion.id
        return link(to: suggestion.workout) {
            HStack(spacing: 10) {
                HoldingWorkoutArt(workout: suggestion.workout).frame(width: 46, height: 46)
                words(suggestion.workout.title, suggestion.worth, isChosen ? IronroadStyle.figure : IronroadStyle.cream)
                chevron
            }
            .padding(.leading, 8).padding(.trailing, 11).padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(isChosen ? TrainPalette.chosenRow : TrainPalette.row, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isChosen ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isChosen ? 2 : 1)
            }
            .overlay(alignment: .trailing) { neck(isChosen) }
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("phone.home.fading.workout.\(suggestion.id)")
    }

    private func planned(_ card: AtrophyBoard.Card) -> some View {
        let isChosen = chosen == card.plan.workout.id
        return VStack(spacing: 0) {
            link(to: card.plan.workout) {
                HStack(spacing: 10) {
                    HoldingWorkoutArt(workout: card.plan.workout).frame(width: 46, height: 46)
                    words(card.plan.workout.title, card.worth, IronroadStyle.figure)
                    Text(HoldingDay.tag(card.plan.plannedAt)).font(IronroadStyle.gameFont(size: 15)).tracking(0.6)
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(Color(hex: 0x77502B), in: RoundedRectangle(cornerRadius: 4))
                        .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Color(hex: 0xC8A060), lineWidth: 1) }
                        .fixedSize()
                    chevron
                }
                .frame(maxWidth: .infinity, minHeight: 54)
                .overlay(alignment: .trailing) { neck(isChosen).offset(x: 7) }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("phone.home.fading.planned.\(card.plan.workout.id)")
            tiles { ForEach(card.skills, id: \.self) { tile($0, height: 40, icon: 24, text: 18) } }
        }
        .padding(EdgeInsets(top: 3, leading: 7, bottom: 7, trailing: 7))
        .background(TrainPalette.chosenRow, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isChosen ? IronroadStyle.figure : IronroadStyle.phoneBronze, lineWidth: isChosen ? 2 : 1).allowsHitTesting(false)
        }
    }

    /// From the open workout's row, over the box's own edge, to its page.
    @ViewBuilder
    private func neck(_ isChosen: Bool) -> some View {
        if isChosen, gap > 0 { PadNeck(edge: .trailing, gap: gap + Self.padding, fill: TrainPalette.chosenRow) }
    }

    private func words(_ title: String, _ worth: AtrophyWorth, _ colour: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(colour).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 0) {
                if let levels = worth.levelWords {
                    Text(levels).foregroundStyle(IronroadStyle.progress)
                    if worth.savedWords != nil { IronroadStyle.wordsText(", ", size: 16).foregroundStyle(IronroadStyle.muted) }
                }
                if let saved = worth.savedWords { Text(saved).foregroundStyle(Color(hex: 0xD8CFB4)) }
            }
            .font(IronroadStyle.gameFont(size: 16)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chevron: some View {
        TrainChevron().stroke(IronroadStyle.muted, lineWidth: 2.5).frame(width: 12, height: 6).rotationEffect(.degrees(-90)).frame(width: 9, height: 14)
    }

    @ViewBuilder
    private func link<Label: View>(to workout: HoldingWorkout, @ViewBuilder label: () -> Label) -> some View {
        if let open {
            Button { open(workout.id) } label: { label() }.buttonStyle(.plain).padHover(cornerRadius: 8)
        } else {
            NavigationLink(value: HomeRoute.holding(id: workout.id), label: label).buttonStyle(.plain).phoneLinkIndicatorHidden()
        }
    }

    // MARK: Holding

    /// The three whose wait ends soonest.
    private var firstToGo: [(snapshot: SkillSnapshot, date: Date)] {
        let waiting = grid.snapshots.compactMap { snapshot in snapshot.decayStartsAt.map { (snapshot: snapshot, date: $0) } }
            .filter { $0.date > Date() }
        return Array(waiting.sorted { $0.date < $1.date }.prefix(3))
    }

    private var holdingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("NO ATROPHY").font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.figure)
                Spacer(minLength: 4)
                Text("\(grid.snapshots.count) of \(grid.snapshots.count) holding").font(IronroadStyle.gameFont(size: 16))
                    .foregroundStyle(IronroadStyle.progress)
            }
            .lineLimit(1)
            tiles {
                ForEach(grid.gridSnapshots(across: columns)) { snapshot in
                    SkillIcon(skill: snapshot.skill).frame(width: 30, height: 30)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(IronroadStyle.skillStone, in: RoundedRectangle(cornerRadius: 3))
                }
            }
            Text("ATROPHY STARTS FIRST IN").font(IronroadStyle.gameFont(size: 14)).tracking(1.6).foregroundStyle(IronroadStyle.muted)
            HStack(spacing: 6) {
                ForEach(firstToGo, id: \.snapshot.skill) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.snapshot.skill.displayName).foregroundStyle(IronroadStyle.figure).minimumScaleFactor(0.75)
                        HStack(spacing: 4) {
                            SkillIcon(skill: item.snapshot.skill).frame(width: 36, height: 36)
                            Spacer(minLength: 0)
                            Text("\(item.snapshot.level)").font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.figure)
                        }
                        Text(FadingDay.wait(until: item.date, now: Date())).foregroundStyle(IronroadStyle.cream)
                    }
                    .font(IronroadStyle.gameFont(size: 15)).lineLimit(1)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(IronroadStyle.skillStone, in: RoundedRectangle(cornerRadius: 3))
                }
            }
        }
        .padding(Self.padding)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 5, seed: 4_105)
        .containerIdentifier("phone.home.holding")
    }

    private func tiles<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 4, content: content)
    }
}

extension SkillGridViewModel {
    var fading: [Skill: SkillFading] {
        Dictionary(snapshots.compactMap { snapshot in snapshot.fading.map { (snapshot.skill, $0) } }, uniquingKeysWith: { first, _ in first })
    }
}

/// A skill in atrophy, on rust. It names the day when it drops within the week.
struct AtrophyTile: View {
    let skill: Skill
    let level: Int
    let wear: SkillFading.Wear
    let dropsAt: Date?
    /// How far it is through its level, which is what goes first.
    let progress: Double
    var height: CGFloat = 54
    var icon: CGFloat = 26
    var text: CGFloat = 19

    private var day: Date? {
        dropsAt.flatMap { HoldingDay.isWithinTheWeek($0) ? max($0, Date()) : nil }
    }

    var body: some View {
        HStack(spacing: 4) {
            SkillIcon(skill: skill).frame(width: icon, height: icon)
            Text("\(level)").font(IronroadStyle.gameFont(size: text)).foregroundStyle(IronroadStyle.fadedLevel)
                .shadow(color: .black, radius: 0, x: 1, y: 1).lineLimit(1).fixedSize()
        }
        .padding(.bottom, day == nil ? 5 : 15)
        .frame(maxWidth: .infinity).frame(height: height)
        .background { FadingStone(skill: skill, wear: wear) }
        .overlay(alignment: .bottom) {
            if let day {
                FadingDayStrip(day: day, size: 13, arrow: 9)
            } else {
                GeometryReader { proxy in
                    Rectangle().fill(IronroadStyle.rustBar).frame(width: proxy.size.width * min(1, max(0.04, progress)))
                }
                .frame(height: 3).background(IronroadStyle.rustTrack)
                .padding(.horizontal, 4).padding(.bottom, 3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

/// A workout's first exercise, or for one Health recorded the skill it is for.
struct HoldingWorkoutArt: View {
    let workout: HoldingWorkout

    var body: some View {
        if workout.templateID == nil, let skill = workout.skills.first {
            SkillIcon(skill: skill).padding(4)
        } else {
            TrainExerciseArt(templateID: workout.templateID)
        }
    }
}

/// How the days of the plan are named beside atrophy.
enum HoldingDay {
    private static func days(to date: Date, now: Date, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    static func isWithinTheWeek(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        days(to: date, now: now, calendar) < 7
    }

    /// "TODAY", "TUE" within the week, and "9 JAN" after it.
    static func tag(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = days(to: date, now: now, calendar)
        if days <= 0 { return "TODAY" }
        return (days < 7 ? date.formatted(.dateTime.weekday(.abbreviated)) : date.formatted(.dateTime.day().month(.abbreviated))).uppercased()
    }

    /// "today", "Tuesday", for "Add to Tuesday".
    static func name(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        days(to: date, now: now, calendar) <= 0 ? "today" : date.formatted(.dateTime.weekday(.wide))
    }
}
