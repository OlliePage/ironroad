import IronroadCore
import SwiftUI

/// Home's XP Forecast block, between Your progress and Energy. It folds to
/// one line (the header on first use, a summary row once planned) and
/// remembers whether it was open per player.
struct XPForecastHomeBlock: View {
    @Bindable var store: XPForecastPhoneStore

    /// First use keeps the gold band of the canvas; once anything is
    /// planned the block takes the quieter stone surface with WEEK and MONTH
    /// in its header row.
    private var isPlanned: Bool {
        guard let model = store.weekModel else { return !store.plans.isEmpty }
        return model.hasPlan || store.weekOffset != 0 || !store.plans.isEmpty
    }

    var body: some View {
        Group {
            if isPlanned { plannedBlock } else { firstUseBlock }
        }
        .task(id: store.connection?.scope) {
            if store.week == nil { await store.refreshWeek() }
        }
        .navigationDestination(item: $store.nudgeDestination) { destination in
            switch destination {
            case .session(let planID):
                if let session = store.week?.sessions.first(where: { $0.planID == planID }) {
                    XPForecastSessionScreen(store: store, session: session)
                        .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                }
            case .plan(let day):
                XPForecastPlanScreen(store: store, initialDay: day)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            }
        }
    }

    private var firstUseBlock: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                XPForecastBand { chevron(IronroadStyle.figure) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.home.forecast.toggle")
            if store.isHomeBlockOpen {
                Rectangle().fill(IronroadStyle.phoneBronze).frame(height: 2)
                Group {
                    if let week = store.week {
                        teaser(week)
                    } else if let message = store.weekLoad.failureMessage {
                        XPForecastStateView(title: "FORECAST UNAVAILABLE", message: message,
                                            retry: { Task { await store.refreshWeek() } })
                    } else {
                        XPForecastStateView(title: "WORKING IT OUT...", message: "Reading your plan.", showsProgress: true)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 14)
                .padding(.bottom, 12)
            }
        }
        .modifier(XPForecastGoldCard())
    }

    private var plannedBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.isHomeBlockOpen {
                openHeader
                if let model = store.weekModel {
                    planned(model)
                } else if let message = store.weekLoad.failureMessage {
                    XPForecastStateView(title: "FORECAST UNAVAILABLE", message: message,
                                        retry: { Task { await store.refreshWeek() } })
                } else {
                    XPForecastStateView(title: "WORKING IT OUT...", message: "Reading your plan.", showsProgress: true)
                }
            } else {
                closedHeader
            }
        }
        .padding(12)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 3, seed: 4_150, shadow: true)
    }

    private func toggle() {
        withAnimation(.easeInOut(duration: 0.2)) { store.isHomeBlockOpen.toggle() }
    }

    private func chevron(_ color: Color) -> some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 12, weight: .heavy))
            .foregroundStyle(color)
            .rotationEffect(.degrees(store.isHomeBlockOpen ? 180 : 0))
    }

    /// Folded: one summary row of levels, Kinetics and total level.
    private var closedHeader: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Text("XP FORECAST")
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.cream)
                Spacer(minLength: 4)
                if let home = store.homeModel, home.hasPlan {
                    Text(home.summaryLevels).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.progress)
                    XPForecastKinetics(text: home.summaryKinetics, size: 14)
                    Text(home.summaryTotal).font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.muted)
                }
                chevron(IronroadStyle.header)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.home.forecast.toggle")
    }

    /// Open: the small caption folds it away, WEEK and MONTH beside it, and
    /// the pencil opens planning.
    private var openHeader: some View {
        HStack(spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 5) {
                    Text("XP FORECAST")
                        .font(IronroadStyle.font(.label, size: 13)).tracking(1.6)
                        .foregroundStyle(IronroadStyle.muted)
                        .lineLimit(1).fixedSize()
                    chevron(IronroadStyle.figure)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.home.forecast.toggle")

            HStack(spacing: 0) {
                Text("WEEK")
                    .font(IronroadStyle.font(.label, size: 13)).tracking(1.2)
                                                .lineLimit(1).fixedSize()
                    .foregroundStyle(IronroadStyle.figure)
                    .padding(.horizontal, 12).frame(minHeight: 28)
                    .background(IronroadStyle.phoneSelectedTile, in: Capsule())
                NavigationLink {
                    XPForecastMonthScreen(store: store)
                        .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                } label: {
                    Text("MONTH")
                        .font(IronroadStyle.font(.label, size: 13)).tracking(1.2)
                                                         .lineLimit(1).fixedSize()
                        .foregroundStyle(IronroadStyle.muted)
                        .padding(.horizontal, 12).frame(minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .phoneLinkIndicatorHidden()
                .accessibilityIdentifier("phone.home.forecast.month")
            }
            .padding(2)
            .background(Color(hex: 0x1B160E), in: Capsule())
            .overlay { Capsule().stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }

            Spacer(minLength: 0)
            NavigationLink {
                XPForecastPlanScreen(store: store, initialDay: store.selectedTile?.day.start ?? store.today)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(IronroadStyle.figure)
                    .frame(width: 32, height: 32)
                    .background(Color(hex: 0x1B160E), in: Circle())
                    .overlay { Circle().strokeBorder(IronroadStyle.phoneBronze, lineWidth: 1) }
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .phoneLinkIndicatorHidden()
            .accessibilityIdentifier("phone.home.forecast.edit")
        }
    }

    /// First use: Power with a question mark, question-mark tiles and Set up.
    private func teaser(_ week: XPForecastPayload) -> some View {
        VStack(spacing: 12) {
            XPForecastPowerMedallion(from: week.now.power, to: nil)
            HStack(spacing: 4) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, letter in
                    VStack(spacing: 4) {
                        Text(letter).font(IronroadStyle.gameFont(size: 13)).foregroundStyle(Color(hex: 0xC9BFA0))
                        Text("?").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(IronroadStyle.skillStone, in: RoundedRectangle(cornerRadius: 5))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.skillEdge, lineWidth: 1) }
                }
            }
            Text("See what your week will earn")
                .font(IronroadStyle.gameFont(size: 19))
                .foregroundStyle(IronroadStyle.cream)
                .frame(maxWidth: .infinity)
            NavigationLink {
                XPForecastPlanScreen(store: store, initialDay: store.today)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            } label: {
                HStack(spacing: 8) {
                    Text("Set up").font(IronroadStyle.gameFont(size: 22))
                    PhoneLinkChevron()
                }
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(IronroadStyle.phoneSelectedTile, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(IronroadStyle.figure, lineWidth: 2) }
            }
            .buttonStyle(.plain)
            .phoneLinkIndicatorHidden()
            .accessibilityIdentifier("phone.home.forecast.set-up")
        }
    }

    @ViewBuilder
    private func planned(_ model: XPForecastWeekModel) -> some View {
        XPForecastPeriodNavigator(
            label: model.label, isCurrent: store.weekOffset == 0, canGoBack: true,
            back: { Task { await store.showWeek(offset: store.weekOffset - 1) } },
            forward: { Task { await store.showWeek(offset: store.weekOffset + 1) } },
            home: { Task { await store.showWeek(offset: 0) } },
            identifier: "phone.home.forecast.week")

        XPForecastWeekStrip(model: model, selected: store.selectedTile?.day.start, compact: true) { tile in
            store.selectedDay = tile.day.start
        }

        if let tile = store.selectedTile {
            XPForecastDayPanel(store: store, tile: tile)
        }

        HStack(spacing: 0) {
            total("TOTAL LEVEL", model.totalLevel)
            total("LEVELS", model.levels)
            VStack(alignment: .leading, spacing: 2) {
                Text("KINETICS").font(IronroadStyle.font(.label, size: 12)).tracking(1.2).foregroundStyle(IronroadStyle.muted)
                XPForecastKinetics(text: model.kinetics, size: 16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        if let week = store.week {
            NavigationLink {
                XPForecastCompareScreen(payload: week, calendar: store.calendar)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            } label: {
                HStack {
                    Text("Against a week of rest").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 4)
                    Text(model.againstRest).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.progress)
                    PhoneLinkChevron().foregroundStyle(IronroadStyle.header)
                }
                .frame(minHeight: 44)
                .padding(.horizontal, 10)
                .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x4A3D2A), lineWidth: 2) }
            }
            .buttonStyle(.plain)
            .phoneLinkIndicatorHidden()
            .accessibilityIdentifier("phone.home.forecast.compare")
        }
    }

    private func total(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(IronroadStyle.font(.label, size: 12)).tracking(1.2).foregroundStyle(IronroadStyle.muted)
            Text(value).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The selected day under the strip: its name on its own line, the routine
/// below it truncated never wrapped, then the estimate (or what was earned
/// once done), Kinetics, any Power level and the level-ups.
struct XPForecastDayPanel: View {
    @Bindable var store: XPForecastPhoneStore
    let tile: XPForecastWeekModel.Tile

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(dayLine)
                .font(IronroadStyle.font(.body, size: 15)).tracking(1.4)
                .foregroundStyle(tile.state == .done ? IronroadStyle.progress : IronroadStyle.muted)
            if let actual = tile.actual {
                HStack(spacing: 8) {
                    Text(actual.titles.joined(separator: " · ").isEmpty ? "Training" : actual.titles.joined(separator: " · "))
                        .font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    XPForecastEarnedBadge(xp: actual.xp)
                    if actual.kineticsForged > 0 { XPForecastKinetics(text: "+\(actual.kineticsForged)", size: 15) }
                }
                levelUps(actual.levelUps)
                if actual.powerAfter > actual.powerBefore { powerLine(actual.powerAfter) }
            } else if tile.sessions.isEmpty {
                HStack {
                    Text(tile.canPlan ? "Nothing planned" : "A rest day")
                        .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.muted)
                    Spacer(minLength: 4)
                    if tile.canPlan {
                        NavigationLink {
                            XPForecastPlanScreen(store: store, initialDay: tile.day.start)
                                .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                        } label: {
                            Label("Add to day", systemImage: "plus")
                                .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.figure)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .phoneLinkIndicatorHidden()
                        .accessibilityIdentifier("phone.home.forecast.add")
                    }
                }
            } else {
                ForEach(tile.sessions, id: \.planID) { session in
                    if session.planID != tile.sessions.first?.planID {
                        Rectangle().fill(Color(hex: 0x4A3D2A)).frame(height: 1)
                    }
                    NavigationLink {
                        XPForecastSessionScreen(store: store, session: session)
                            .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                    } label: {
                        HStack(spacing: 8) {
                            Text(session.title)
                                .font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.figure)
                                .lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 4)
                            XPForecastEstimateBadge(xp: session.xp)
                            if session.kineticsForged > 0 { XPForecastKinetics(text: "+\(session.kineticsForged)", size: 15) }
                            PhoneLinkChevron().foregroundStyle(IronroadStyle.muted)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .phoneLinkIndicatorHidden()
                    .accessibilityIdentifier("phone.home.forecast.session.\(session.planID)")
                    if !session.coverage.isComplete {
                        Text(session.coverage.estimatedExerciseCount == 0 ? "Not estimated"
                             : "\(session.coverage.notEstimatedExerciseCount) not estimated")
                            .font(IronroadStyle.font(.body, size: 15)).foregroundStyle(IronroadStyle.lagging)
                    }
                    if session.raisesPower { powerLine(session.powerAfter) }
                    levelUps(session.levelUps)
                }
                breakdownLink
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(tile.raisesPower ? IronroadStyle.figure : Color(hex: 0x4A3D2A), lineWidth: 2)
        }
    }

    /// One button for the whole day: a lone workout opens its own breakdown,
    /// several open that day's planning screen, where each has its own link.
    private var breakdownLink: some View {
        NavigationLink {
            if tile.sessions.count == 1, let only = tile.sessions.first {
                XPForecastSessionScreen(store: store, session: only)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            } else {
                XPForecastPlanScreen(store: store, initialDay: tile.day.start)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            }
        } label: {
            Text("XP breakdown ›").font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(IronroadStyle.phoneSelectedTile, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(IronroadStyle.figure, lineWidth: 2) }
        }
        .buttonStyle(.plain)
        .phoneLinkIndicatorHidden()
        .accessibilityIdentifier("phone.home.forecast.breakdown")
    }

    private var dayLine: String {
        let name = store.calendar.dayTitle(tile.day).split(separator: " ").first.map(String.init) ?? ""
        return (tile.state == .done ? "\(name) · done" : name).uppercased()
    }

    private func powerLine(_ power: Int) -> some View {
        HStack(spacing: 6) {
            Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit().frame(width: 16, height: 20)
            Text("Power level \(power)").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.figure)
        }
    }

    private func levelUps(_ rows: [XPForecastLevelUpPayload]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(rows, id: \.skill) { row in
                if let skill = Skill(rawValue: row.skill) {
                    HStack(spacing: 6) {
                        SkillIcon(skill: skill).frame(width: 22, height: 22)
                        Text(skill.displayName).font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.cream)
                        Spacer(minLength: 4)
                        Text("\(row.from) ›").font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.muted)
                        Text("\(row.to)").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.progress)
                    }
                }
            }
        }
    }
}
