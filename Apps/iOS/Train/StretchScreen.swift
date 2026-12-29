import IronroadCore
import SwiftUI

/// A guided stretch on its way: the figure doing it inside a ring that fills,
/// the time left, what this hold has paid and what follows. Each hold begins by
/// itself. It has the whole window, as a run does.
struct StretchScreen: View {
    let read: (Date) -> RunReading
    let isPad: Bool
    let actions: RunActions
    @Environment(\.workoutInstant) private var still

    /// The list, the ring and the level beside each other. An iPad that stands upright has the iPhone's page.
    private static let widest: CGFloat = 1_100

    var body: some View {
        GeometryReader { proxy in
            let isWide = isPad && proxy.size.width >= Self.widest
            eachSecond { page in
                if isWide { wide(page) } else { column(page) }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background {
                RadialGradient(colors: [TrainPalette.holdLight, TrainPalette.holdEdge], center: UnitPoint(x: isWide ? 0.54 : 0.5, y: isWide ? 0.46 : 0.4),
                               startRadius: 0, endRadius: isWide ? 420 : 323)
                    .ignoresSafeArea()
            }
        }
        .containerIdentifier("train.stretch")
    }

    /// On the second of the hold in hand, or of the pause.
    @ViewBuilder
    private func eachSecond<Content: View>(@ViewBuilder _ content: @escaping (StretchNumbers) -> Content) -> some View {
        if let still {
            if let page = StretchNumbers(read(still)) { content(page) }
        } else {
            TimelineView(.periodic(from: beat(read(.now)), by: 1)) { timeline in
                // The tick itself can come a hair before its second.
                if let page = StretchNumbers(read(max(timeline.date, .now).addingTimeInterval(0.02))) { content(page) }
            }
        }
    }

    /// Some moment already past from which every second of the hold is a whole one.
    private func beat(_ reading: RunReading) -> Date {
        let clock = reading.body.clock
        if let pausedAt = clock.pausedAt { return pausedAt }
        let session = reading.body.stretches?.settled(at: clock.activeSeconds(at: reading.now))
        return clock.countsFrom.addingTimeInterval((session?.countsFrom ?? 0) - 60)
    }

    // MARK: - Two ways to stand

    private func column(_ page: StretchNumbers) -> some View {
        let sizes = StretchSizes.phone
        return VStack(spacing: 0) {
            bar(page, sizes).padding(.leading, 28).padding(.trailing, page.isPaused ? 28 : 16)
            Fitted(height: sizes.height, width: sizes.ring) { scale in
                VStack(spacing: 0) {
                    name(page, sizes)
                    ring(page, sizes)
                    under(page, sizes).padding(.top, 18)
                    level(page, sizes).frame(width: 200, height: sizes.face.levelHeight).padding(.top, 20)
                    HoldNext(next: page.next, sizes: sizes.face).padding(.horizontal, 16 / scale).padding(.top, 24)
                }
            }
            buttons(page, sizes)
                .padding(.horizontal, 16)
                .padding(.top, 24)
                .padding(.bottom, isPad ? 20 : 4)
        }
        // Upright on an iPad it stands in the middle.
        .frame(maxWidth: isPad ? 460 : .infinity, maxHeight: isPad ? 820 : .infinity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func wide(_ page: StretchNumbers) -> some View {
        let sizes = StretchSizes.pad
        return VStack(spacing: 12) {
            bar(page, sizes)
            HStack(alignment: .top, spacing: 40) {
                VStack(spacing: StretchRowSizes.aside.between) {
                    ForEach(page.rows) { StretchRowCard(row: $0, sizes: .aside, isLit: $0.standing == .inHand) }
                }
                .frame(width: 360)
                .padding(.top, 8)
                Fitted(height: sizes.height, width: 620) { _ in
                    VStack(spacing: 0) {
                        HStack(alignment: .top, spacing: 30) {
                            VStack(spacing: 0) {
                                name(page, sizes)
                                ring(page, sizes)
                            }
                            .frame(width: sizes.ring)
                            VStack(spacing: 18) {
                                under(page, sizes)
                                level(page, sizes).frame(height: sizes.face.levelHeight).frame(maxWidth: 274)
                            }
                            .frame(maxWidth: .infinity)
                            // In the middle of the ring's height.
                            .padding(.top, sizes.nameHeight + (sizes.ring - sizes.face.xpHeight - 18 - sizes.face.levelHeight) / 2)
                        }
                        HoldNext(next: page.next, sizes: sizes.face).padding(.top, 20)
                        buttons(page, sizes).padding(.top, 24)
                    }
                }
            }
        }
        .padding(.top, 14)
        .padding(.horizontal, 40)
        .padding(.bottom, 12)
    }

    // MARK: - What is on them

    private func bar(_ page: StretchNumbers, _ sizes: StretchSizes) -> some View {
        HStack(spacing: 16) {
            Text(StretchCopy.gold).font(IronroadStyle.gameFont(size: sizes.title)).foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .fixedSize()
                .accessibilityIdentifier("train.stretch.title")
            Spacer(minLength: 0)
            Text(page.place).font(IronroadStyle.gameFont(size: sizes.place)).foregroundStyle(IronroadStyle.muted)
                .lineLimit(1)
                .fixedSize()
                .accessibilityIdentifier("train.stretch.place")
            if !page.isPaused {
                Button(RunCopy.pause, action: actions.pause)
                    .buttonStyle(TrainQuietButtonStyle(height: sizes.pause.height, text: sizes.pauseText))
                    .frame(width: sizes.pause.width)
                    .accessibilityIdentifier("train.run.pause")
            }
        }
        .frame(height: sizes.pause.height)
    }

    private func name(_ page: StretchNumbers, _ sizes: StretchSizes) -> some View {
        VStack(spacing: 6) {
            Text(page.hold.stretch.name).font(IronroadStyle.gameFont(size: sizes.name)).foregroundStyle(IronroadStyle.cream)
                .accessibilityIdentifier("train.hold.name")
            if let side = page.side {
                Text(side).font(IronroadStyle.gameFont(size: sizes.side)).foregroundStyle(IronroadStyle.muted)
                    .accessibilityIdentifier("train.stretch.side")
            }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.top, sizes.nameTop)
        .frame(height: sizes.nameHeight, alignment: .top)
    }

    private func ring(_ page: StretchNumbers, _ sizes: StretchSizes) -> some View {
        TimelineView(.animation(paused: still != nil || page.isPaused)) { timeline in
            let now = still ?? max(timeline.date, .now)
            HoldRing(size: sizes.ring, stroke: sizes.stroke, markWidth: 0, fill: StretchNumbers.fill(read(now).body, at: now), mark: nil,
                     track: TrainPalette.holdTrack, ground: TrainPalette.holdGround)
        }
        .overlay(alignment: .top) {
            TrainExerciseArt(templateID: page.hold.stretch.pictureTemplateID)
                .frame(width: sizes.picture, height: sizes.picture)
                .scaleEffect(x: page.hold.isTurnedAbout ? -1 : 1)
                .padding(.top, sizes.pictureTop)
        }
        .overlay(alignment: .top) {
            Text(page.timeLeft)
                .font(IronroadStyle.gameFont(size: sizes.time))
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: sizes.face.shadow, y: sizes.face.shadow)
                .fixedSize()
                .accessibilityIdentifier("train.hold.left")
                .frame(height: sizes.timeLine)
                .padding(.top, sizes.timeTop)
        }
    }

    private func under(_ page: StretchNumbers, _ sizes: StretchSizes) -> some View {
        Group {
            switch page.under {
            case .paused(let words): line(words, IronroadStyle.figure, sizes)
            case .getIntoPlace: justPaid(sizes)
            case .earned(let xp):
                if let xp {
                    HStack(spacing: sizes.face.iconGap) {
                        SkillIcon(skill: .flexibility).frame(width: sizes.face.icon, height: sizes.face.icon)
                        figure(xp, sizes).accessibilityIdentifier("train.hold.xp")
                    }
                }
            }
        }
        .frame(height: sizes.face.xpHeight)
    }

    /// The hold before this one says what it paid, and then it is time to get into place.
    private func justPaid(_ sizes: StretchSizes) -> some View {
        TimelineView(.animation(paused: still != nil)) { timeline in
            let now = still ?? max(timeline.date, .now)
            if let paid = StretchNumbers.justPaid(read(now).body, at: now) {
                let motion = StretchMotion.paid(paid.since)
                figure(paid.words, sizes).scaleEffect(motion.scale).opacity(motion.opacity)
            } else {
                line(WorkoutLogCopy.getIntoPlace, IronroadStyle.cream, sizes)
            }
        }
    }

    private func figure(_ words: String, _ sizes: StretchSizes) -> some View {
        IronroadStyle.numberText(words, size: sizes.face.xp)
            .font(IronroadStyle.gameFont(size: sizes.face.xp))
            .foregroundStyle(IronroadStyle.figure)
            .fixedSize()
            .darkEdge(sizes.face.xpEdge)
    }

    private func line(_ words: String, _ colour: Color, _ sizes: StretchSizes) -> some View {
        IronroadStyle.wordsText(words, size: sizes.line).font(IronroadStyle.gameFont(size: sizes.line)).foregroundStyle(colour)
            .lineLimit(1)
            .fixedSize()
            .accessibilityIdentifier("train.stretch.line")
    }

    @ViewBuilder
    private func level(_ page: StretchNumbers, _ sizes: StretchSizes) -> some View {
        if let level = page.level { HoldLevelCard(level: level, sizes: sizes.face) } else { Color.clear }
    }

    @ViewBuilder
    private func buttons(_ page: StretchNumbers, _ sizes: StretchSizes) -> some View {
        let face = sizes.face
        if page.isPaused {
            RunButtons(isPaused: true, height: face.button, text: face.longerText, gap: face.buttonGap, actions: actions)
        } else {
            HStack(spacing: face.buttonGap) {
                Button(RunCopy.skip, action: actions.skipHold)
                    .buttonStyle(TrainQuietButtonStyle(height: face.button, text: face.stopText))
                    .accessibilityIdentifier("train.stretch.skip")
                if page.isCounting {
                    Button(WorkoutLogCopy.holdLonger, action: actions.holdLonger)
                        .buttonStyle(TrainStartButtonStyle(height: face.button, text: face.longerText))
                        .accessibilityIdentifier("train.hold.longer")
                }
            }
            // They come up under the finger that pressed START or RESUME.
            .modifier(TapsOnceStill())
        }
    }
}

/// The sizes of the boards `StretchHold` and `PadStretch`. The level, the XP, what comes next and the buttons are a plank's.
private struct StretchSizes {
    let face: HoldSizes
    let title: CGFloat, place: CGFloat, pause: CGSize, pauseText: CGFloat
    let name: CGFloat, side: CGFloat, nameTop: CGFloat, nameHeight: CGFloat
    let ring: CGFloat, stroke: CGFloat, picture: CGFloat, pictureTop: CGFloat
    let time: CGFloat, timeTop: CGFloat, timeLine: CGFloat, line: CGFloat
    /// From the top of the name to the foot of what stands under it.
    let height: CGFloat

    /// The picture's room is a hair under the eight of the screen's pixels that each of its own comes to.
    static let phone = StretchSizes(
        face: .phone, title: 26, place: 20, pause: CGSize(width: 82, height: 40), pauseText: 19, name: 32, side: 20, nameTop: 14, nameHeight: 86,
        ring: 280, stroke: 14, picture: 170, pictureTop: 24, time: 62, timeTop: 204, timeLine: 52, line: 32, height: 620)
    static let pad = StretchSizes(
        face: .pad, title: 36, place: 28, pause: CGSize(width: 96, height: 52), pauseText: 24, name: 44, side: 26, nameTop: 0, nameHeight: 78,
        ring: 410, stroke: 21, picture: 256, pictureTop: 32, time: 96, timeTop: 284, timeLine: 81, line: 44, height: 688)
}

/// In a window lower than the boards' the same, smaller, and as wide as its room.
private struct Fitted<Content: View>: View {
    let height: CGFloat, width: CGFloat
    @ViewBuilder let content: (_ scale: CGFloat) -> Content

    var body: some View {
        GeometryReader { proxy in
            let scale = max(0.1, min(1, proxy.size.height / height, proxy.size.width / width))
            content(scale)
                .frame(width: proxy.size.width / scale)
                .scaleEffect(scale, anchor: .topLeading)
        }
    }
}

/// The finish of a stretch has no road. In its place is the figure, in the light of its ring.
struct StretchFigure: View {
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size, room = (min(size.width, size.height) * 0.6).rounded()
            ZStack(alignment: .topLeading) {
                RadialGradient(colors: [TrainPalette.holdLight, TrainPalette.holdEdge], center: UnitPoint(x: 0.5, y: 0.55), startRadius: 0,
                               endRadius: size.width * 0.62)
                TrainExerciseArt(templateID: Stretch.hamstring.pictureTemplateID)
                    .frame(width: room, height: room)
                    // On a whole point, or its pixels would not be the screen's.
                    .offset(x: ((size.width - room) / 2).rounded(), y: (size.height * 0.58 - room / 2).rounded())
            }
        }
        .accessibilityIdentifier("train.run.picture")
    }
}
