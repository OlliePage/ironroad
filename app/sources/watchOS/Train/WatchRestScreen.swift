import IronroadCore
import SwiftUI

/// What the set just earned, and which muscles it went to, or what it cost them. It leaves by itself.
struct WatchStrikeScreen: View {
    let strike: WatchTrain.Strike

    var body: some View {
        WatchTrainPage { scale in
            if strike.xp > 0 { WatchTrainGlow(scale: scale) }
            plate(scale)
            shares(scale)
        }
        .containerIdentifier("watch.train.strike")
    }

    /// Every muscle that had some, so that they add up: three at the board's size, and more of them smaller.
    private func shares(_ scale: WatchBoardScale) -> some View {
        let count = CGFloat(strike.shares.count), gap: CGFloat = count > 4 ? 5 : count > 3 ? 8 : 12
        let side = min(48, (188 - gap * (count - 1)) / max(1, count))
        return HStack(alignment: .top, spacing: scale(gap)) {
            ForEach(strike.shares, id: \.skill) { share in
                VStack(spacing: scale(5)) {
                    WatchTrainFrame(scale: scale, side: side, inside: side * 40 / 48) { SkillIcon(skill: share.skill) }
                    IronroadStyle.numberText(XPFormat.whole(share.xp), size: scale(max(12, side * 19 / 48)))
                        .foregroundStyle(colour)
                        .fixedSize()
                        .frame(width: scale(side))
                }
            }
        }
        .placed(scale, 10, 146, 188, 76, alignment: .top)
    }

    private var colour: Color { strike.xp < 0 ? WatchTrainColour.amber : WatchTrainColour.figure }

    private func plate(_ scale: WatchBoardScale) -> some View {
        let shape = RoundedRectangle(cornerRadius: scale(16))
        return HStack(alignment: .firstTextBaseline, spacing: scale(6)) {
            IronroadStyle.numberText(XPFormat.signed(strike.xp), size: scale(48))
            Text(WorkoutLogCopy.xp).font(IronroadStyle.gameFont(size: scale(28)))
        }
        .foregroundStyle(colour)
        .shadow(color: WatchTrainColour.shade, radius: 0, x: scale(3), y: scale(3))
        .lineLimit(1).minimumScaleFactor(0.6)
        .padding(.horizontal, scale(6))
        .frame(width: scale(176), height: scale(72))
        .background(shape.fill(LinearGradient(colors: [Color(hex: 0x54401F), Color(hex: 0x33260F)], startPoint: .top, endPoint: .bottom)))
        .overlay { shape.strokeBorder(WatchTrainColour.gold, lineWidth: 2) }
        .placed(scale, 16, 52, 176, 72)
    }
}

/// The warm light on the stone behind what was just won.
struct WatchTrainGlow: View {
    let scale: WatchBoardScale
    var colour = Color(hex: 0xC8853A)

    var body: some View {
        RadialGradient(stops: [.init(color: colour.opacity(0.53), location: 0), .init(color: colour.opacity(0.13), location: 0.38),
                               .init(color: .clear, location: 0.62)],
                       center: .init(x: 0.5, y: 0.38), startRadius: 0, endRadius: scale(186))
    }
}

/// The road at rest, from night to day, with nothing on it to press. A touch
/// anywhere opens the next set and ends the rest. A swipe up only looks at the
/// sets, and the rest runs on.
struct WatchRestScreen: View {
    let train: WatchTrain
    let rest: LiveWorkout.Rest
    @Environment(\.isLuminanceReduced) private var isWristDown

    var body: some View {
        WatchTrainPage(hasStone: false) { scale in
            let start = rest.endsAt.addingTimeInterval(-3_600)
            if let workout = train.workout, let row = train.shown, row == workout.current,
               let lift = workout.rookRestLift {
                TimelineView(.periodic(from: start, by: 1)) { moment in
                    let now = train.time(moment.date)
                    let light = RestRoad.light(rest, now: now)
                    // The score belongs to the set just completed. Keep the next
                    // set on screen after the opening update, even after a resume.
                    let showMargin = now < rest.startedAt.addingTimeInterval(12) && now < rest.endsAt.addingTimeInterval(-12)
                    ZStack(alignment: .topLeading) {
                        if let rival = workout.rivalBody {
                            RookRestScene(rival: rival, light: light, above: scale(76),
                                          below: scale.size.height - scale(192))
                                .frame(width: scale.size.width, height: scale.size.height)
                        } else {
                            WatchRestRoad(light: light, scale: scale)
                        }
                        LinearGradient(stops: [
                            .init(color: .black.opacity(0.76), location: 0),
                            .init(color: .clear, location: 0.43),
                            .init(color: .clear, location: 0.72),
                            .init(color: .black.opacity(0.6), location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                        benchClock(now, scale)
                        comparison(lift, score: showMargin ? train.store.rookScore : nil, scale)
                    }
                }
            } else {
                TimelineView(.periodic(from: start, by: 1)) { moment in
                    road(train.time(moment.date), scale)
                }
                // Clear of the line round the edge.
                WatchRunDots(isLower: false, x: 191, scale: scale)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { train.leaveRest() }
        // Not the crown: its turn would run on into the drums of the set.
        .gesture(DragGesture(minimumDistance: 20).onEnded { drag in
            guard drag.translation.height < 0, abs(drag.translation.height) > abs(drag.translation.width) else { return }
            train.lookAtSet()
        })
        .containerIdentifier("watch.train.rest")
    }

    private func road(_ now: Date, _ scale: WatchBoardScale) -> some View {
        let light = RestRoad.light(rest, now: now), left = max(0, rest.endsAt.timeIntervalSince(now).rounded(.up))
        return ZStack(alignment: .topLeading) {
            WatchRestRoad(light: light, scale: scale)
            LinearGradient(stops: [.init(color: WatchTrainColour.shade.opacity(0.6), location: 0), .init(color: .clear, location: 0.34)],
                           startPoint: .top, endPoint: .bottom)
            WatchEdgeRing(share: 1 - light, colour: WatchTrainColour.amber, scale: scale)
            heart(now, scale)
            Text(left > 0 ? Self.clock(left, isWristDown: isWristDown) : WorkoutLogCopy.ready)
                .font(IronroadStyle.gameFont(size: scale(left > 0 ? 80 : 62)))
                .foregroundStyle(WatchTrainColour.figure).outlined(scale(2))
                .lineLimit(1).minimumScaleFactor(0.6)
                // Its line is taller than its place, which would make the figures smaller. They stand in the middle of it.
                .fixedSize(horizontal: false, vertical: true)
                .placed(scale, 6, 38, 196, 70)
            if let next { nextSet(next, scale) }
        }
    }

    /// The clock sits below the pulse and to the left of the spotter.
    private func benchClock(_ now: Date, _ scale: WatchBoardScale) -> some View {
        let left = max(0, rest.endsAt.timeIntervalSince(now).rounded(.up))
        return ZStack(alignment: .topLeading) {
            heart(now, scale)
            Text(left > 0 ? Self.clock(left, isWristDown: isWristDown) : WorkoutLogCopy.ready)
                .font(IronroadStyle.gameFont(size: scale(51)))
                .foregroundStyle(WatchTrainColour.figure).outlined(scale(1.8))
                .lineLimit(1).minimumScaleFactor(0.65)
                .fixedSize(horizontal: false, vertical: true)
                .placed(scale, 22, 29, 122, 45)
        }
    }

    /// Keep the margin inside the same capsule, leaving the bench in view.
    private func comparison(_ lift: RookLift, score: RookScore?, _ scale: WatchBoardScale) -> some View {
        let height: CGFloat = 40
        return HStack(spacing: scale(6)) {
            RookPortrait(size: scale(32))
            Text(train.workout?.rookName ?? RowRivalInstant.name).lineLimit(1).minimumScaleFactor(0.7)
                .font(IronroadStyle.gameFont(size: scale(19)))
                .foregroundStyle(Color(hex: 0xEEC1FA))
                .frame(width: scale(40), alignment: .leading)
            Color(hex: 0x926880).opacity(0.75).frame(width: scale(1), height: scale(22))
            Group {
                if let score {
                    IronroadStyle.numberText(WorkoutLogCopy.rookRestMargin(score), size: scale(18))
                        .font(IronroadStyle.gameFont(size: scale(18)))
                } else {
                    Text(WorkoutLogCopy.rookSet(lift))
                        .font(IronroadStyle.gameFont(size: scale(20)))
                }
            }
            .foregroundStyle(WatchTrainColour.figure)
            .lineLimit(1).minimumScaleFactor(0.72)
            .frame(maxWidth: .infinity)
        }
        .padding(.leading, scale(4)).padding(.trailing, scale(10))
        .frame(width: scale(180), height: scale(height))
        .background(LinearGradient(colors: [Color(hex: 0x34232E), Color(hex: 0x191114)],
                                   startPoint: .top, endPoint: .bottom), in: Capsule())
        .overlay(Capsule().strokeBorder(Color(hex: 0xB28971), lineWidth: scale(1)))
        .shadow(color: .black.opacity(0.55), radius: scale(2), y: scale(2))
        .placed(scale, 14, 232 - height, 180, height)
        .accessibilityIdentifier("watch.train.rook.rest")
    }

    /// With the wrist down the screen is drawn once a minute, so it has no seconds.
    static func clock(_ left: TimeInterval, isWristDown: Bool) -> String {
        isWristDown ? "\(max(1, Int((left / 60).rounded(.up)))) min" : WorkoutLogCopy.clock(left)
    }

    @ViewBuilder
    private func heart(_ now: Date, _ scale: WatchBoardScale) -> some View {
        if let pulse = train.session.pulse(at: now) {
            HStack(spacing: scale(5)) {
                WatchRunHeart(size: scale(20))
                Text(String(pulse)).font(IronroadStyle.gameFont(size: scale(22)))
                    .foregroundStyle(train.pulseAtSet.map { pulse <= $0 } == true ? WatchTrainColour.done : WatchTrainColour.cream)
                    .outlined(scale(1))
            }
            .placed(scale, 22, 9, 80, 20, alignment: .leading)
            .accessibilityIdentifier("watch.train.rest.heart")
        }
    }

    private var next: (load: String?, count: String)? {
        guard let row = train.shown, train.workout?.row(row)?.loggedAt == nil else { return nil }
        let kind = train.kind(row), own = train.figures(row)
        return switch kind {
        case .weighted, .weightedBodyweight, .assisted: (WorkoutLogCopy.weight(own.weight, kind: kind).map { "\($0) kg" }, "× \(own.count)")
        case .bodyweight: (nil, "× \(own.count)")
        case .timed: (nil, WorkoutLogCopy.clock(own.seconds ?? 0))
        case .distance: (own.metres.map(WorkoutLogCopy.metres), "")
        }
    }

    private func nextSet(_ next: (load: String?, count: String), _ scale: WatchBoardScale) -> some View {
        VStack(alignment: .leading, spacing: scale(-3)) {
            if let load = next.load { IronroadStyle.numberText(load, size: scale(28)) }
            if !next.count.isEmpty { Text(next.count) }
        }
        .font(IronroadStyle.gameFont(size: scale(28)))
        .foregroundStyle(WatchTrainColour.cream).outlined(scale(2))
        .fixedSize()
        .placed(scale, 18, 170, 110, 60, alignment: .bottomLeading)
    }
}

/// The portrait valley cropped around the seated traveller at lower right.
struct WatchRestRoad: View {
    let light: Double
    let scale: WatchBoardScale
    @Environment(\.ownBody) private var ownBody

    var body: some View {
        let blend = RestRoad.blend(light), left = scale.size.width - 301, top = scale.size.height - 352
        let pose = "RestRoadTallSitting"
        let portrait = RestPortrait(ownBody, wide: false, standing: false, light: light)
        WardrobeFigures(poses: portrait == nil ? [pose] : []) { dressed in
            ZStack(alignment: .topLeading) {
                RestValley(road: "RestRoadTall", light: light)
                    .frame(width: 301.5, height: 450)
                    .offset(x: left, y: top)
                if let portrait {
                    let box = portrait.frame
                    portrait.frame(width: box.width * 1.5, height: box.height * 1.5)
                        .offset(x: left + box.minX * 1.5, y: top + box.minY * 1.5)
                } else {
                    let figure = dressed[pose] ?? OwnBodyArt.shipped.figure(pose, of: ownBody)
                    let place = figure.box(CGRect(x: left + 217.5, y: top + 237, width: 73.5, height: 97.5))
                    lit(blend) { index in
                        Image(uiImage: figure.drawings[index]).resizable().interpolation(.high).frame(width: place.width, height: place.height)
                    }
                    .offset(x: place.minX, y: place.minY)
                }
            }
            .frame(width: scale.size.width, height: scale.size.height, alignment: .topLeading)
            .clipped()
        }
    }

    /// As much of each of the two lights as there should be (`RestRoadScene.lit`).
    private func lit(_ blend: (lower: Int, upper: Int, mix: Double), @ViewBuilder _ painted: @escaping (Int) -> some View) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(blend.lower == blend.upper ? [blend.lower] : [blend.lower, blend.upper], id: \.self) { index in
                painted(index).opacity(index == blend.lower ? 1 - blend.mix : blend.mix).blendMode(.plusLighter)
            }
        }
        .compositingGroup()
    }
}

/// A line round the very edge of the screen from its top centre, as long as `share` says.
struct WatchEdgeRing: View {
    let share: Double
    let colour: Color
    let scale: WatchBoardScale

    var body: some View {
        ZStack {
            WatchEdgePath(corner: scale(42)).stroke(WatchTrainColour.shade.opacity(0.6), style: .init(lineWidth: scale(5), lineCap: .round))
            WatchEdgePath(corner: scale(42)).trim(from: 0, to: min(1, max(0, share)))
                .stroke(colour, style: .init(lineWidth: scale(5), lineCap: .round))
        }
        .padding(scale(3))
        .frame(width: scale.size.width, height: scale.size.height)
        .allowsHitTesting(false)
    }
}

/// Round the screen from the middle of its top, clockwise.
struct WatchEdgePath: Shape {
    let corner: CGFloat

    func path(in rect: CGRect) -> Path {
        let corners = [CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY),
                       CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.minY)]
        return Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            for index in corners.indices {
                path.addArc(tangent1End: corners[index], tangent2End: corners[(index + 1) % 4], radius: corner)
            }
            path.closeSubpath()
        }
    }
}
