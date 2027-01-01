import IronroadCore
import SwiftUI

/// A planned session and one exercise's sets, side by side. Changing a set
/// moves the total and the level-ups on the left a moment later.
struct PadHomeSession: View {
    @Bindable var store: XPForecastPhoneStore
    @Bindable var place: HomePlace
    let session: XPForecastSessionPayload
    /// The exercise the player chose; otherwise the page picks one.
    let exerciseID: String?
    let size: CGSize
    /// The week beside Home has room for the session's breakdown.
    let staysInWeek: Bool

    private let gap = PadPanes.gap
    private var showsSets: Bool { Self.showsSets(in: size) }
    private var listWidth: CGFloat { size.width >= 720 ? 350 : (size.width * 0.44).rounded(.down) }
    private var shownExerciseID: String? { Self.shownExerciseID(exerciseID, of: session, at: place, in: size) }
    /// The page has an exercise of its own choosing to show, and has not yet settled on it.
    private var isOpening: Bool { showsSets && exerciseID == nil && place.openingExerciseID == nil }

    static func showsSets(in size: CGSize) -> Bool { size.width >= PadPanes.twoPanes - 40 }

    /// The exercise whose sets are on show: the player's, or beside the
    /// session the one the page picks.
    static func shownExerciseID(_ chosen: String?, of session: XPForecastSessionPayload, at place: HomePlace,
                                in size: CGSize) -> String? {
        func planned(_ id: String?) -> String? { session.exercises.contains { $0.exerciseID == id } ? id : nil }
        if let chosen = planned(chosen) { return chosen }
        return showsSets(in: size) ? planned(place.openingExerciseID) ?? session.openingExerciseID : nil
    }

    /// What Back does here, by its button or by its key.
    static func leave(_ place: HomePlace, size: CGSize, staysInWeek: Bool) {
        if showsSets(in: size) { place.leaveSession(staysInWeek: staysInWeek) } else { place.back() }
    }

    var body: some View {
        VStack(spacing: 12) {
            header
            if showsSets, let shownExerciseID {
                HStack(alignment: .top, spacing: gap) {
                    PadHomeColumn(gap: gap) { list(chosen: shownExerciseID) }
                        .frame(width: listWidth)
                        .zIndex(1)
                    sets(shownExerciseID, width: size.width - listWidth - gap)
                        .background(PadPanes.neck.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8).strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth)
                                .allowsHitTesting(false)
                        }
                }
            } else if let exerciseID {
                sets(exerciseID, width: size.width)
            } else {
                PadHomeColumn(gap: 0) { list(chosen: nil).frame(maxWidth: PadPanes.readingWidth).frame(maxWidth: .infinity) }
            }
        }
        .containerIdentifier("phone.forecast.session")
        .onChange(of: isOpening, initial: true) { if isOpening { place.opened(at: session.openingExerciseID) } }
    }

    /// Updating the session can move its sets, so none is offered for a change until the new ones are here.
    private func sets(_ exerciseID: String, width: CGFloat) -> some View {
        Group {
            if store.isUpdating(planID: session.planID) {
                ProgressView().tint(IronroadStyle.progress).controlSize(.large).padding(.top, 60)
            } else {
                XPForecastSetScreen(store: store, session: session, exerciseID: exerciseID, paneWidth: width, keptSet: $place.openSet)
                    .id("\(session.planID):\(exerciseID)")
                    .contentMargins(.bottom, 0, for: .scrollContent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        HStack(spacing: 12) {
            PadHomeBack { Self.leave(place, size: size, staysInWeek: staysInWeek) }
            VStack(alignment: .leading, spacing: 4) {
                Text(session.title).font(IronroadStyle.gameFont(size: 26)).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(IronroadStyle.figure)
                SectionLabel(session.dateLine(store.calendar), colour: IronroadStyle.muted, size: PadPanes.Size.caption).lineLimit(1)
            }
            Spacer(minLength: 4)
            XPForecastSessionEstimate(session: session, size: 26)
            if session.coverage.estimatedExerciseCount > 0 {
                Text("XP ·").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.muted)
                XPForecastKinetics(text: "+\(session.kineticsForged)", size: 22)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func list(chosen: String?) -> some View {
        XPForecastSessionReading(store: store, planID: session.planID) {
            VStack(alignment: .leading, spacing: 10) {
                if let suggestion = store.rivalDay(session.plannedAt)?.suggestion(for: session) {
                    RivalForecastLabel(suggestion)
                }
                notice
                VStack(alignment: .leading, spacing: 6) {
                    heading("LEVEL UPS", detail: session.levelUps.isEmpty ? "None this time" : "")
                    if session.levelUps.isEmpty {
                        Text(XPForecastSessionPayload.noLevelUps).font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    levels
                }
                .padHomeCard(seed: 4_645, padding: 12)
                PadHomePowerLine(session: session).frame(minHeight: 28).padHomeCard(seed: 4_640, padding: 10)
                if !session.exercises.isEmpty || !session.activities.isEmpty { exercises(chosen: chosen) }
                PadHomeAssumptions(session: session)
            }
        }
    }

    /// Everything the estimate leaves out. An exercise with no weight yet opens its sets.
    @ViewBuilder
    private var notice: some View {
        let notice = XPForecastGapNotice(coverage: session.coverage, exercises: session.exercises)
        if !notice.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(notice.heading, colour: IronroadStyle.lagging, size: PadPanes.Size.caption)
                    .accessibilityIdentifier("phone.forecast.session.gaps")
                if !notice.unweighed.isEmpty {
                    Text(XPForecastGapNotice.unweighedBody).font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.cream)
                }
                ForEach(notice.unweighed) { row in
                    if let id = row.exerciseID {
                        Button { place.choose(exerciseID: id, planID: session.planID) } label: {
                            gap(row, figure: XPForecastGapNotice.addWeight, colour: IronroadStyle.figure).frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padHover(cornerRadius: 5)
                        .accessibilityIdentifier("phone.forecast.session.gaps.\(id)")
                    } else {
                        gap(row, figure: "", colour: IronroadStyle.muted)
                    }
                }
                ForEach(notice.others) { gap($0, figure: $0.line ?? "", colour: IronroadStyle.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padHomeCard(seed: 4_650, padding: 12)
        }
    }

    private func gap(_ row: XPForecastGapNotice.Row, figure: String, colour: Color) -> some View {
        HStack(spacing: 8) {
            Text(row.title).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.cream).layoutPriority(1)
            Spacer(minLength: 4)
            Text(figure).font(IronroadStyle.font(.body, size: PadPanes.Size.caption)).foregroundStyle(colour).minimumScaleFactor(0.8)
        }
        .lineLimit(1)
    }

    private func heading(_ title: String, detail: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
            Spacer(minLength: 4)
            SectionLabel(detail, colour: IronroadStyle.muted, size: PadPanes.Size.caption).lineLimit(1)
        }
    }

    private var levels: some View {
        // Beside a name there is room for the way to the next level only in a wide list.
        let isWide = !showsSets || listWidth >= 340
        let name = isWide ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
        return VStack(spacing: 0) {
            let tiles = session.levelTiles.filter { $0.gained > 0 }.isEmpty ? session.levelTiles : session.levelTiles.filter { $0.gained > 0 }
            ForEach(tiles, id: \.skill) { tile in
                HStack(spacing: 8) {
                    SkillIcon(skill: tile.skill).frame(width: 30, height: 30)
                    name {
                        Text(tile.skill.displayName).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                            .layoutPriority(1)
                        if isWide { Spacer(minLength: 0) }
                        if let next = tile.next {
                            Text(next).font(IronroadStyle.font(.body, size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.muted)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    if !isWide { Spacer(minLength: 0) }
                    Text("\(tile.level)").font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.progress)
                        .frame(minWidth: 28, alignment: .trailing)
                    Text(tile.gained > 0 ? "+\(tile.gained)" : "").font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.figure)
                        .frame(width: 20, alignment: .leading)
                }
                .lineLimit(1)
                .frame(minHeight: isWide ? 38 : 44)
            }
        }
    }

    private func exercises(chosen: String?) -> some View {
        VStack(spacing: 8) {
            heading("EXERCISES", detail: "XP")
            ForEach(session.exercises, id: \.exerciseID) { exercise in
                let isChosen = exercise.exerciseID == chosen
                Button { place.choose(exerciseID: exercise.exerciseID, planID: session.planID) } label: {
                    line(exercise.title, exercise.setsLine) {
                        if exercise.hasNoWeight {
                            Text("No weight yet").font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.lagging)
                        } else {
                            IronroadStyle.numberText(XPForecastText.whole(exercise.xp), size: 18).foregroundStyle(IronroadStyle.levelUp)
                        }
                        if !isChosen { PhoneLinkChevron().foregroundStyle(IronroadStyle.cream) }
                    }
                    .padHomeCard(isChosen: isChosen, joins: gap, seed: 4_660, padding: 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padHover()
                .accessibilityIdentifier("phone.forecast.session.exercise.\(exercise.exerciseID)")
            }
            ForEach(Array(session.activities.enumerated()), id: \.offset) { _, activity in
                line(activity.title, "Cardio") {
                    IronroadStyle.numberText(XPForecastText.whole(activity.xp), size: 18).foregroundStyle(IronroadStyle.levelUp)
                }
                .padHomeCard(seed: 4_670, padding: 10)
            }
        }
    }

    private func line(_ title: String, _ detail: String, @ViewBuilder figure: () -> some View) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.cream)
                IronroadStyle.numberText(detail, size: PadPanes.Size.caption).foregroundStyle(IronroadStyle.muted)
            }
            Spacer(minLength: 4)
            figure()
        }
        .lineLimit(1)
        .frame(minHeight: 36)
    }
}

/// A column that scrolls by itself, whose chosen card may still reach across
/// the gap to the pane beside it.
struct PadHomeColumn<Content: View>: View {
    let gap: CGFloat
    /// The least height the content takes, so its last card can fill the column.
    var minHeight: CGFloat?
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            content().frame(maxWidth: .infinity, minHeight: minHeight, alignment: .top)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .mask {
            Rectangle().padding(.trailing, -(gap + 2 * PadPanes.outlineWidth)).padding(.leading, -2)
        }
    }
}
