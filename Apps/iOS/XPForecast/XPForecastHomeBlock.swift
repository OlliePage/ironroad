import IronroadCore
import SwiftUI

/// Home's XP Forecast block, between Your progress and Energy. It folds to
/// one line (the header on first use, a summary row once planned) and
/// remembers whether it was open per player.
struct XPForecastHomeBlock: View {
    @Bindable var store: XPForecastPhoneStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if store.isHomeBlockOpen {
                if let model = store.weekModel, model.hasPlan || store.weekOffset != 0 || !store.plans.isEmpty {
                    planned(model)
                } else if store.week != nil {
                    teaser
                } else if let message = store.weekLoad.failureMessage {
                    XPForecastStateView(title: "FORECAST UNAVAILABLE", message: message,
                                        retry: { Task { await store.refreshWeek() } })
                } else {
                    XPForecastStateView(title: "WORKING IT OUT...", message: "Reading your plan.", showsProgress: true)
                }
            }
        }
        .padding(12)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 3, seed: 4_150, shadow: true)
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
        .accessibilityIdentifier("phone.home.forecast")
    }

    private var header: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { store.isHomeBlockOpen.toggle() }
        } label: {
            HStack(spacing: 8) {
                Text("XP FORECAST")
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.cream)
                Spacer(minLength: 4)
                if !store.isHomeBlockOpen, let home = store.homeModel, home.hasPlan {
                    Text(home.summaryLevels).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.progress)
                    XPForecastKinetics(text: home.summaryKinetics, size: 14)
                    Text(home.summaryTotal).font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.muted)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(IronroadStyle.header)
                    .rotationEffect(.degrees(store.isHomeBlockOpen ? 180 : 0))
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.home.forecast.toggle")
    }

    /// First use: question-mark tiles and Set up.
    private var teaser: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, letter in
                    VStack(spacing: 4) {
                        Text(letter).font(.system(size: 10, weight: .bold)).foregroundStyle(IronroadStyle.muted)
                        Text("?").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(IronroadStyle.skillStone, in: RoundedRectangle(cornerRadius: 5))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.skillEdge, lineWidth: 2) }
                }
            }
            Text("See what your week will earn")
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.cream)
            NavigationLink {
                XPForecastPlanScreen(store: store, initialDay: store.today)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            } label: {
                Text("Set up")
                    .font(IronroadStyle.gameFont(size: 19))
                    .foregroundStyle(IronroadStyle.figure)
                    .frame(maxWidth: .infinity, minHeight: 46)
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
        HStack(spacing: 8) {
            Text("WEEK")
                .font(.system(size: 10, weight: .bold)).tracking(1.2)
                .foregroundStyle(IronroadStyle.figure)
                .padding(.horizontal, 10).frame(minHeight: 28)
                .background(IronroadStyle.darkLabel, in: Capsule())
                .overlay { Capsule().stroke(IronroadStyle.phoneBronze, lineWidth: 1) }
            NavigationLink {
                XPForecastMonthScreen(store: store)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            } label: {
                Text("MONTH")
                    .font(.system(size: 10, weight: .bold)).tracking(1.2)
                    .foregroundStyle(IronroadStyle.muted)
                    .padding(.horizontal, 10).frame(minHeight: 28)
            }
            .buttonStyle(.plain)
            .phoneLinkIndicatorHidden()
            .accessibilityIdentifier("phone.home.forecast.month")
            Spacer(minLength: 0)
            NavigationLink {
                XPForecastPlanScreen(store: store, initialDay: store.selectedTile?.day.start ?? store.today)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(IronroadStyle.figure)
                    .frame(width: 44, height: 32)
            }
            .buttonStyle(.plain)
            .phoneLinkIndicatorHidden()
            .accessibilityIdentifier("phone.home.forecast.edit")
        }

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
                Text("KINETICS").font(.system(size: 9, weight: .bold)).tracking(1.2).foregroundStyle(IronroadStyle.muted)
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
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .heavy)).foregroundStyle(IronroadStyle.header)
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
            Text(title).font(.system(size: 9, weight: .bold)).tracking(1.2).foregroundStyle(IronroadStyle.muted)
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
                .font(.system(size: 11, weight: .semibold)).tracking(1.4)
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
                    HStack(spacing: 8) {
                        Text(session.title)
                            .font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.cream)
                            .lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 4)
                        XPForecastEstimateBadge(xp: session.xp)
                        if session.kineticsForged > 0 { XPForecastKinetics(text: "+\(session.kineticsForged)", size: 15) }
                    }
                    if !session.coverage.isComplete {
                        Text(session.coverage.estimatedExerciseCount == 0 ? "Not estimated"
                             : "\(session.coverage.notEstimatedExerciseCount) not estimated")
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(IronroadStyle.lagging)
                    }
                    if session.raisesPower { powerLine(session.powerAfter) }
                    levelUps(session.levelUps)
                    NavigationLink {
                        XPForecastSessionScreen(store: store, session: session)
                            .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                    } label: {
                        Text("XP breakdown ›").font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.figure)
                            .frame(minHeight: 36)
                    }
                    .buttonStyle(.plain)
                    .phoneLinkIndicatorHidden()
                    .accessibilityIdentifier("phone.home.forecast.breakdown")
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(tile.raisesPower ? IronroadStyle.figure : Color(hex: 0x4A3D2A), lineWidth: 2)
        }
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
                        Text(skill.displayName).font(.system(size: 13)).foregroundStyle(IronroadStyle.cream)
                        Spacer(minLength: 4)
                        Text("\(row.from) ›").font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.muted)
                        Text("\(row.to)").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.progress)
                    }
                }
            }
        }
    }
}
