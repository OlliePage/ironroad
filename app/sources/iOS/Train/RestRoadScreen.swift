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
            // Keep the clock in one place as the bench gives way to the road.
            let bench = RookRestTurn(workout: workout, rest: rest)
            TimelineView(.periodic(from: rest.startedAt, by: 1)) { timeline in
                // A fifteen counts at once, not at the next second.
                let now = still ?? max(timeline.date, .now)
                let turn = bench?.visible(during: rest, now: now)
                let aside = place.isWorkoutOpen && place.panel == nil ? place.dialogue.restLine(rest, workout: workout, now: now) : nil
                VStack(spacing: 0) {
                    ZStack(alignment: .top) {
                        RestRoadScene(workout: workout, light: RestRoad.light(rest, now: now))
                            .animation(still == nil ? .easeInOut(duration: 0.5) : nil, value: rest.endsAt)
                            // The bronze edge lies over the painting's foot.
                            .padding(.bottom, -6)
                        if turn != nil, let rival = workout.rivalBody {
                            GeometryReader { scene in
                                let speech = aside != nil && RestRivalLine.hasSpeechRoom(height: scene.size.height,
                                                                                       isPad: false, isWide: false, hasTurn: true)
                                let above = max(34, insets.top - 4) + 107
                                let below: CGFloat = speech ? 188 : RestLineStrip.turnHeight
                                if scene.size.height - above - below >= 92 {
                                    RookRestScene(rival: rival, light: RestRoad.light(rest, now: now),
                                                  above: above, below: below)
                                }
                            }
                        }
                        LinearGradient(colors: [Color(hex: 0x0D0B08).opacity(0.6), Color(hex: 0x0D0B08).opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: turn == nil ? 60 : 180)
                        sky(now: now, margin: isNarrow ? 18 : 12, aboveBench: bench != nil)
                            .padding(.top, max(34, insets.top - 4))
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { place.panel = nil }
                    .overlay(alignment: .bottom) {
                        RestRivalLine(place: place, workout: workout, rest: rest, now: now, turn: turn, aside: aside)
                    }
                    .animation(still == nil ? .easeInOut(duration: 0.45) : nil, value: turn != nil)
                    .clipped()
                    RestSetPanel(store: store, place: place, workout: workout, isNarrow: isNarrow) { foot }
                        .padding(.bottom, insets.bottom)
                        .background(IronroadStyle.background)
                }
            }
        }
        .containerIdentifier("train.rest-road")
    }

    private func sky(now: Date, margin: CGFloat, aboveBench: Bool) -> some View {
        VStack(spacing: aboveBench ? 0 : 6) {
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
                RestClockFigure(rest: rest, now: now, size: aboveBench ? 84 : 104, readySize: aboveBench ? 68 : 84, edge: 3)
                    .offset(y: -3)
                    .frame(maxWidth: .infinity)
                fifteen("+15", id: "train.rest.more", by: 15)
            }
            .frame(height: aboveBench ? 56 : 92)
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

/// His turn lasts twelve seconds. A personal note always has the road to itself.
struct RookRestTurn {
    let load: String
    let reply: String
    let isFinal: Bool

    init?(workout: LiveWorkout, rest: LiveWorkout.Rest, now: Date) {
        guard let turn = Self(workout: workout, rest: rest)?.visible(during: rest, now: now) else { return nil }
        self = turn
    }

    func visible(during rest: LiveWorkout.Rest, now: Date) -> Self? {
        guard RestRoad.showsLine(rest, now: now),
              now.timeIntervalSince(rest.startedAt) < RestRoad.lineAfter + 12 else { return nil }
        return self
    }

    init?(workout: LiveWorkout, rest: LiveWorkout.Rest) {
        guard workout.rookWagerID == nil, !workout.rookGearLocked, workout.rookAgreement == nil,
              workout.restLine?.kind != .note,
              rest.endsAt.timeIntervalSince(rest.startedAt) >= RestRoad.shortestRestWithLine,
              let reply = WorkoutLogCopy.rookReply(workout, after: rest.after),
              let current = workout.current, let lift = workout.rookLift(current),
              let block = workout.block(current.block) else { return nil }
        self.load = WorkoutLogCopy.rookSet(lift)
        self.reply = reply
        self.isFinal = block.loggedCount == block.rows.count - 1
    }
}

/// The one line of a rest, across the foot of the road. Its words slide in once
/// and stand still. With nothing to say there is no strip.
struct RestLineStrip: View {
    @Environment(\.freeVisitor) private var visitor
    let workout: LiveWorkout
    let rest: LiveWorkout.Rest
    let now: Date
    let isPad: Bool
    /// An iPad on its side has room for bigger letters.
    var isWide = false
    let turn: RookRestTurn?
    static let turnHeight: CGFloat = 47
    @Environment(\.workoutInstant) private var still
    @State private var width: CGFloat = 0

    var body: some View {
        if let turn {
            rival(turn)
                .allowsHitTesting(false)
        } else if let visitor, let line = visitor.freeRound(in: workout, after: rest.after, now: now) {
            HStack(spacing: 10) {
                RookPortrait(size: 35)
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.heading).font(IronroadStyle.gameFont(size: 16))
                    Text(line.mark).font(IronroadStyle.gameFont(size: 18))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .foregroundStyle(IronroadStyle.cream)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: isPad ? 82 : Self.turnHeight, alignment: .leading)
            .background(Color(hex: 0x231921))
            .allowsHitTesting(false)
        } else if let line = workout.restLine {
            let isShown = RestRoad.showsLine(rest, now: now)
            let isToCome = now < rest.startedAt.addingTimeInterval(RestRoad.lineAfter)
            words(line.text, heading: WorkoutLogCopy.heading(line.kind))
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

    private func rival(_ turn: RookRestTurn) -> some View {
        HStack(spacing: isPad ? 16 : 9) {
            RookPortrait(size: isPad ? 58 : 35)
            Text(workout.rookName)
                .font(IronroadStyle.gameFont(size: isPad ? 30 : 20))
                .foregroundStyle(Color(hex: 0xF1CBFA))
                .lineLimit(1).minimumScaleFactor(0.7)
            if isPad {
                TrainPalette.gold.frame(width: 2, height: 34)
                // Keep his reply on the wide strip. The load is already in it.
                Text(reply(turn))
                    .font(IronroadStyle.gameFont(size: isWide ? 34 : 30))
                    .lineLimit(2).minimumScaleFactor(0.75)
                    .accessibilityIdentifier("train.road.line")
            } else {
                Text(turn.isFinal ? "Final set" : "Next set")
                    .font(IronroadStyle.gameFont(size: 19))
                    .padding(.leading, 16)
                Spacer(minLength: 0)
                Text(turn.load)
                    .font(IronroadStyle.gameFont(size: 23))
                    .foregroundStyle(IronroadStyle.figure)
                    .layoutPriority(1)
                    .accessibilityIdentifier("train.road.line")
            }
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .foregroundStyle(IronroadStyle.cream)
        .padding(.leading, isPad ? 34 : 11)
        .padding(.trailing, isPad ? 34 : 17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: isPad ? 82 : Self.turnHeight)
        .background(Color(hex: 0x231921))
        .overlay(alignment: .top) { TrainPalette.gold.frame(height: 2) }
        .overlay(alignment: .bottom) { if isPad { TrainPalette.gold.frame(height: 2) } }
    }

    private func reply(_ turn: RookRestTurn) -> AttributedString {
        var text = AttributedString(sentence(turn.reply))
        if let load = text.range(of: sentence(turn.load)) { text[load].foregroundColor = IronroadStyle.figure }
        return text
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

extension EnvironmentValues {
    @Entry var freeVisitor: RandomEventPayload? = nil
}

/// Keep the timer clear on compact phones and when an editor is open.
struct RestRivalLine: View {
    let place: TrainPlace
    let workout: LiveWorkout
    let rest: LiveWorkout.Rest
    let now: Date
    let turn: RookRestTurn?
    let aside: RookAside?
    var isPad = false
    var isWide = false

    static func hasSpeechRoom(height: CGFloat, isPad: Bool, isWide: Bool, hasTurn: Bool) -> Bool {
        height - (isPad ? (isWide ? 490 : 570) : hasTurn ? 182 : 224) >= 158
    }

    var body: some View {
        GeometryReader { scene in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                if let aside, Self.hasSpeechRoom(height: scene.size.height, isPad: isPad, isWide: isWide, hasTurn: turn != nil) {
                    RookSpeechBox(name: workout.rookName, line: place.dialogue.words(for: aside), mood: aside.mood,
                                  setLabel: turn.map { $0.isFinal ? "Final set" : "Next set" }, load: turn?.load)
                        .frame(maxWidth: isPad ? 580 : 440)
                        .padding(.horizontal, 11).padding(.bottom, 10)
                        .onChange(of: aside, initial: true) { place.dialogue.displayed(aside) }
                        .transition(.opacity)
                } else {
                    RestLineStrip(workout: workout, rest: rest, now: now, isPad: isPad, isWide: isWide, turn: turn)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeInOut(duration: 0.32), value: aside)
        }
        .allowsHitTesting(false)
    }
}
