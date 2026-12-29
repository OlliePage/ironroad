import Foundation
import IronroadCore

/// What the road's marks are drawn from: the journey as the server last told it.
struct VistaPurse: Sendable, Equatable {
    /// The stop the server has the traveller at.
    let stop: Int
    /// Move Points in hand. Below nothing after a workout is mended downwards.
    let balance: Int
    /// What one leg costs; nil from a server that does not say.
    let price: Int?
    /// How many legs the balance pays for, by the server's own count.
    let reach: Int
    /// The stop asked for in a spend nobody has answered yet.
    let sentFor: Int?
    /// The region's short cuts, which can bring a stop within reach.
    let shortcuts: [JourneyRegionPayload.Shortcut]
    /// The stop where the road next divides and nobody has chosen a way yet.
    let fork: Int?

    init(
        stop: Int, balance: Int, price: Int?, reach: Int, sentFor: Int? = nil,
        shortcuts: [JourneyRegionPayload.Shortcut] = [], fork: Int? = nil
    ) {
        self.stop = stop
        self.balance = balance
        self.price = price
        self.reach = max(0, reach)
        self.sentFor = sentFor
        self.shortcuts = shortcuts
        self.fork = fork
    }

    init(_ state: JourneyStatePayload, sentFor: Int?) {
        self.init(
            stop: state.position, balance: state.balance, price: state.movePointsPerLeg, reach: state.spendable,
            sentFor: sentFor, shortcuts: state.region?.shortcuts ?? [],
            fork: state.region?.forks?.first { $0.isOpen && $0.fromLeg >= state.position }?.fromLeg)
    }

    /// Whether there are Move Points to walk as far as `stop`.
    func reaches(_ stop: Int) -> Bool {
        let route = JourneyRoute(from: self.stop, to: stop, on: shortcuts)
        guard let price, !route.shortcuts.isEmpty else { return stop - self.stop <= reach }
        return route.cost(movePointsPerLeg: price) <= balance
    }

    static let title = "MOVE POINTS"
    /// "1 MP", or nothing where the price is not known.
    var priceTag: String? { price.map { "\($0) MP" } }
    var priceLine: String? { priceTag.map { "\($0) / STEP" } }
}

/// What a mark on the road says. Each has a shape of its own, so that none is
/// told from another by colour alone.
enum VistaMark: String, Sendable, CaseIterable {
    /// A flat stone with a stud: this leg is behind.
    case travelled
    /// A thin ring at the feet: the traveller has been confirmed here.
    case underfoot
    /// A lit ring round a lit stone: there are Move Points for this leg.
    case affordable
    /// A broken ring with nothing in it: there are not.
    case beyond
    /// A ring round an arrowhead: asked for or paid for, and not reached yet.
    case pending

    /// The model it asks the loader for.
    var asset: String { "step_\(rawValue)" }
    static let heightMM = 50
}

/// One mark. It stands for one leg of the journey, the one that ends at `stop`.
struct VistaStep: Sendable, Equatable {
    let stop: Int
    let mark: VistaMark
    /// Where on the road it is drawn.
    let alongMM: Int
}

/// The marks round the traveller.
///
/// A leg is a hundred metres and more, and the picture shows twenty. So the
/// marks ahead are laid close together before the feet, one for each leg, as the
/// approved picture has them; a stop nearer than that has its mark at the stop.
enum VistaSteps {
    /// Clear of the traveller's own head, seen from the approved camera.
    static let firstMM = 3_000
    static let apartMM = 2_400
    /// And behind, as far as the bottom of the picture.
    static let behindMM = [2_000, 3_700]

    /// `alongMM` is where the traveller is being shown, which may be on the way
    /// to where they have been confirmed. With no word from the server yet
    /// nothing is claimed about any leg, and past a fork nothing is until a way
    /// has been chosen: that is done on the chart.
    static func around(alongMM: Int, on route: VistaRoute, _ purse: VistaPurse?) -> [VistaStep] {
        let here = route.nearestStop(alongMM: alongMM)
        let hereMM = route.alongMM(stop: here)
        var steps = [VistaStep(stop: here, mark: .underfoot, alongMM: hereMM)]
        for (index, distance) in behindMM.enumerated() where here - index > 0 {
            let stop = here - index - 1
            steps.append(VistaStep(stop: stop, mark: .travelled, alongMM: max(hereMM - distance, route.alongMM(stop: stop))))
        }
        guard let purse else { return steps }
        let furthest = min(route.lastStop, max(purse.stop, here) + WorldMapReveal.defaultRevealLegs, purse.fork ?? .max)
        for stop in (here + 1)..<max(here + 1, min(furthest, here + WorldMapReveal.defaultRevealLegs) + 1) {
            steps.append(VistaStep(
                stop: stop, mark: mark(stop, purse),
                alongMM: min(hereMM + firstMM + apartMM * (stop - here - 1), route.alongMM(stop: stop))))
        }
        return steps
    }

    private static func mark(_ stop: Int, _ purse: VistaPurse) -> VistaMark {
        if stop <= max(purse.stop, purse.sentFor ?? 0) { return .pending }
        return purse.reaches(stop) ? .affordable : .beyond
    }

    /// The step whose price is shown: the next one, unless it is already asked for.
    static func priced(_ steps: [VistaStep]) -> VistaStep? {
        steps.first { $0.mark == .affordable || $0.mark == .beyond || $0.mark == .pending }
            .flatMap { $0.mark == .pending ? nil : $0 }
    }

    /// The stop meant by a touch, if it is near a mark ahead.
    static func touched(
        _ touch: SIMD2<Float>, _ steps: [VistaStep], within reach: Float = 34, spot: (VistaStep) -> SIMD2<Float>?
    ) -> Int? {
        steps.filter { $0.mark == .affordable || $0.mark == .beyond }
            .compactMap { step in
                spot(step).map { (stop: step.stop, apart: ($0 - touch).squaredLength.squareRoot()) }
            }
            .filter { $0.apart <= reach }
            .min { $0.apart < $1.apart }?.stop
    }
}

private extension SIMD2<Float> {
    var squaredLength: Float { x * x + y * y }
}

/// How a mark lies on the road: flat to it, up hill and down.
struct VistaLie: Sendable, Equatable {
    let position: SIMD3<Float>
    let onward: SIMD3<Float>
    let up: SIMD3<Float>
    /// To the traveller's left when they face onward.
    let left: SIMD3<Float>

    /// From the road a little before and a little after.
    init?(position: SIMD3<Float>, before: SIMD3<Float>, after: SIMD3<Float>) {
        let way = after - before
        let long = (way.x * way.x + way.y * way.y + way.z * way.z).squareRoot()
        let flat = (way.x * way.x + way.z * way.z).squareRoot()
        guard flat > 0.01 else { return nil }
        self.position = position
        onward = way / long
        left = SIMD3(way.z / flat, 0, -way.x / flat)
        up = SIMD3(
            onward.y * left.z - onward.z * left.y, onward.z * left.x - onward.x * left.z,
            onward.x * left.y - onward.y * left.x)
    }

    private init(_ other: VistaLie, at position: SIMD3<Float>) {
        self.position = position
        onward = other.onward
        up = other.up
        left = other.left
    }

    /// Somewhere beside it, lying the same way.
    func moved(to position: SIMD3<Float>) -> VistaLie { VistaLie(self, at: position) }
}

extension VistaWorld {
    /// The middle of the road, on the ground as drawn.
    nonisolated func point(alongMM: Int, on route: VistaRoute? = nil) throws -> SIMD3<Float> {
        let place = (route ?? self.route).place(alongMM: alongMM)
        return try composer.traveller(leg: place.leg, sMM: place.sMM).position.metres
    }

    nonisolated func lie(alongMM: Int, on route: VistaRoute? = nil) throws -> VistaLie? {
        try VistaLie(
            position: point(alongMM: alongMM, on: route), before: point(alongMM: alongMM - 300, on: route),
            after: point(alongMM: alongMM + 300, on: route))
    }
}
