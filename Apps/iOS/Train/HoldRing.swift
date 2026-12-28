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
    /// The level: with no width of its own it stands beside the ring with the XP, in what the ring leaves.
    let levelWidth: CGFloat?, levelHeight: CGFloat, levelIcon: CGFloat, level: CGFloat, toGo: CGFloat, bar: CGFloat
    let nextHeight: CGFloat, nextPadding: CGFloat, then: CGFloat, next: CGFloat, detail: CGFloat
    /// From the name to the ring, from the ring to the XP, from that to the level, and down to what comes next.
    let gaps: (CGFloat, CGFloat, CGFloat, CGFloat)
    let button: CGFloat, buttonGap: CGFloat, stopText: CGFloat, longerText: CGFloat
    /// The light behind the ring: where its middle is, and how far it reaches.
    let light: (x: CGFloat, y: CGFloat, radius: CGFloat)

    static let phone = HoldSizes(
        name: 32, nameLine: 30, nameHeight: 92, last: 20, ring: 320, stroke: 16, mark: 5,
        picture: 192, pictureTop: 30, dumbbell: 132, dumbbellTop: 54, time: 72, timeTop: 220, timeLine: 58, shadow: 3,
        icon: 44, iconGap: 6, xp: 38, xpHeight: 48, xpEdge: 2, ready: 32,
        levelWidth: 200, levelHeight: 72, levelIcon: 38, level: 26, toGo: 17, bar: 5,
        nextHeight: 72, nextPadding: 14, then: 17, next: 26, detail: 20, gaps: (12, 12, 12, 16),
        button: 60, buttonGap: 12, stopText: 22, longerText: 24, light: (0.5, 0.45, 323))
    static let pad = HoldSizes(
        name: 44, nameLine: 42, nameHeight: 88, last: 26, ring: 410, stroke: 21, mark: 6,
        picture: 256, pictureTop: 32, dumbbell: 176, dumbbellTop: 64, time: 96, timeTop: 278, timeLine: 78, shadow: 4,
        icon: 60, iconGap: 9, xp: 52, xpHeight: 66, xpEdge: 3, ready: 44,
        levelWidth: nil, levelHeight: 108, levelIcon: 60, level: 42, toGo: 26, bar: 8,
        nextHeight: 80, nextPadding: 22, then: 26, next: 36, detail: 28, gaps: (6, 20, 18, 14),
        button: 76, buttonGap: 16, stopText: 32, longerText: 34, light: (0.3, 0.48, 354))

    var isWide: Bool { levelWidth == nil }

    /// From the top of the name to the foot of what comes next.
    var height: CGFloat {
        nameHeight + gaps.0 + ring + (isWide ? 0 : gaps.1 + xpHeight + gaps.2 + levelHeight) + gaps.3 + nextHeight
    }
    /// The least it can stand in: beside a ring there must be room for "Get into place".
    var width: CGFloat { isWide ? ring + gaps.1 + 240 : ring }
}

/// A hold going on: the figure doing it inside the ring, the time LEFT at its
/// foot, the XP so far, the level it counts down to and what comes next. The ring is worked out from when the hold began, for
/// each picture the screen shows, so it moves evenly and is right after a lock.
struct HoldFace: View {
    let store: LiveWorkoutStore
    let page: LiveWorkoutPresentation
    let hold: HoldClock
    let sizes: HoldSizes
    /// Kept clear at each side of what comes next.
    var margin: CGFloat = 0
    @Environment(\.workoutInstant) private var still

    var body: some View {
        let block = page.workout.block(hold.row.block), last = page.last(hold.row)?.durationSeconds
        GeometryReader { proxy in
            // A window lower than the boards' has the same, smaller, and as wide as its buttons.
            let scale = max(0.1, min(1, proxy.size.height / sizes.height, proxy.size.width / sizes.width))
            VStack(spacing: 0) {
                name(block, last: last).frame(height: sizes.nameHeight, alignment: .bottom).padding(.bottom, sizes.gaps.0)
                if sizes.isWide {
                    HStack(spacing: sizes.gaps.1) {
                        ring(block, last: last)
                        VStack(spacing: sizes.gaps.2) { earned(block) }.frame(maxWidth: .infinity)
                    }
                } else {
                    ring(block, last: last).padding(.bottom, sizes.gaps.1)
                    VStack(spacing: sizes.gaps.2) { earned(block) }
                }
                HoldNext(next: page.afterHold, sizes: sizes).padding(.horizontal, margin / scale).padding(.top, sizes.gaps.3)
            }
            .frame(width: proxy.size.width / scale)
            .scaleEffect(scale, anchor: .topLeading)
        }
    }

    /// The seconds, the XP and the level change together, and only with a second.
    @ViewBuilder
    private func earned(_ block: LiveWorkout.Block?) -> some View {
        eachSecond { now in under(hold.phase(at: now), block) }.frame(height: sizes.xpHeight)
        eachSecond { now in
            if let level = store.holdLevel(seconds: held(hold.phase(at: now))) { HoldLevelCard(level: level, sizes: sizes) }
        }
        .frame(height: sizes.levelHeight)
        .frame(maxWidth: sizes.levelWidth)
    }

    private func held(_ phase: HoldClock.Phase) -> Int {
        switch phase {
        case .gettingReady: 0
        case .holding(let elapsed, _, _): elapsed
        case .done: hold.targetSeconds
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

/// The level the hold works towards, counted down as it is held. The level
/// itself does not move before Save.
private struct HoldLevelCard: View {
    let level: LiveWorkoutPresentation.HoldLevel
    let sizes: HoldSizes

    var body: some View {
        let cut = sizes.levelHeight * 0.1
        HStack(spacing: sizes.levelIcon * 0.2) {
            SkillIcon(skill: level.skill).frame(width: sizes.levelIcon, height: sizes.levelIcon)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(level.level))
                    .font(IronroadStyle.gameFont(size: sizes.level))
                    .foregroundStyle(IronroadStyle.figure)
                    .fixedSize()
                    .accessibilityIdentifier("train.hold.level")
                IronroadStyle.numberText(level.xpToGo, size: sizes.toGo)
                    .font(IronroadStyle.gameFont(size: sizes.toGo))
                    .foregroundStyle(TrainPalette.onStone)
                    .fixedSize()
                    .accessibilityIdentifier("train.hold.to-go")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, sizes.levelIcon * 0.3)
        .padding(.bottom, sizes.bar + 3)
        .frame(maxHeight: .infinity)
        .skillTileSurface(seed: level.skill.designSeed &+ 5_100, cornerCut: cut)
        .overlay(alignment: .bottom) {
            GeometryReader { proxy in
                TrainPalette.barTrack
                IronroadStyle.phoneProgress.frame(width: proxy.size.width * level.progress)
            }
            .frame(height: sizes.bar)
            .padding(.horizontal, cut)
            .padding(.bottom, 4)
        }
    }
}

/// What the player does after it, so that nobody has to look for it from the floor.
private struct HoldNext: View {
    let next: (title: String, detail: String?)?
    let sizes: HoldSizes

    var body: some View {
        if let next {
            // A long name takes a second line, and only then smaller letters.
            ViewThatFits(in: .vertical) {
                row(next, title: sizes.next)
                row(next, title: sizes.next * 0.77)
                row(next, title: sizes.next * 0.62)
            }
            .padding(.horizontal, sizes.nextPadding)
            .frame(maxWidth: .infinity)
            .frame(height: sizes.nextHeight)
            .background {
                let shape = RoundedRectangle(cornerRadius: 8)
                shape.fill(TrainPalette.card.opacity(0.93)).overlay { shape.strokeBorder(TrainPalette.edge) }
            }
            .containerIdentifier("train.hold.next")
        }
    }

    private func row(_ next: (title: String, detail: String?), title: CGFloat) -> some View {
        HStack(spacing: sizes.nextPadding * 0.85) {
            Text(WorkoutLogCopy.then)
                .font(IronroadStyle.gameFont(size: sizes.then))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize()
            IronroadStyle.wordsText(next.title, size: title)
                .foregroundStyle(IronroadStyle.cream)
                .closeLines(title * 0.94, size: title)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let detail = next.detail {
                IronroadStyle.wordsText(detail, size: sizes.detail)
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize()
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
            HoldFace(store: store, page: page, hold: hold, sizes: sizes, margin: 16)
                .padding(.top, insets.top + 4)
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
        RadialGradient(colors: [TrainPalette.holdLight, edge], center: UnitPoint(x: sizes.light.x, y: sizes.light.y), startRadius: 0,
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
    /// Words, and the empty part of a bar, on a tile of stone.
    static let onStone = Color(hex: 0xD8CFB4)
    static let barTrack = Color(hex: 0x1D1D1B)
}
