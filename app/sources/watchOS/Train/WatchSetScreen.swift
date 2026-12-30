import IronroadCore
import SwiftUI

/// One set: its weight and its count on two drums that the crown turns, and
/// one large tick.
struct WatchSetScreen: View {
    let train: WatchTrain
    let row: LiveWorkout.RowReference
    @State private var crown = 0.0
    @State private var notch = 0
    @State private var isChoosingKind = false
    @FocusState private var hasCrown: Bool
    @Environment(\.isLuminanceReduced) private var isWristDown

    var body: some View {
        if isChoosingKind, let block = train.workout?.block(row.block), let index = block.rows.firstIndex(where: { $0.id == row.row }) {
            WatchSetKindPage(kinds: block.rows.map(\.set.kind), index: index) { choice in
                isChoosingKind = false
                switch choice {
                case .kind(let kind): train.choose(kind: kind)
                case .remove: train.removeSet()
                case .leave: break
                }
            }
        } else if let page = train.presentation(), let block = page.workout.block(row.block), let set = page.workout.row(row) {
            let rival = comparison(page.workout)
            WatchTrainPage(hasStone: rival.marker == nil && rival.separate == nil) { scale in
                if rival.marker != nil || rival.separate != nil {
                    Color(hex: 0x15110B)
                }
                head(page, block, set, scale, separate: rival.separate)
                if page.kind(block) == .distance, train.isTiming {
                    // The clock moves by itself, so nothing here waits for a touch.
                    TimelineView(.periodic(from: page.workout.distanceClock?.startedAt ?? .now, by: 1)) { moment in
                        drums(page, block, set, scale, clocked: page.workout.distanceClock.map { train.time(moment.date).timeIntervalSince($0.startedAt) })
                    }
                } else {
                    drums(page, block, set, scale, clocked: nil, rook: rival.marker)
                }
                foot(page.kind(block), set, scale)
                if let rest = page.workout.rest {
                    TimelineView(.periodic(from: rest.endsAt.addingTimeInterval(-3_600), by: 1)) { moment in
                        resting(train.time(moment.date), above: page.name(block), scale)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 20).onEnded { drag in
                guard drag.translation.height > 0, abs(drag.translation.height) > abs(drag.translation.width) else { return }
                train.backToRest()
            })
            .focusable(train.isOpen(row))
            .focused($hasCrown)
            .digitalCrownRotation($crown, from: -100_000, through: 100_000, by: 1, sensitivity: .low, isContinuous: false,
                                  isHapticFeedbackEnabled: true)
            .onChange(of: crown) { _, place in
                let next = Int(place.rounded())
                guard next != notch else { return }
                train.turn(by: next - notch)
                notch = next
            }
            .onAppear { hasCrown = true }
            .onChange(of: row) { hasCrown = true }
            .onChange(of: train.isOpen(row)) { hasCrown = true }
            .containerIdentifier("watch.train.set")
        }
    }

    /// An adjacent rep can carry his portrait. A different weight, a count off
    /// the drum needs his actual figures instead.
    private func comparison(_ workout: LiveWorkout) -> (marker: Double?, separate: RookLift?) {
        guard let lift = workout.rookLift(row), let drum = train.drum(.second, row) else { return (nil, nil) }
        let count = Double(lift.reps)
        guard train.figures(row).weight == lift.kilograms,
              drum.value == count || drum.above == count || drum.below == count else { return (nil, lift) }
        return (count, nil)
    }

    private func head(_ page: LiveWorkoutPresentation, _ block: LiveWorkout.Block, _ set: LiveWorkout.SetRow,
                      _ scale: WatchBoardScale, separate: RookLift?) -> some View {
        ZStack(alignment: .topLeading) {
            Button { train.showOverview() } label: { arrow(isForward: false, scale, 9, 14, 2.8) }
                .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 30, height: 30, corner: 15))
                .placed(scale, 14, 9, 30, 30)
                .accessibilityIdentifier("watch.train.back")
            Button { isChoosingKind = true } label: {
                HStack(spacing: scale(5)) {
                    WatchSetBlocks(block: block, shown: row.row, scale: scale, width: 15, height: 7, room: 84)
                    if set.set.kind != "normal", let mark = mark(block) {
                        Text(mark).font(IronroadStyle.gameFont(size: scale(15))).foregroundStyle(WatchTrainColour.quiet)
                    }
                }
                .frame(width: scale(96), height: scale(34), alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .placed(scale, 52, 6.5, 96, 34, alignment: .leading)
            .accessibilityIdentifier("watch.train.set.kind")
            if let separate {
                Text(page.name(block))
                    .font(IronroadStyle.gameFont(size: scale(18)))
                    .foregroundStyle(WatchTrainColour.cream)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .placed(scale, 14, 40, page.workout.rest == nil ? 180 : 132, 20, alignment: .leading)
                HStack(spacing: scale(5)) {
                    RookPortrait(size: scale(18))
                    Text(RowRivalInstant.name).foregroundStyle(Color(hex: 0xEEC1FA))
                    Text(WorkoutLogCopy.rookSet(separate)).foregroundStyle(WatchTrainColour.figure)
                }
                .font(IronroadStyle.gameFont(size: scale(17)))
                .lineLimit(1).minimumScaleFactor(0.8)
                .placed(scale, 14, 60, 176, 21, alignment: .leading)
            } else {
                name(page.name(block), scale)
            }
        }
    }

    /// A rest that runs on behind the set: what is left of it, under the clock, and the way back to it.
    @ViewBuilder
    private func resting(_ now: Date, above name: String, _ scale: WatchBoardScale) -> some View {
        if let rest = train.restBehind(at: now) {
            let left = max(0, rest.endsAt.timeIntervalSince(now).rounded(.up))
            ZStack(alignment: .topLeading) {
                Color.clear.allowsHitTesting(false)
                Button { train.backToRest() } label: {
                    Text(left > 0 ? WatchRestScreen.clock(left, isWristDown: isWristDown) : WorkoutLogCopy.ready)
                        .font(IronroadStyle.gameFont(size: scale(17))).foregroundStyle(WatchTrainColour.amber)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: scale(38), height: scale(24), alignment: .trailing)
                        // Ends where the clock over it does. The corner beside it is touched as well.
                        .padding(.trailing, scale(22))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // The Watch's own clock ends 31.5 down, which is lower than it is drawn. The time is as far
                // under it as on the board, or as far as a name of two lines leaves room for.
                .placed(scale, 148, isLong(name) ? 26.5 : 30.5, 60, 24, alignment: .leading)
                .accessibilityIdentifier("watch.train.set.rest")
                WatchRunDots(isLower: true, scale: scale)
            }
        }
    }

    private func isLong(_ name: String) -> Bool { name.count > 17 }

    /// Always whole. A long one has two lines in the room of the short one's one.
    @ViewBuilder
    private func name(_ name: String, _ scale: WatchBoardScale) -> some View {
        let isLong = self.isLong(name)
        let text = Text(name).font(IronroadStyle.gameFont(size: scale(isLong ? 16 : 22))).foregroundStyle(WatchTrainColour.cream)
            .lineLimit(2).minimumScaleFactor(0.6)
        if isLong, #available(watchOS 26, *) {
            text.lineHeight(.exact(points: scale(14))).fixedSize(horizontal: false, vertical: true)
                // Lines closer than the letters' own stand lower than their place.
                .offset(y: scale(7 - 16 * 0.75))
                .placed(scale, 14, 44, 182, 26, alignment: .leading)
        } else {
            text.placed(scale, 14, isLong ? 40 : 44, 182, isLong ? 40 : 26, alignment: .leading)
        }
    }

    /// "W", "F" or "D", where the set is not an ordinary one.
    private func mark(_ block: LiveWorkout.Block) -> String? {
        guard let index = block.rows.firstIndex(where: { $0.id == row.row }) else { return nil }
        return SetComparison.marks(block.rows.map(\.set.kind))[index]
    }

    private func arrow(isForward: Bool, _ scale: WatchBoardScale, _ width: CGFloat, _ height: CGFloat, _ line: CGFloat) -> some View {
        WatchTrainArrow(isForward: isForward).stroke(Color(hex: 0xFFE7B0), lineWidth: scale(line))
            .frame(width: scale(width * 0.6), height: scale(height * 0.75))
    }

    // MARK: - The drums

    @ViewBuilder
    private func drums(_ page: LiveWorkoutPresentation, _ block: LiveWorkout.Block, _ set: LiveWorkout.SetRow, _ scale: WatchBoardScale,
                       clocked: TimeInterval?, rook: Double? = nil) -> some View {
        let kind = page.kind(block), figures = train.figures(row), isOpen = train.isOpen(row)
        let aligned = rook != nil
        let top: CGFloat = aligned ? 79 : 84
        let height: CGFloat = aligned ? 92 : 88
        if let first = train.drum(.first, row) {
            WatchDrum(drum: first, isLit: isOpen && train.lit == .first, scale: scale, aligned: aligned) { value, isChosen in
                kind == .distance ? WorkoutLogCopy.number(value) + (isChosen ? " m" : "")
                    : (WorkoutLogCopy.weight(value, kind: kind) ?? "") + (isChosen ? " kg" : "")
            }
            .onTapGesture { if isOpen { train.lit = .first } }
            .placed(scale, 9, top, 92, height)
            .accessibilityIdentifier("watch.train.drum.weight")
        }
        if let second = train.drum(.second, row) {
            let hasOne = train.drum(.first, row) == nil
            let running = clocked.map { CrownDrum(value: max(0, $0.rounded(.down)), step: 1, range: 0...LoggedWorkoutLimits.length) }
            WatchDrum(drum: figures.hasOwnTime ? second : running ?? second, isLit: isOpen && train.lit == .second, scale: scale,
                      aligned: aligned, record: train.recordRepetitions(row).map(Double.init), rook: rook) { value, _ in
                kind == .timed || kind == .distance ? WorkoutLogCopy.clock(value) : "× \(Int(value))"
            }
            .onTapGesture { if isOpen { train.lit = .second } }
            .placed(scale, hasOne ? 38 : 107, top, hasOne ? 132 : 92, height)
            .accessibilityIdentifier("watch.train.drum.count")
        }
    }

    // MARK: - The foot

    private func foot(_ kind: LiftEntryKind, _ set: LiveWorkout.SetRow, _ scale: WatchBoardScale) -> some View {
        ZStack(alignment: .topLeading) {
            step(-1, scale).placed(scale, 10, 182, 36, 42)
            step(1, scale).placed(scale, 162, 182, 36, 42)
            if train.isOpen(row) {
                Button { train.tick() } label: {
                    if kind == .timed || kind == .distance {
                        let isDone = set.loggedAt != nil || kind == .distance && (train.isTiming || train.figures(row).hasOwnTime)
                        Text(isDone ? WorkoutLogCopy.doneOnWatch : WorkoutLogCopy.startOnWatch)
                    } else {
                        WatchTrainTick().stroke(WatchTrainColour.figure, lineWidth: scale(5.7)).frame(width: scale(27), height: scale(18))
                    }
                }
                .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 100, height: 50, corner: 15, text: 22))
                .placed(scale, 54, 179, 100, 50)
                .accessibilityIdentifier("watch.train.tick")
            } else if train.canUndo {
                Button(WorkoutLogCopy.undo) { train.undo() }
                    .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 100, height: 50, corner: 15, text: 22))
                    .placed(scale, 54, 179, 100, 50)
                    .accessibilityIdentifier("watch.train.undo")
            } else if train.canChange {
                Button(WorkoutLogCopy.change) { train.change() }
                    .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 100, height: 50, corner: 15, text: 22))
                    .placed(scale, 54, 179, 100, 50)
                    .accessibilityIdentifier("watch.train.change")
            }
        }
    }

    private func step(_ way: Int, _ scale: WatchBoardScale) -> some View {
        Button { train.move(way) } label: { arrow(isForward: way > 0, scale, 10, 16, 2.5) }
            .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 36, height: 42, corner: 12))
            .accessibilityIdentifier(way > 0 ? "watch.train.next" : "watch.train.previous")
    }
}

/// A shaded drum: the chosen figure between two bronze lines, the one before
/// it above and the one after it below.
struct WatchDrum: View {
    let drum: CrownDrum
    let isLit: Bool
    let scale: WatchBoardScale
    var aligned = false
    /// The figure that would be a record, which has the rosette beside it wherever it stands.
    var record: Double?
    var rook: Double? = nil
    let words: (_ value: Double, _ isChosen: Bool) -> String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: scale(12))
        VStack(spacing: 0) {
            side(drum.above, faint: aligned ? 1 : 0.6).frame(height: scale(aligned ? 29 : 27))
            if !aligned { WatchTrainColour.line.frame(height: 1) }
            HStack(spacing: scale(3)) {
                // On a shared count the rosette and portrait flank the number.
                if drum.value == record, drum.value == rook { WatchRosette(side: scale(14)) }
                IronroadStyle.numberText(words(drum.value, true), size: scale(aligned ? 28 : 33))
                    .foregroundStyle(isLit && !aligned ? WatchTrainColour.figure : WatchTrainColour.cream)
                    .lineLimit(1).minimumScaleFactor(0.55)
                if drum.value == record, drum.value != rook { WatchRosette(side: scale(21)) }
                if drum.value == rook { RookPortrait(size: scale(23)) }
            }
            .padding(.horizontal, scale(4))
            .frame(maxWidth: .infinity).frame(height: scale(aligned ? 34 : 33))
            .background(aligned ? Color(hex: 0x302416) : Color.clear)
            if !aligned { WatchTrainColour.line.frame(height: 1) }
            side(drum.below).frame(height: scale(aligned ? 29 : 26))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if aligned {
                WatchTrainColour.well
            } else {
                LinearGradient(stops: [
                    .init(color: Color(hex: 0x070503), location: 0), .init(color: Color(hex: 0x241C11), location: 0.32),
                    .init(color: Color(hex: 0x33291A), location: 0.5), .init(color: Color(hex: 0x241C11), location: 0.68),
                    .init(color: Color(hex: 0x070503), location: 1)], startPoint: .top, endPoint: .bottom)
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(isLit ? WatchTrainColour.figure : Color(hex: 0x6D5A38), lineWidth: isLit ? 2 : 1) }
        .contentShape(shape)
    }

    private func side(_ value: Double?, faint: Double = 1) -> some View {
        HStack(spacing: scale(4)) {
            if let value, value == record, value == rook { WatchRosette(side: scale(14)) }
            IronroadStyle.numberText(value.map { words($0, false) } ?? "", size: scale(18))
                .foregroundStyle(WatchTrainColour.quiet).opacity(faint).lineLimit(1).minimumScaleFactor(0.6)
            if let value, value == record, value != rook { WatchRosette(side: scale(16)) }
            if let value, value == rook { RookPortrait(size: scale(19)) }
        }
    }
}

/// What sort of set it is, and the way to take it out. One tap does it.
struct WatchSetKindPage: View {
    enum Choice { case kind(String), remove, leave }
    let kinds: [String]
    let index: Int
    let choose: (Choice) -> Void

    var body: some View {
        WatchTrainPage { scale in
            ScrollView {
                VStack(spacing: scale(6)) {
                    HStack(spacing: scale(8)) {
                        Button { choose(.leave) } label: {
                            WatchTrainArrow(isForward: false).stroke(Color(hex: 0xFFE7B0), lineWidth: scale(2.8)).frame(width: scale(5.4), height: scale(10.5))
                        }
                        .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 30, height: 30, corner: 15))
                        Text(WorkoutLogCopy.setType).font(IronroadStyle.gameFont(size: scale(18))).foregroundStyle(WatchTrainColour.heading)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, scale(14))
                    row("warmup", WorkoutLogCopy.warmUp, scale)
                    row("normal", WorkoutLogCopy.normalSet, scale)
                    row("failure", WorkoutLogCopy.failureSet, scale)
                    row("dropset", WorkoutLogCopy.dropSet, scale)
                    Button(WorkoutLogCopy.removeSet) { choose(.remove) }
                        .buttonStyle(WatchTrainButtonStyle(look: .red, scale: scale, width: 184, height: 40, text: 18))
                        .accessibilityIdentifier("watch.train.kind.remove")
                }
                .frame(maxWidth: .infinity)
                .padding(.top, scale(9)).padding(.bottom, scale(20))
            }
            .scrollIndicators(.hidden)
        }
        .containerIdentifier("watch.train.kind")
    }

    private func row(_ kind: String, _ words: String, _ scale: WatchBoardScale) -> some View {
        Button { choose(.kind(kind)) } label: {
            HStack {
                Text(words)
                Spacer(minLength: 0)
                if kinds[index] == kind {
                    WatchTrainTick().stroke(WatchTrainColour.done, lineWidth: scale(3.5)).frame(width: scale(16), height: scale(11))
                }
            }
            .padding(.horizontal, scale(14))
        }
        .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 184, height: 40, text: 18))
        .accessibilityIdentifier("watch.train.kind.\(kind)")
    }
}

/// A logged set just taken out, and the way back where a set's own Undo stands.
/// A touch anywhere else goes on to the next set, and so does a little while.
struct WatchRemovedScreen: View {
    let train: WatchTrain
    let removed: LiveWorkout.RemovedSet

    var body: some View {
        WatchTrainPage { scale in
            Text(WorkoutLogCopy.setRemoved)
                .font(IronroadStyle.gameFont(size: scale(22)))
                .foregroundStyle(WatchTrainColour.cream)
                .placed(scale, 4, 58, 200, 26)
            if let figures = WorkoutLogCopy.target(removed.set.set, kind: train.kind(removed.reference)) {
                IronroadStyle.numberText(figures, size: scale(22))
                    .foregroundStyle(WatchTrainColour.quiet)
                    .placed(scale, 4, 90, 200, 26)
            }
            Button(WorkoutLogCopy.undo) { train.putBack() }
                .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 100, height: 50, corner: 15, text: 22))
                .placed(scale, 54, 179, 100, 50)
                .accessibilityIdentifier("watch.train.put-back")
        }
        .contentShape(Rectangle())
        .onTapGesture { train.leaveRemoved() }
        .containerIdentifier("watch.train.removed")
    }
}

/// A hold going on: a green line round the edge, the seconds left, and two buttons.
struct WatchHoldScreen: View {
    let train: WatchTrain
    let hold: HoldClock

    var body: some View {
        WatchTrainPage { scale in
            TimelineView(.periodic(from: hold.tappedAt, by: 1)) { moment in
                let phase = hold.phase(at: train.time(moment.date))
                ZStack(alignment: .topLeading) {
                    WatchEdgeRing(share: fill(phase), colour: WatchTrainColour.done, scale: scale)
                    Text(name).font(IronroadStyle.gameFont(size: scale(name.count > 17 ? 16 : 20))).foregroundStyle(WatchTrainColour.cream)
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                        .placed(scale, 22, 32, 164, 40)
                    Text(figure(phase)).font(IronroadStyle.gameFont(size: scale(72)))
                        .foregroundStyle(isGettingReady(phase) ? WatchTrainColour.cream : WatchTrainColour.figure).outlined(scale(2))
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .placed(scale, 10, 74, 188, 66)
                    if isGettingReady(phase) {
                        Text(WorkoutLogCopy.getIntoPlace).font(IronroadStyle.gameFont(size: scale(18))).foregroundStyle(WatchTrainColour.quiet)
                            .placed(scale, 10, 142, 188, 24)
                    }
                }
            }
            Button(WorkoutLogCopy.stop) { train.stopHold() }
                .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 96, height: 46, corner: 15))
                .placed(scale, 18, 176, 96, 46)
                .accessibilityIdentifier("watch.train.hold.stop")
            Button("+\(HoldClock.longerBy) s") { train.holdLonger() }
                .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 68, height: 46, corner: 15, text: 18))
                .placed(scale, 122, 176, 68, 46)
                .accessibilityIdentifier("watch.train.hold.longer")
        }
        .containerIdentifier("watch.train.hold")
    }

    private var name: String {
        guard let page = train.presentation(), let block = page.workout.block(hold.row.block) else { return "" }
        return page.name(block)
    }

    private func isGettingReady(_ phase: HoldClock.Phase) -> Bool { if case .gettingReady = phase { true } else { false } }

    private func figure(_ phase: HoldClock.Phase) -> String {
        switch phase {
        case .gettingReady(let seconds): String(seconds)
        case .holding(_, let left, _): WorkoutLogCopy.clock(Double(left))
        case .done: WorkoutLogCopy.clock(0)
        }
    }

    private func fill(_ phase: HoldClock.Phase) -> Double {
        switch phase {
        case .gettingReady: 0
        case .holding(_, _, let fill): fill
        case .done: 1
        }
    }
}
