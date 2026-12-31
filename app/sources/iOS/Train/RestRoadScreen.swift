import IronroadCore
import SwiftUI

/// Rest on iPhone, and in an iPad's window as narrow as one: the road in the
/// light of the moment, the time left over its sky, and the next set beneath,
/// where one tap logs it.
struct RestRoadScreen<Foot: View>: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let workout: LiveWorkout
    let rest: LiveWorkout.Rest
    let insets: EdgeInsets
    /// The weight or a typed figure, which takes the last line's place.
    @ViewBuilder let foot: Foot
    @Environment(\.workoutInstant) private var still
    @Environment(\.watchBeside) private var beside

    var body: some View {
        GeometryReader { proxy in
            let isNarrow = proxy.size.width > 450
            TimelineView(.periodic(from: rest.startedAt, by: 1)) { timeline in
                // A fifteen counts at once, not at the next second.
                let now = still ?? max(timeline.date, .now)
                VStack(spacing: 0) {
                    ZStack(alignment: .top) {
                        RestRoadScene(workout: workout, light: RestRoad.light(rest, now: now))
                            .animation(still == nil ? .easeInOut(duration: 0.5) : nil, value: rest.endsAt)
                            // The bronze edge lies over the painting's foot.
                            .padding(.bottom, -6)
                        LinearGradient(colors: [Color(hex: 0x0D0B08).opacity(0.6), Color(hex: 0x0D0B08).opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 60)
                        sky(now: now, margin: isNarrow ? 18 : 12)
                            .padding(.top, max(34, insets.top - 4))
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { place.panel = nil }
                    .overlay(alignment: .bottom) {
                        RestLineStrip(workout: workout, rest: rest, now: now, isPad: false)
                    }
                    .clipped()
                    RestSetPanel(store: store, place: place, workout: workout, isNarrow: isNarrow) { foot }
                        .padding(.bottom, insets.bottom)
                        .background(IronroadStyle.background)
                }
            }
        }
        .containerIdentifier("train.rest-road")
    }

    private func sky(now: Date, margin: CGFloat) -> some View {
        VStack(spacing: 6) {
            HStack {
                Button { place.leaveRoad(store) } label: {
                    TrainChevron().stroke(IronroadStyle.cream, lineWidth: 2.5)
                        .frame(width: 16, height: 8)
                        .frame(width: 52, height: 38)
                        .background(TrainPalette.pill, in: Capsule())
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("train.road.back")
                SmithWorkoutProgress(workout: workout, mode: .rest)
                Spacer(minLength: 0)
                if let beside { HeartChip(beside: beside, now: now, look: .road) }
            }
            .padding(.horizontal, margin == 12 ? 4 : 0)
            HStack(spacing: 4) {
                fifteen("−15", id: "train.rest.less", by: -15)
                RestClockFigure(rest: rest, now: now, size: 104, readySize: 84, edge: 3)
                    .offset(y: -3)
                    .frame(maxWidth: .infinity)
                fifteen("+15", id: "train.rest.more", by: 15)
            }
            .frame(height: 92)
        }
        .padding(.horizontal, margin)
    }

    private func fifteen(_ words: String, id: String, by seconds: TimeInterval) -> some View {
        Button(words) { store.moveRest(by: seconds, unless: place.panel) }
            .buttonStyle(RoadButtonStyle(size: CGSize(width: 70, height: 46), text: 22, corner: 9, edge: 1))
            .accessibilityIdentifier(id)
    }
}

/// "1:36", and "Ready" once there is nothing left of it.
struct RestClockFigure: View {
    let rest: LiveWorkout.Rest
    let now: Date
    let size: CGFloat
    let readySize: CGFloat
    /// How thick its dark edge is.
    let edge: CGFloat

    var body: some View {
        let left = rest.endsAt.timeIntervalSince(now).rounded(.up)
        Text(left > 0 ? WorkoutLogCopy.clock(left) : WorkoutLogCopy.ready)
            .font(IronroadStyle.gameFont(size: left > 0 ? size : readySize))
            .foregroundStyle(IronroadStyle.figure)
            .lineLimit(1)
            // Ten minutes, or a narrow window, makes it smaller and never cuts it.
            .minimumScaleFactor(0.3)
            // Its line is taller than the row it stands in, and that must not shrink it.
            .fixedSize(horizontal: false, vertical: true)
            .darkEdge(edge)
            .accessibilityIdentifier("train.rest")
    }
}

/// The one line of a rest, across the foot of the road. Its words slide in once
/// and stand still. With nothing to say there is no strip.
struct RestLineStrip: View {
    let workout: LiveWorkout
    let rest: LiveWorkout.Rest
    let now: Date
    let isPad: Bool
    /// An iPad on its side has room for bigger letters.
    var isWide = false
    @Environment(\.workoutInstant) private var still
    @State private var width: CGFloat = 0

    private var message: (heading: String, text: String)? {
        if let match = workout.rivalMatch, let turn = workout.rivalTurn(rest.after),
           now.timeIntervalSince(rest.startedAt) < RestRoad.lineAfter + 12 {
            let lift = WorkoutLogCopy.rookSet(turn.lift, compact: true)
            let text = now.timeIntervalSince(rest.startedAt) < RestRoad.lineAfter + 1.5
                ? "Rolling..." : "\(turn.roll)/\(turn.sides)   \(lift)   +\(turn.xp) XP"
            return (match.name, text)
        }
        let line = workout.restLine
        if line?.kind != .note, now.timeIntervalSince(rest.startedAt) < RestRoad.lineAfter + 12,
           let reply = WorkoutLogCopy.rookReply(workout, after: rest.after) {
            return (RowRivalInstant.name, reply)
        }
        return line.map { (WorkoutLogCopy.heading($0.kind), $0.text) }
    }

    var body: some View {
        if let message {
            let isShown = RestRoad.showsLine(rest, now: now)
            let isToCome = now < rest.startedAt.addingTimeInterval(RestRoad.lineAfter)
            words(message.text, heading: message.heading)
                .shadow(color: .black, radius: 1.5, y: 2)
                .offset(x: isToCome ? width : 0)
                .animation(still == nil ? .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9) : nil, value: isToCome)
                .frame(maxWidth: .infinity, minHeight: isPad ? 82 : nil, alignment: .leading)
                .background {
                    LinearGradient(colors: [TrainPalette.roadShade.opacity(0.4), TrainPalette.roadShade.opacity(0.69)], startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .top) { TrainPalette.gold.frame(height: 2) }
                .clipped()
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
                .opacity(isShown ? 1 : 0)
                .animation(still == nil ? .easeOut(duration: 0.5) : nil, value: isShown)
                .allowsHitTesting(false)
        }
    }

    /// "62.5 kg × 8" is one thing to read, and never parted at the end of a line.
    private func sentence(_ line: String) -> String {
        line.replacingOccurrences(of: " × ", with: "\u{A0}×\u{A0}").replacingOccurrences(of: " kg", with: "\u{A0}kg")
    }

    @ViewBuilder
    private func words(_ line: String, heading: String) -> some View {
        if isPad {
            HStack(spacing: isWide ? 22 : 18) {
                Text(heading).font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure).fixedSize()
                TrainPalette.gold.frame(width: 2, height: 34)
                IronroadStyle.wordsText(sentence(line), size: isWide ? 34 : 30)
                    .foregroundStyle(TrainPalette.roadWords)
                    .lineLimit(2)
                    .closeLines(32, size: isWide ? 34 : 30)
                    .accessibilityIdentifier("train.road.line")
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 8)
        } else {
            Text("\(Text(heading).foregroundStyle(IronroadStyle.figure))  \(IronroadStyle.wordsText(sentence(line), size: 21))")
                .font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(TrainPalette.roadWords)
                .lineLimit(2)
                .closeLines(23, size: 21)
                .padding(EdgeInsets(top: 7, leading: 16, bottom: 9, trailing: 16))
                .accessibilityIdentifier("train.road.line")
        }
    }
}

/// −15 and +15 on the road, which the painting shows through.
struct RoadButtonStyle: ButtonStyle {
    let size: CGSize
    let text: CGFloat
    let corner: CGFloat
    let edge: CGFloat
    var colour = TrainPalette.advice

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner)
        configuration.label
            .font(IronroadStyle.gameFont(size: text))
            .foregroundStyle(colour)
            .frame(width: size.width, height: size.height)
            .background { shape.fill(TrainPalette.pill).overlay { shape.strokeBorder(TrainPalette.gold, lineWidth: edge) } }
            .brightness(configuration.isPressed ? 0.12 : 0)
            .contentShape(shape)
    }
}

extension TrainPalette {
    static let roadShade = Color(hex: 0x1A120C)
    static let gold = Color(hex: 0xC89A4A)
    static let pill = roadShade.opacity(0.82)
    static let roadWords = Color(hex: 0xFFF3D2)
    static let advice = Color(hex: 0xFFE7B0)
}

extension View {
    /// Letters over a painting: an edge all round, and a softer one beneath.
    func darkEdge(_ width: CGFloat) -> some View {
        let edge = TrainPalette.roadShade
        return shadow(color: edge, radius: 0, x: width).shadow(color: edge, radius: 0, x: -width)
            .shadow(color: edge, radius: 0, y: width).shadow(color: edge, radius: 0, y: -width)
            .shadow(color: edge.opacity(0.6), radius: 0, y: width)
    }

    /// Lines as far apart as the boards have them. SwiftUI then sets the first a
    /// whole letter's size down, and the boards in the middle of its line.
    @ViewBuilder
    func closeLines(_ height: CGFloat, size: CGFloat) -> some View {
        if #available(iOS 26, *) { lineHeight(.exact(points: height)).offset(y: height / 2 - size * 0.75) } else { self }
    }
}

extension LiveWorkoutStore {
    /// −15 or +15. Below nought the rest is over, and the exercise that waited
    /// for it comes forward, unless a panel is open over the one before or the
    /// player has a finished one open again.
    func moveRest(by seconds: TimeInterval, unless panel: TrainPlace.Panel? = nil) {
        change { $0.moveRest(by: seconds, now: now) }
        guard panel == nil, workout?.reopened == nil, let rest = workout?.rest, rest.endsAt <= now, let next = workout?.next else { return }
        change { $0.bringForward(next) }
    }
}
