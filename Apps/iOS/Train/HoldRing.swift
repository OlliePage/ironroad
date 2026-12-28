import IronroadCore
import SwiftUI

/// The ring of a hold: dark before it, and green clockwise from the top as it
/// goes on, with a pale mark where last time ended. Its strokes are in the
/// proportions of the boards at any size.
struct HoldRing: View {
    let size: CGFloat
    let stroke: CGFloat
    let markWidth: CGFloat
    /// 0 to 1.
    var fill: Double = 0
    let mark: Double?
    var track = TrainPalette.wellEdge
    var ground = TrainPalette.well

    var body: some View {
        let inset = 2 + stroke / 2
        ZStack {
            Circle().fill(ground).stroke(track, lineWidth: stroke).padding(inset)
            Circle().trim(from: 0, to: fill)
                .stroke(TrainPalette.good, lineWidth: stroke)
                .rotationEffect(.degrees(-90))
                .padding(inset)
            if let mark {
                IronroadStyle.cream
                    .frame(width: markWidth, height: stroke * 1.86)
                    .offset(y: inset - size / 2)
                    .rotationEffect(.degrees(360 * mark))
            }
        }
        .frame(width: size, height: size)
    }
}

/// The sizes of a hold in the set's own panel, before it starts.
struct HoldPanelSizes {
    let ring: CGFloat, stroke: CGFloat, mark: CGFloat, target: CGFloat
    /// Before the ring, between it and the words, and after them.
    let gaps: (CGFloat, CGFloat, CGFloat)
    let facts: CGFloat, row: CGFloat, type: CGFloat, typeText: CGFloat, typePadding: CGFloat
    let rowGap: CGFloat, start: CGFloat, startText: CGFloat

    static let phone = HoldPanelSizes(ring: 136, stroke: 10, mark: 3, target: 44, gaps: (12, 14, 16), facts: 20, row: 44,
                                      type: 40, typeText: 20, typePadding: 14, rowGap: 16, start: 66, startText: 24)
    static let pad = HoldPanelSizes(ring: 174, stroke: 13, mark: 4, target: 58, gaps: (16, 24, 24), facts: 32, row: 52,
                                    type: 52, typeText: 26, typePadding: 20, rowGap: 26, start: 78, startText: 34)
    static let upright = HoldPanelSizes(ring: 156, stroke: 12, mark: 4, target: 50, gaps: (14, 16, 16), facts: 24, row: 48,
                                        type: 46, typeText: 22, typePadding: 14, rowGap: 22, start: 72, startText: 30)
    static let narrow = HoldPanelSizes(ring: 154, stroke: 12, mark: 4, target: 50, gaps: (14, 20, 20), facts: 28, row: 48,
                                       type: 46, typeText: 24, typePadding: 18, rowGap: 18, start: 70, startText: 30)
}

/// A hold in hand, before it starts: how long it is to be, how long it was last
/// time, and one big START. The seconds can be typed instead.
struct HoldPanel: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let page: LiveWorkoutPresentation
    let row: LiveWorkout.RowReference
    let sizes: SetTableSizes

    var body: some View {
        let last = page.last(row), hold = sizes.hold
        let target = page.workout.row(row).map { HoldClock.target($0, last: last) } ?? HoldClock.usualSeconds
        HStack(spacing: hold.gaps.1) {
            HoldRing(size: hold.ring, stroke: hold.stroke, markWidth: hold.mark,
                     mark: HoldClock.mark(last: last?.durationSeconds, targetSeconds: target))
                .overlay {
                    Text(WorkoutLogCopy.clock(Double(target)))
                        .font(IronroadStyle.gameFont(size: hold.target))
                        .foregroundStyle(IronroadStyle.figure)
                        .fixedSize()
                        .accessibilityIdentifier("train.hold.target")
                }
            VStack(spacing: hold.rowGap) {
                HStack(spacing: 8) {
                    if let last = last?.durationSeconds {
                        Text(WorkoutLogCopy.lastTotal(WorkoutLogCopy.clock(last)))
                            .font(IronroadStyle.gameFont(size: hold.facts))
                            .foregroundStyle(IronroadStyle.muted)
                            .fixedSize()
                    }
                    Spacer(minLength: 0)
                    Button { place.panel = .typedHold(row) } label: {
                        Text(WorkoutLogCopy.typeIt).fixedSize().padding(.horizontal, hold.typePadding)
                    }
                    .buttonStyle(TrainQuietButtonStyle(height: hold.type, text: hold.typeText))
                    .fixedSize()
                    .accessibilityIdentifier("train.hold.type")
                }
                .frame(height: hold.row)
                Button(WorkoutLogCopy.start) {
                    place.panel = nil
                    store.startHold()
                }
                .buttonStyle(TrainStartButtonStyle(height: hold.start, text: hold.startText))
                .accessibilityIdentifier("train.hold.start")
            }
            .offset(y: -1)
        }
        .frame(maxHeight: .infinity)
        .modifier(SetPanel(sizes: sizes, padding: EdgeInsets(top: 0, leading: hold.gaps.0, bottom: 0, trailing: hold.gaps.2)))
        .containerIdentifier("train.set")
    }
}

/// The sizes of a hold going on: the whole screen on iPhone, and the sets'
/// place on iPad.
struct HoldSizes {
    let name: CGFloat, nameLine: CGFloat, nameHeight: CGFloat, last: CGFloat
    let ring: CGFloat, stroke: CGFloat, mark: CGFloat
    let picture: CGFloat, pictureTop: CGFloat, dumbbell: CGFloat, dumbbellTop: CGFloat
    let time: CGFloat, timeTop: CGFloat, timeLine: CGFloat, shadow: CGFloat
    let icon: CGFloat, iconGap: CGFloat, xp: CGFloat, xpHeight: CGFloat, xpEdge: CGFloat, ready: CGFloat
    /// From the name to the ring, and from the ring to the XP.
    let gaps: (CGFloat, CGFloat)
    let button: CGFloat, buttonGap: CGFloat, stopText: CGFloat, longerText: CGFloat
    /// The light behind it: how far down its middle is, and how far it reaches.
    let light: (y: CGFloat, radius: CGFloat)

    static let phone = HoldSizes(
        name: 32, nameLine: 30, nameHeight: 142, last: 20, ring: 320, stroke: 16, mark: 5,
        picture: 192, pictureTop: 30, dumbbell: 132, dumbbellTop: 54, time: 72, timeTop: 220, timeLine: 58, shadow: 3,
        icon: 44, iconGap: 6, xp: 38, xpHeight: 48, xpEdge: 2, ready: 32, gaps: (20, 32),
        button: 60, buttonGap: 12, stopText: 22, longerText: 24, light: (0.45, 323))
    static let pad = HoldSizes(
        name: 44, nameLine: 42, nameHeight: 88, last: 26, ring: 420, stroke: 21, mark: 6,
        picture: 256, pictureTop: 34, dumbbell: 176, dumbbellTop: 68, time: 96, timeTop: 284, timeLine: 78, shadow: 4,
        icon: 60, iconGap: 9, xp: 52, xpHeight: 66, xpEdge: 3, ready: 44, gaps: (14, 22),
        button: 76, buttonGap: 16, stopText: 32, longerText: 34, light: (0.5, 263))

    /// From the top of the name to the foot of the XP.
    var height: CGFloat { nameHeight + gaps.0 + ring + gaps.1 + xpHeight }
}

/// A hold going on: the figure doing it inside the ring, the time LEFT at its
/// foot, and the XP so far. The ring is worked out from when the hold began, for
/// each picture the screen shows, so it moves evenly and is right after a lock.
struct HoldFace: View {
    let store: LiveWorkoutStore
    let page: LiveWorkoutPresentation
    let hold: HoldClock
    let sizes: HoldSizes
    @Environment(\.workoutInstant) private var still

    var body: some View {
        let block = page.workout.block(hold.row.block), last = page.last(hold.row)?.durationSeconds
        GeometryReader { proxy in
            VStack(spacing: 0) {
                name(block, last: last).frame(height: sizes.nameHeight, alignment: .bottom).padding(.bottom, sizes.gaps.0)
                ring(block, last: last)
                // The seconds and the XP change together, and only with a second.
                eachSecond { now in under(hold.phase(at: now), block) }.frame(height: sizes.xpHeight).padding(.top, sizes.gaps.1)
            }
            .frame(width: proxy.size.width)
            // A window lower than the boards' has the same, smaller.
            .scaleEffect(min(1, proxy.size.height / sizes.height, proxy.size.width / sizes.ring), anchor: .top)
        }
    }

    private func eachSecond<Content: View>(@ViewBuilder _ content: @escaping (Date) -> Content) -> some View {
        TimelineView(.periodic(from: hold.tappedAt, by: 1)) { timeline in content(still ?? max(timeline.date, .now)) }
    }

    private func name(_ block: LiveWorkout.Block?, last: Double?) -> some View {
        VStack(spacing: 4) {
            if let block {
                BalancedLines {
                    IronroadStyle.wordsText(page.name(block), size: sizes.name)
                        .foregroundStyle(IronroadStyle.cream)
                        .closeLines(sizes.nameLine, size: sizes.name)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("train.hold.name")
                }
            }
            if let last {
                Text(WorkoutLogCopy.lastTotal(WorkoutLogCopy.clock(last)))
                    .font(IronroadStyle.gameFont(size: sizes.last))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 16)
    }

    private func ring(_ block: LiveWorkout.Block?, last: Double?) -> some View {
        let hasPicture = ExercisePicture.assetName(templateID: block?.templateID) != nil
        let picture = hasPicture ? sizes.picture : sizes.dumbbell
        return TimelineView(.animation(paused: still != nil)) { timeline in
            HoldRing(size: sizes.ring, stroke: sizes.stroke, markWidth: sizes.mark, fill: fill(at: still ?? timeline.date),
                     mark: HoldClock.mark(last: last, targetSeconds: hold.targetSeconds),
                     track: TrainPalette.holdTrack, ground: TrainPalette.holdGround)
        }
        .overlay(alignment: .top) {
            TrainExerciseArt(templateID: block?.templateID)
                .frame(width: picture, height: picture)
                .padding(.top, hasPicture ? sizes.pictureTop : sizes.dumbbellTop)
        }
        .overlay(alignment: .top) {
            eachSecond { now in
                Text(words(hold.phase(at: now)))
                    .font(IronroadStyle.gameFont(size: sizes.time))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: sizes.shadow, y: sizes.shadow)
                    .fixedSize()
                    .accessibilityIdentifier("train.hold.left")
            }
            .frame(height: sizes.timeLine)
            .padding(.top, sizes.timeTop)
        }
    }

    private func fill(at now: Date) -> Double {
        switch hold.phase(at: now) {
        case .gettingReady: 0
        case .holding(_, _, let fill): fill
        case .done: 1
        }
    }

    private func words(_ phase: HoldClock.Phase) -> String {
        switch phase {
        case .gettingReady(let seconds): String(seconds)
        case .holding(_, let left, _): WorkoutLogCopy.clock(Double(left))
        case .done: WorkoutLogCopy.clock(0)
        }
    }

    @ViewBuilder
    private func under(_ phase: HoldClock.Phase, _ block: LiveWorkout.Block?) -> some View {
        switch phase {
        case .gettingReady:
            Text(WorkoutLogCopy.getIntoPlace)
                .font(IronroadStyle.gameFont(size: sizes.ready))
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize()
        case .holding(let elapsed, _, _): paid(elapsed, block)
        case .done: paid(hold.targetSeconds, block)
        }
    }

    /// Nothing until there is a figure, and nothing at all for a first time.
    @ViewBuilder
    private func paid(_ seconds: Int, _ block: LiveWorkout.Block?) -> some View {
        if let xp = store.holdXP(seconds: seconds) {
            HStack(spacing: sizes.iconGap) {
                if let skill = block.flatMap(page.figures)?.mainSkill {
                    SkillIcon(skill: skill).frame(width: sizes.icon, height: sizes.icon)
                }
                IronroadStyle.numberText(XPFormat.signed(xp), size: sizes.xp)
                    .font(IronroadStyle.gameFont(size: sizes.xp))
                    .foregroundStyle(IronroadStyle.figure)
                    .fixedSize()
                    .darkEdge(sizes.xpEdge)
                    .accessibilityIdentifier("train.hold.xp")
            }
        }
    }
}

/// Stop, and HOLD LONGER once it counts.
struct HoldButtons: View {
    let store: LiveWorkoutStore
    let hold: HoldClock
    let sizes: HoldSizes
    @Environment(\.workoutInstant) private var still

    var body: some View {
        // By the second, as the words are: at the one moment it begins to count, `.explicit` did not wake it.
        TimelineView(.periodic(from: hold.tappedAt, by: 1)) { timeline in
            let isCounting = (still ?? max(timeline.date, .now)) >= hold.startedAt
            HStack(spacing: sizes.buttonGap) {
                Button(WorkoutLogCopy.stop) { store.stopHold() }
                    .buttonStyle(TrainQuietButtonStyle(height: sizes.button, text: sizes.stopText))
                    .accessibilityIdentifier("train.hold.stop")
                if isCounting {
                    Button(WorkoutLogCopy.holdLonger) { store.holdLonger() }
                        .buttonStyle(TrainStartButtonStyle(height: sizes.button, text: sizes.longerText))
                        .accessibilityIdentifier("train.hold.longer")
                }
            }
        }
        // They may come up under the finger that pressed START.
        .modifier(TapsOnceStill())
    }
}

/// iPhone, and an iPad's window as narrow: a hold has the whole screen.
struct HoldScreen: View {
    let store: LiveWorkoutStore
    let page: LiveWorkoutPresentation
    let hold: HoldClock
    let insets: EdgeInsets

    var body: some View {
        let sizes = HoldSizes.phone
        VStack(spacing: 0) {
            HoldFace(store: store, page: page, hold: hold, sizes: sizes)
                .padding(.top, insets.top + 8)
                .padding(.bottom, 24)
            HoldButtons(store: store, hold: hold, sizes: sizes)
                .padding(.horizontal, 16)
                .padding(.bottom, insets.bottom + 30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            HoldLight(sizes: sizes, edge: TrainPalette.holdEdge)
        }
        .contentShape(Rectangle())
        .containerIdentifier("train.hold")
    }
}

/// The green light a hold stands in.
struct HoldLight: View {
    let sizes: HoldSizes
    let edge: Color

    var body: some View {
        RadialGradient(colors: [TrainPalette.holdLight, edge], center: UnitPoint(x: 0.5, y: sizes.light.y), startRadius: 0,
                       endRadius: sizes.light.radius)
    }
}

/// Words of more than one line, parted so that the lines are about as long.
private struct BalancedLines: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let words = subviews.first else { return .zero }
        let whole = words.sizeThatFits(proposal)
        guard var most = proposal.width, most.isFinite, words.sizeThatFits(.unspecified).width > most else { return whole }
        var least = most / 2
        while most - least > 1 {
            let middle = (most + least) / 2
            if words.sizeThatFits(.init(width: middle, height: nil)).height > whole.height { least = middle } else { most = middle }
        }
        return CGSize(width: most, height: whole.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size))
    }
}

extension TrainPalette {
    static let holdTrack = Color(hex: 0x25301F)
    static let holdGround = Color(hex: 0x0F140E)
    static let holdLight = Color(hex: 0x2C3A2A)
    static let holdEdge = Color(hex: 0x141109)
}

private extension TrainExerciseFigures {
    /// The one it trains most.
    var mainSkill: Skill? { shares.max { $0.share < $1.share }.flatMap { Skill(rawValue: $0.skill) } }
}
