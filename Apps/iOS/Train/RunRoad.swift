import IronroadCore
import SwiftUI

/// How the runner comes in at the end of a run: from off the left edge, at a
/// run, then slowing until he stands where the paused road has him. His feet
/// hold the ground, because the drawing, the road and the hills all go by the
/// same metres.
struct RunArrival: Equatable {
    /// Art pixels of road to a metre, and metres to one round of twelve drawings.
    static let pixelsPerMetre = 29.0, round = 2.2
    /// Stops on a drawing with the feet together, which passes into standing.
    static let metres = 2.2 * 5.29
    private static let speed = 3.6, slowest = 1.0, slowing = 1.6
    private static let steady = (metres - (speed + slowest) / 2 * slowing) / speed
    static let duration = steady + slowing

    /// Metres he has come since he was off the edge.
    let run: Double
    let isStanding: Bool

    init(at seconds: Double) {
        isStanding = seconds >= Self.duration
        guard !isStanding else {
            run = Self.metres
            return
        }
        let time = max(0, seconds)
        if time <= Self.steady {
            run = Self.speed * time
        } else {
            let slowed = time - Self.steady
            run = Self.speed * Self.steady + Self.speed * slowed - (Self.speed - Self.slowest) / Self.slowing * slowed * slowed / 2
        }
    }

    /// The drawing at this many metres.
    static func drawing(_ metres: Double) -> Int { Int((metres / round * 12).rounded(.down)) % 12 }

    /// How much of the way was his own, across the picture, before the road
    /// began to move under him: both in art pixels.
    func split(standsAt place: Double) -> (across: Double, road: Double) {
        let all = run * Self.pixelsPerMetre, across = min(all, place + RunRoad.figure.width)
        return (across - RunRoad.figure.width, all - across)
    }
}

/// The road with the player's own runner on it, in whole art pixels.
struct RunRoad: View {
    enum Figure: Equatable {
        /// Standing, as on a pause and before START.
        case standing
        /// Comes in and stops, once.
        case arrives
        case none
    }

    /// Where in the world it is, so that a pause at 4.18 km does not look like the start.
    let metres: Double
    /// A row has the river, with the boat at rest on it, and a ride the road. Neither comes in from the side.
    var kit = JourneyKit.running
    var figure = Figure.standing
    /// Dark blue over all, while the run is held.
    var isHeld = false
    /// His left edge when he stands: 128 of the phone's 402.
    var place = 128.0 / 402
    var ended: () -> Void = {}

    static let figure = CGSize(width: 72, height: 56)
    private static let far = CGSize(width: 536, height: 180)
    private var ground: JourneyKit.Ground { kit.ground }
    private var isSeated: Bool { kit.figure != .runner }

    @State private var began: Date?
    @State private var isOver = false
    @Environment(\.workoutMoment) private var moment
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { proxy in
            let scale = Self.scale(height: proxy.size.height, displayScale: displayScale)
            if figure == .arrives, !isSeated, moment == nil, !isOver {
                TimelineView(.animation) { timeline in
                    let arrival = RunArrival(at: began.map(timeline.date.timeIntervalSince) ?? 0)
                    picture(arrival, scale)
                        .onChange(of: arrival.isStanding) { _, isStanding in if isStanding { finish() } }
                }
            } else {
                picture(RunArrival(at: figure == .arrives && !isSeated ? moment ?? .infinity : .infinity), scale)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .onAppear { if began == nil { began = .now } }
        .accessibilityIdentifier("train.run.road")
    }

    private func finish() {
        isOver = true
        ended()
    }

    /// The smallest whole-pixel size at which the hills fill it, and never less than two.
    static func scale(height: CGFloat, displayScale: CGFloat) -> CGFloat {
        max(2, (height / 188 * displayScale - 0.02).rounded(.up) / displayScale)
    }

    private func picture(_ arrival: RunArrival, _ scale: CGFloat) -> some View {
        Canvas { context, size in
            let art = CGSize(width: size.width / scale, height: size.height / scale), foot = art.height
            let stands = (place * art.width).rounded(.down)
            let (across, road) = figure == .arrives && !isSeated ? arrival.split(standsAt: stands) : (stands, 0)
            let gone = metres * RunArrival.pixelsPerMetre + road
            context.scaleBy(x: scale, y: scale)
            row("TrainRunFar", Self.far, gone: gone / 25, top: foot - 188, width: art.width, context)
            row(ground == .river ? "TrainRowRiver" : "TrainRunGround", CGSize(width: JourneyFrame.groundLength, height: ground.height), gone: gone, top: foot - ground.top,
                width: art.width, context)
            if isHeld { context.fill(Path(CGRect(origin: .zero, size: art)), with: .color(Color(hex: 0x182041).opacity(0.6))) }
            guard figure != .none else { return }
            guard !isSeated else {
                // In the middle and clear of the words at the foot: sitting up with the oars at rest, or with the pedals where they stopped.
                let isAfloat = kit.figure == .boat, up: CGFloat = isAfloat ? 70 : kit.figure.top.you
                let size = CGSize(width: kit.figure.size.width, height: kit.figure.size.height)
                let box = CGRect(origin: CGPoint(x: ((art.width - size.width) / 2).rounded(), y: foot - up), size: size)
                let drawing = isAfloat ? kit.drawings - 1 : kit.drawing(metres / kit.metresPerCycle)
                var cut = context
                cut.clip(to: Path(box))
                cut.draw(Image(kit.figure.strip).interpolation(.none),
                         in: CGRect(x: box.minX - CGFloat(drawing) * box.width, y: box.minY, width: CGFloat(kit.drawings) * box.width, height: box.height))
                return
            }
            let box = CGRect(origin: CGPoint(x: across.rounded(), y: foot - 74), size: Self.figure)
            if figure == .standing || arrival.isStanding {
                context.draw(Image("TrainRunPaused").interpolation(.none), in: box)
            } else {
                var cut = context
                cut.clip(to: Path(box))
                cut.draw(Image("TrainRunStride").interpolation(.none), in: CGRect(
                    x: box.minX - box.width * CGFloat(RunArrival.drawing(arrival.run)), y: box.minY, width: box.width * 12, height: box.height))
            }
        }
    }

    /// One picture beside another for as wide as it has to be.
    private func row(_ name: String, _ size: CGSize, gone: Double, top: CGFloat, width: CGFloat, _ context: GraphicsContext) {
        let picture = context.resolve(Image(name).interpolation(.none))
        var left = -CGFloat(gone.truncatingRemainder(dividingBy: size.width).rounded(.down))
        while left < width {
            context.draw(picture, in: CGRect(x: left, y: top.rounded(.down), width: size.width, height: size.height))
            left += size.width
        }
    }
}
