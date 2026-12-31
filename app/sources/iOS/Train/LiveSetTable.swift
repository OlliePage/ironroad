import IronroadCore
import SwiftUI

/// Where the button a panel belongs to stands, and the set in hand if it is that set's.
struct PanelAnchors {
    let button: Anchor<CGRect>
    var openSet: Anchor<CGRect>?
}

/// Only the open panel's button says where it is.
struct PanelAnchorKey: PreferenceKey {
    static let defaultValue: PanelAnchors? = nil
    static func reduce(value: inout PanelAnchors?, nextValue: () -> PanelAnchors?) { value = value ?? nextValue() }
}

/// What the columns of an exercise's sets hold.
struct SetTableHeads: View {
    let heads: LiveWorkoutPresentation.Heads
    let sizes: SetTableSizes

    var body: some View {
        SetColumns(sizes: sizes) {
            head(WorkoutLogCopy.setHead).frame(width: sizes.block, alignment: .leading)
        } last: {
            head(WorkoutLogCopy.lastHead)
        } load: {
            if let load = heads.load { head(load) }
        } count: {
            head(heads.count)
        } xp: {
            head(WorkoutLogCopy.xpHead)
        } check: {
            EmptyView()
        }
        .frame(height: sizes.head)
    }

    private func head(_ words: String) -> some View {
        Text(words)
            .font(IronroadStyle.gameFont(size: sizes.headText))
            .foregroundStyle(TrainPalette.heads)
            .fixedSize()
    }
}

/// The sets of the exercise in hand: the finished ones, the one being done in
/// its framed panel, those still to do, and what comes once there are none.
struct LiveSetTable: View {
    static let currentID = "train.current"

    let store: LiveWorkoutStore
    let place: TrainPlace
    let page: LiveWorkoutPresentation
    let block: LiveWorkout.Block
    let hit: LiveWorkoutStore.Hit?
    let sizes: SetTableSizes
    let finish: () -> Void

    var body: some View {
        let rows = page.rows(block)
        let lastLogged = rows.last { $0.state == .logged }?.id, isOpenAgain = page.workout.reopened?.block == block.id
        VStack(spacing: 0) {
            ForEach(rows) { row in
                if row.state == .current {
                    CurrentSetPanel(store: store, place: place, page: page, block: block, row: row, sizes: sizes)
                        .padding(.top, row.id == rows.first?.id ? 2 : 0)
                        .padding(.bottom, sizes.panelGap)
                        .anchorPreference(key: HitPlaceKey.self, value: .bounds) { [.panel: $0] }
                        .transformAnchorPreference(key: PanelAnchorKey.self, value: .bounds) { $0?.openSet = $1 }
                        .id(Self.currentID)
                } else {
                    SetRowView(row: row, rivalName: page.workout.rivalMatch?.name ?? RowRivalInstant.name, rook: page.workout.rookLift(row.id), hit: hit?.row == row.id ? hit : nil, sizes: sizes, place: place,
                               undo: !isOpenAgain && row.id == lastLogged ? { undo() } : nil,
                               correct: isOpenAgain && row.state == .logged ? { correct(row.id) } : nil)
                        .padding(.bottom, sizes.rowGap)
                }
            }
            if page.workout.current == nil, page.workout.correcting == nil { allDone.id(Self.currentID) }
            Button {
                place.panel = nil
                store.change { $0.addSet(to: block.id, id: UUID()) }
            } label: {
                Text(WorkoutLogCopy.addSet)
                    .font(IronroadStyle.gameFont(size: sizes.addText))
                    .foregroundStyle(IronroadStyle.muted)
                    .padding(.leading, sizes.inset + sizes.block + sizes.blockGap + sizes.columnGap)
                    .frame(maxWidth: .infinity, minHeight: sizes.addHeight, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.add-set")
            if let next = page.workout.next.flatMap(page.workout.block) { nextCard(next).id(Self.currentID) }
        }
    }

    private func undo() {
        place.panel = nil
        store.undoLast(in: block.id)
    }

    private func correct(_ row: LiveWorkout.RowReference) {
        place.panel = nil
        store.change { $0.correct(row) }
    }

    private var allDone: some View {
        VStack(spacing: 0) {
            Text(WorkoutLogCopy.allSetsDone)
                .font(IronroadStyle.gameFont(size: sizes.cardTitle))
                .foregroundStyle(IronroadStyle.cream)
                .frame(maxHeight: .infinity)
            Button(WorkoutLogCopy.finishAll, action: finish)
                .buttonStyle(TrainStartButtonStyle(height: sizes.button, text: sizes.finishText))
                .accessibilityIdentifier("train.finish")
        }
        .modifier(SetPanel(sizes: sizes, padding: EdgeInsets(top: 0, leading: sizes.cardPadding.leading, bottom: sizes.doneFoot, trailing: sizes.cardPadding.trailing)))
        .padding(.bottom, sizes.panelGap)
    }

    /// The next exercise, in the place of the set that would be done now.
    private func nextCard(_ next: LiveWorkout.Block) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TrainExerciseArt(templateID: next.templateID).frame(width: sizes.nextPicture, height: sizes.nextPicture)
                VStack(alignment: .leading, spacing: 0) {
                    IronroadStyle.wordsText(page.name(next), size: sizes.name - 4)
                        .foregroundStyle(IronroadStyle.cream)
                    IronroadStyle.wordsText(page.facts(next), size: sizes.headText)
                        .font(IronroadStyle.gameFont(size: sizes.headText))
                        .foregroundStyle(IronroadStyle.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let xp = page.toCome(next) {
                    IronroadStyle.numberText(xp, size: sizes.last)
                        .font(IronroadStyle.gameFont(size: sizes.last))
                        .foregroundStyle(TrainPalette.heads)
                }
            }
            .frame(minHeight: sizes.nextPicture, maxHeight: .infinity)
            Button(WorkoutLogCopy.nextExercise) {
                place.panel = nil
                store.change { $0.bringForward(next.id) }
            }
            .buttonStyle(TrainStartButtonStyle(height: sizes.nextButton, text: sizes.buttonText))
            .accessibilityIdentifier("train.next-exercise")
        }
        .modifier(SetPanel(sizes: sizes, padding: sizes.nextPadding, height: sizes.panel - 12, isGrowing: true))
        .padding(.top, 2)
        .padding(.bottom, 8)
    }
}

/// The framed panel the set in hand has, and the cards that take its place.
struct SetPanel: ViewModifier {
    let sizes: SetTableSizes
    var padding: EdgeInsets?
    var height: CGFloat?
    /// A name of two lines makes the card taller.
    var isGrowing = false

    init(sizes: SetTableSizes, padding: EdgeInsets? = nil, height: CGFloat? = nil, isGrowing: Bool = false) {
        self.sizes = sizes
        self.padding = padding
        self.height = height
        self.isGrowing = isGrowing
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: sizes.panelCorner)
        content
            .padding(padding ?? sizes.cardPadding)
            .frame(maxWidth: .infinity)
            .frame(minHeight: height ?? sizes.panel, maxHeight: isGrowing ? nil : height ?? sizes.panel)
            .background(TrainPalette.panel, in: shape)
            .overlay { shape.strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2) }
    }
}

/// The table's columns, which its heads, its rows and the panel all stand in.
struct SetColumns<Block: View, Last: View, Load: View, Count: View, XP: View, Check: View>: View {
    let sizes: SetTableSizes
    @ViewBuilder let block: Block
    @ViewBuilder let last: Last
    @ViewBuilder let load: Load
    @ViewBuilder let count: Count
    @ViewBuilder let xp: XP
    @ViewBuilder let check: Check

    var body: some View {
        HStack(spacing: sizes.columnGap) {
            block.padding(.trailing, sizes.blockGap)
            ZStack(alignment: .leading) { Color.clear; last }.frame(width: sizes.lastColumn, alignment: .leading)
            ZStack { Color.clear; load }.frame(width: sizes.loadColumn)
            ZStack { Color.clear; count }.frame(width: sizes.countColumn)
            ZStack(alignment: .trailing) { Color.clear; xp }.frame(maxWidth: .infinity)
            ZStack(alignment: sizes.checkPlace) { Color.clear; check }.frame(width: sizes.tickColumn).padding(.leading, sizes.tickGap)
        }
        .padding(.leading, sizes.inset)
        .padding(.trailing, sizes.trailing)
    }
}

/// The small square at the start of a set: its number, or W, F or D. It opens
/// the kinds a set can be.
struct SetBlock: View {
    let row: LiveWorkoutPresentation.Row
    let sizes: SetTableSizes
    let place: TrainPlace

    var body: some View {
        let isOpen = place.panel == .kind(row.id)
        Button { place.panel = isOpen ? nil : .kind(row.id) } label: {
            Group {
                if row.hasRecord, !row.hasLetter {
                    RecordRosette(size: sizes.rosette.row)
                } else {
                    Text(row.mark)
                        .font(IronroadStyle.gameFont(size: sizes.blockText))
                        .foregroundStyle(row.state == .toDo && !row.hasLetter ? TrainPalette.toDoBlock : TrainPalette.mark(row.kind))
                }
            }
                .frame(width: sizes.block, height: sizes.block)
                .background {
                    let shape = RoundedRectangle(cornerRadius: sizes.blockCorner), isLogged = row.state == .logged
                    shape.fill(isLogged ? TrainPalette.loggedBlock : TrainPalette.well)
                        .overlay { shape.strokeBorder(isLogged ? TrainPalette.loggedBlockEdge : TrainPalette.blockEdge) }
                }
                // As tall as its row, for a thumb.
                .frame(height: min(sizes.row, 44))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .anchorPreference(key: PanelAnchorKey.self, value: .bounds) { isOpen ? PanelAnchors(button: $0) : nil }
        .accessibilityIdentifier("train.block")
    }
}

private extension LiveWorkoutPresentation.Row {
    /// W, F or D, which the rosette leaves in its place.
    var hasLetter: Bool { mark.first?.isNumber != true }
}

/// A set that is logged, or still to do.
private struct SetRowView: View {
    let row: LiveWorkoutPresentation.Row
    let rivalName: String
    let rook: RookLift?
    /// Only when this is the set just logged.
    let hit: LiveWorkoutStore.Hit?
    let sizes: SetTableSizes
    let place: TrainPlace
    /// Only the last finished row can be taken back.
    let undo: (() -> Void)?
    /// Any row of a finished exercise that is open again, to be put right where it stands.
    let correct: (() -> Void)?

    private var isLogged: Bool { row.state == .logged }

    var body: some View {
        ZStack {
            if let act = undo ?? correct {
                Button(action: act) { figures.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(undo == nil ? "train.correct" : "train.undo")
            } else {
                figures
            }
            HStack {
                SetBlock(row: row, sizes: sizes, place: place)
                Spacer(minLength: 0)
            }
            .padding(.leading, sizes.inset)
        }
        .frame(height: sizes.row)
        .background {
            if isLogged {
                HitTimeline(hit: hit) { time in
                    TrainPalette.logged.mix(with: TrainPalette.flash, by: time.map(SetHitMotion.flash) ?? 0)
                }
            }
        }
        .anchorPreference(key: HitPlaceKey.self, value: .bounds) { hit == nil ? [:] : [.row: $0] }
        .containerIdentifier(isLogged ? "train.row.logged" : "train.row.to-do")
    }

    private var figures: some View {
        SetColumns(sizes: sizes) {
            Color.clear.frame(width: sizes.block)
        } last: {
            if let last = row.last {
                IronroadStyle.numberText(last, size: sizes.lastText)
                    .font(IronroadStyle.gameFont(size: last == WorkoutLogCopy.firstTime ? sizes.lastText * 0.9 : sizes.lastText))
                    .foregroundStyle(row.beatsLast ? TrainPalette.good : row.fallsShort ? TrainPalette.rest : isLogged ? TrainPalette.loggedLast : TrainPalette.toDo)
                    .fixedSize()
                    .offset(y: last.contains("×") ? sizes.timesDrop : 0)
            }
        } load: {
            figure(row.load)
        } count: {
            figure(row.count)
        } xp: {
            if let rook, isLogged {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        RookPill(rivalName: rivalName, lift: rook, size: sizes.headText)
                        experience
                    }.fixedSize()
                    HStack(spacing: 3) {
                        RookPill(rivalName: rivalName, lift: rook, size: sizes.headText, compact: true)
                        experience
                    }.fixedSize()
                    experience
                }
            } else {
                experience
            }
        } check: {
            if row.hasRecord, row.hasLetter {
                RecordRosette(size: min(sizes.rosette.row, sizes.tickColumn))
            } else if isLogged {
                TrainCheck()
                    .stroke(TrainPalette.good, lineWidth: sizes.checkLine)
                    .padding(2)
                    .frame(width: sizes.check.width, height: sizes.check.height)
            }
        }
    }

    @ViewBuilder
    private var experience: some View {
        switch row.xp {
        case .figure(let xp):
            IronroadStyle.numberText(xp, size: sizes.xp)
                .font(IronroadStyle.gameFont(size: sizes.xp))
                .foregroundStyle(row.kind == "warmup" ? IronroadStyle.muted : IronroadStyle.figure)
                .fixedSize()
        case .waiting:
            Text(WorkoutLogCopy.xpWaiting)
                .font(IronroadStyle.gameFont(size: sizes.headText))
                .foregroundStyle(TrainPalette.loggedLast)
                .fixedSize()
        case .blank:
            EmptyView()
        }
    }

    @ViewBuilder
    private func figure(_ figure: String?) -> some View {
        if let figure {
            Text(figure)
                .font(IronroadStyle.gameFont(size: sizes.figure))
                .foregroundStyle(isLogged ? IronroadStyle.cream : TrainPalette.toDo)
                .fixedSize()
        }
    }
}

private struct RookPill: View {
    let rivalName: String
    let lift: RookLift
    let size: CGFloat
    var compact = false

    var body: some View {
        let name = compact ? "" : "\(rivalName)  "
        Text(name + WorkoutLogCopy.rookSet(lift, compact: true))
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(Color(hex: 0xF1CBFA))
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, compact ? 4 : 7).padding(.vertical, 3)
            .background(Color(hex: 0x2D1F2B), in: Capsule())
            .overlay(Capsule().stroke(Color(hex: 0xAC7999)))
    }
}

/// The set being done: what it was last time, its weight, and the strip of
/// counts that logs it. A run, a row or a ride has its clock instead.
struct CurrentSetPanel: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let page: LiveWorkoutPresentation
    let block: LiveWorkout.Block
    let row: LiveWorkoutPresentation.Row
    let sizes: SetTableSizes
    /// What to do to the bar, on the rest road.
    var advice: String?

    private var kind: LiftEntryKind { page.kind(block) }
    /// The seconds are being typed, or the kind chosen that only the strip leads to.
    private var isTyped: Bool { place.panel == .typedHold(row.id) || place.panel == .kind(row.id) || isPutRight }
    /// It is logged, and says something else from now on.
    private var isPutRight: Bool { page.workout.correcting == row.id }

    var body: some View {
        if kind == .distance {
            DistanceCard(store: store, place: place, page: page, row: row.id, sizes: sizes)
        } else if kind == .timed, !isTyped {
            HoldPanel(store: store, place: place, page: page, row: row.id, sizes: sizes)
        } else {
            VStack(spacing: 0) {
                HStack(spacing: sizes.columnGap) {
                    SetBlock(row: row, sizes: sizes, place: place).padding(.trailing, sizes.blockGap)
                    ZStack(alignment: .leading) {
                        Color.clear
                        if let last = row.last {
                            IronroadStyle.numberText(last, size: sizes.lastText)
                                .font(IronroadStyle.gameFont(size: last == WorkoutLogCopy.firstTime ? sizes.lastText * 0.9 : sizes.lastText))
                                .foregroundStyle(TrainPalette.heads)
                                .fixedSize()
                                .offset(y: last.contains("×") ? sizes.timesDrop : 0)
                        }
                    }
                    .frame(width: sizes.lastColumn)
                    if kind != .bodyweight, kind != .timed { weight }
                    Spacer(minLength: 0)
                    if let advice {
                        RestAdvice(words: advice).padding(.trailing, sizes.panelPadding.trailing)
                    } else if let lift = page.workout.rookLift(row.id) {
                        Menu {
                            Button("Train solo") { store.change { $0.trainSolo() } }
                        } label: {
                            RookPill(rivalName: page.workout.rivalMatch?.name ?? RowRivalInstant.name, lift: lift, size: sizes.lastText)
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, sizes.panelPadding.trailing)
                        .accessibilityIdentifier("train.rook")
                    }
                }
                .frame(height: sizes.weight.height)
                .padding(.leading, sizes.panelPadding.leading)
                Spacer(minLength: 0)
                RepStrip(xp: store.strip, step: kind == .timed ? LiveWorkoutScorer.holdStep : 1, aim: page.aim(row.id),
                         record: isPutRight ? nil : LiveRecords.rosette(page.workout, through: store.strip.count), sizes: sizes, log: log)
                    .modifier(TapsOnceStill())
                    // Another set starts its own strip, at its own aim. A new weight does not.
                    .id(row.id)
            }
            .modifier(SetPanel(sizes: sizes, padding: EdgeInsets(top: sizes.panelPadding.top, leading: 2, bottom: sizes.panelPadding.bottom, trailing: 2)))
            .containerIdentifier("train.set")
        }
    }

    private func log(_ count: Int) {
        place.panel = nil
        let entry: LiveWorkout.Entry = kind == .timed ? .hold(seconds: Double(count * LiveWorkoutScorer.holdStep)) : .repetitions(count)
        if isPutRight { store.putRight(entry) } else { store.log(entry) }
    }

    private var weight: some View {
        let isOpen = place.panel == .weight(row.id)
        return Button { place.panel = isOpen ? nil : .weight(row.id) } label: {
            HStack(spacing: sizes.weightGap) {
                // A lift with no weight yet has only its unit to tap.
                HStack(spacing: sizes.weightText * 0.32) {
                    if let load = row.load { Text(load) }
                    Text(WorkoutLogCopy.kilogramsHead)
                }
                .font(IronroadStyle.gameFont(size: sizes.weightText))
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize()
                TrainChevron().stroke(IronroadStyle.muted, lineWidth: sizes.chevronLine)
                    .padding(EdgeInsets(top: sizes.chevronLine / 2, leading: sizes.chevronLine / 2, bottom: sizes.chevronLine, trailing: sizes.chevronLine / 2))
                    .frame(width: sizes.chevron.width, height: sizes.chevron.height)
            }
            .padding(.horizontal, isOpen ? 14 : 13)
            .frame(minWidth: sizes.weight.width, minHeight: sizes.weight.height, maxHeight: sizes.weight.height)
            .background {
                let shape = RoundedRectangle(cornerRadius: sizes.weightCorner)
                shape.fill(TrainPalette.well)
                    .overlay { shape.strokeBorder(isOpen ? IronroadStyle.figure : TrainPalette.quietEdge, lineWidth: isOpen ? 2 : 1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .anchorPreference(key: PanelAnchorKey.self, value: .bounds) { isOpen ? PanelAnchors(button: $0) : nil }
        .accessibilityIdentifier("train.weight")
    }
}

/// A run, a row or a ride inside the workout: how far, the time last time, and
/// a clock to do it by. Either figure can be typed instead.
private struct DistanceCard: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let page: LiveWorkoutPresentation
    let row: LiveWorkout.RowReference
    let sizes: SetTableSizes

    var body: some View {
        let isTimed = page.workout.distanceClock?.row == row || page.workout.row(row)?.set.durationSeconds != nil
        VStack(spacing: 0) {
            DistanceFigures(place: place, page: page, row: row, sizes: sizes)
                .frame(maxHeight: .infinity)
            HStack(spacing: 10) {
                if let clock = page.workout.distanceClock, clock.row == row, let road = page.setRoad {
                    Button { place.openSetRoad() } label: { JourneyMark(ground: road.kit.ground) }
                        .buttonStyle(TrainQuietButtonStyle(width: sizes.button, height: sizes.button, text: sizes.buttonText))
                        .accessibilityIdentifier("train.set-road.open")
                }
                Button(isTimed ? WorkoutLogCopy.done : WorkoutLogCopy.startNow) {
                    place.panel = nil
                    if isTimed { store.logDistance(row) } else { store.change { $0.startClock(at: store.now) } }
                }
                .buttonStyle(TrainStartButtonStyle(height: sizes.button, text: sizes.buttonText))
                .modifier(TapsOnceStill())
                .accessibilityIdentifier(isTimed ? "train.done" : "train.start-now")
            }
        }
        .modifier(SetPanel(sizes: sizes))
        .containerIdentifier("train.set")
    }
}

/// How far and how long, in the set's card and under its road.
struct DistanceFigures: View {
    let place: TrainPlace
    let page: LiveWorkoutPresentation
    let row: LiveWorkout.RowReference
    let sizes: SetTableSizes
    /// Of the exercise, where nothing else on the screen says it.
    var name: String?
    /// The clock across the page, as a run's is when there is only a clock.
    var isLarge = false
    var clockSize: CGFloat?
    @Environment(\.workoutInstant) private var still

    var body: some View {
        let set = page.workout.row(row)?.set
        let distance = WorkoutLogCopy.metres(set?.distanceMetres ?? 0)
        let last = page.last(row)?.durationSeconds.map { WorkoutLogCopy.last(WorkoutLogCopy.clock($0)) } ?? WorkoutLogCopy.timeHead
        let clock = page.workout.distanceClock.flatMap { $0.row == row ? $0 : nil }
        let isTimed = clock != nil || set?.durationSeconds != nil
        VStack(alignment: .leading, spacing: 14) {
            if let name {
                IronroadStyle.wordsText(name, size: sizes.name)
                    .foregroundStyle(IronroadStyle.cream)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("train.exercise.name")
            }
            if isLarge {
                Spacer(minLength: 0)
                figure(.time, size: 180, colour: IronroadStyle.figure, isWide: true) { time(set, clock) }
                    .darkEdge(2)
                    .frame(height: 151)
                HStack(spacing: 12) {
                    figure(.distance, size: 30, colour: IronroadStyle.cream) { IronroadStyle.numberText(distance, size: 30) }
                    Spacer(minLength: 0)
                    Text(last).font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.muted).fixedSize()
                }
                Spacer(minLength: 0)
            } else {
                HStack(alignment: isTimed ? .center : .lastTextBaseline, spacing: 12) {
                    if isTimed {
                        figure(.time, size: clockSize ?? sizes.clock, colour: IronroadStyle.figure) { time(set, clock) }
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 0) {
                            figure(.distance, size: sizes.cardFacts, colour: IronroadStyle.cream) { IronroadStyle.numberText(distance, size: sizes.cardFacts) }.frame(height: sizes.cardFacts * 0.923)
                            Text(last)
                                .font(IronroadStyle.gameFont(size: sizes.cardFacts))
                                .foregroundStyle(IronroadStyle.muted)
                                .fixedSize()
                                .frame(height: sizes.cardFacts * 0.923)
                        }
                    } else {
                        figure(.distance, size: sizes.distance, colour: IronroadStyle.figure) { IronroadStyle.numberText(distance, size: sizes.distance) }
                        Spacer(minLength: 0)
                        figure(.time, size: sizes.cardFacts, colour: IronroadStyle.muted) { Text(last) }.offset(y: sizes.factsDrop)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func time(_ set: LoggedSet?, _ clock: LiveWorkout.DistanceClock?) -> some View {
        if let seconds = set?.durationSeconds {
            Text(WorkoutLogCopy.clock(seconds))
        } else if let clock {
            TimelineView(.periodic(from: clock.startedAt, by: 1)) { timeline in
                Text(WorkoutLogCopy.clock((still ?? timeline.date).timeIntervalSince(clock.startedAt)))
            }
        }
    }

    /// `isWide` for one that has the whole width, and is made smaller to fit it past an hour.
    private func figure(_ field: TrainPlace.EntryField, size: CGFloat, colour: Color, isWide: Bool = false, @ViewBuilder _ words: () -> some View) -> some View {
        let isOpen = place.panel == .entry(row, field)
        return Button { place.panel = isOpen ? nil : .entry(row, field) } label: {
            words()
                .font(IronroadStyle.gameFont(size: size))
                .foregroundStyle(colour)
                .lineLimit(1)
                .minimumScaleFactor(isWide ? 0.4 : 1)
                .fixedSize(horizontal: !isWide, vertical: true)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .anchorPreference(key: PanelAnchorKey.self, value: .bounds) { isOpen ? PanelAnchors(button: $0) : nil }
        .accessibilityIdentifier(field == .time ? "train.time" : "train.distance")
    }
}
