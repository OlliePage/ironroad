import Foundation
import IronroadCore

// How the 3D road view moves. All of it is presentation: it is given places
// the server has already confirmed and works out how to show the way between
// them. Nothing here is saved, priced or sent.

/// A point drawn to its target without overshooting, by the exact solution of
/// a critically damped spring: the same place after a second whether that
/// second was drawn as thirty frames or a hundred and twenty.
struct VistaSpring: Sendable, Equatable {
    var value: SIMD3<Float>
    var velocity = SIMD3<Float>.zero

    init(_ value: SIMD3<Float>) { self.value = value }

    mutating func settle(towards target: SIMD3<Float>, rate: Float, seconds: Float) {
        guard seconds > 0 else { return }
        let offset = value - target
        let pull = velocity + rate * offset
        let decay = exp(-rate * seconds)
        value = target + (offset + pull * seconds) * decay
        velocity = (velocity - rate * pull * seconds) * decay
    }
}

/// The camera following the traveller. The composer says where it belongs for
/// each step of the road; this eases it there, so that a bend or a rise in the
/// road does not jerk the picture.
struct VistaFollow: Sendable, Equatable {
    private var eyeSpring: VistaSpring
    private var aimSpring: VistaSpring

    /// At a walk the camera trails by twice the pace over this: 0.3 m.
    static let rate: Float = 8
    /// The furthest it may trail, so the traveller cannot leave their place.
    static let slack: Float = 0.8

    init(at camera: WorldCamera) {
        eyeSpring = VistaSpring(camera.eye.metres)
        aimSpring = VistaSpring(camera.aim.metres)
    }

    var eye: SIMD3<Float> { eyeSpring.value }
    var aim: SIMD3<Float> { aimSpring.value }

    mutating func advance(to camera: WorldCamera, seconds: Float) {
        Self.ease(&eyeSpring, to: camera.eye.metres, seconds)
        Self.ease(&aimSpring, to: camera.aim.metres, seconds)
    }

    private static func ease(_ spring: inout VistaSpring, to target: SIMD3<Float>, _ seconds: Float) {
        spring.settle(towards: target, rate: rate, seconds: seconds)
        let behind = spring.value - target
        let distance = (behind * behind).sum().squareRoot()
        if distance > slack { spring.value = target + behind * (slack / distance) }
    }
}

/// A camera looking from one point to another, and where it puts things in the
/// picture. For what is drawn over the scene, such as a price beside a step.
struct VistaLens: Sendable, Equatable {
    let eye: SIMD3<Float>
    let aim: SIMD3<Float>
    let verticalFOVDegrees: Float

    /// Parts of the picture's width and height from its top left, and how far
    /// in front of the camera.
    struct Spot: Sendable, Equatable {
        let across: Float
        let down: Float
        let depth: Float

        var isInPicture: Bool { (0...1).contains(across) && (0...1).contains(down) }
    }

    /// Nil behind the camera. `aspect` is the picture's width over its height.
    func spot(of point: SIMD3<Float>, aspect: Float) -> Spot? {
        let forward = Self.unit(aim - eye)
        let right = Self.unit(Self.cross(forward, SIMD3(0, 1, 0)))
        let up = Self.cross(right, forward)
        let offset = point - eye
        let depth = (offset * forward).sum()
        guard depth > 0.01, aspect > 0 else { return nil }
        let half = depth * tan(verticalFOVDegrees * .pi / 360)
        return Spot(
            across: ((offset * right).sum() / (half * aspect) + 1) / 2, down: (1 - (offset * up).sum() / half) / 2,
            depth: depth)
    }

    private static func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }

    private static func unit(_ a: SIMD3<Float>) -> SIMD3<Float> {
        let length = (a * a).sum().squareRoot()
        return length > 0 ? a / length : a
    }
}

// MARK: - The walk

/// One confirmed walk, from one place on the road to another further along.
///
/// A leg is a hundred metres and more, over a minute at a walk. A long one is
/// shown as its first few steps, a short darkening, and its last few steps, so
/// the feet always go at a true walking pace and never slide.
struct VistaWalk: Sendable, Equatable {
    let fromMM: Int
    let toMM: Int

    /// Metres a second: the walk clip's 1.280 m in 32 frames of 30 (§2.10).
    static let pace = 1.2
    /// Up to pace, and to a stand again.
    static let easeSeconds = 0.5
    /// A walk no longer than this is shown whole.
    static let wholeMetres = 12.0
    static let openingMetres = 4.0
    static let closingMetres = 5.0
    static let veilSeconds = 0.4

    /// Nil unless it goes forward: nobody walks back, and standing still is no walk.
    init?(fromMM: Int, toMM: Int) {
        guard toMM > fromMM else { return nil }
        self.fromMM = fromMM
        self.toMM = toMM
    }

    struct Moment: Sendable, Equatable {
        let alongMM: Int
        /// How far the feet have gone, which is less than the road when part of
        /// it is not shown. A walk cycle's place is read off this.
        let steppedMetres: Double
        let metresPerSecond: Double
        /// How dark the picture is, 0 to 1.
        let veil: Double
    }

    private var metres: Double { Double(toMM - fromMM) / 1000 }
    var isShownWhole: Bool { metres <= Self.wholeMetres }

    /// When the picture jumps ahead; nil for a walk shown whole.
    var cutSeconds: Double? { isShownWhole ? nil : Self.seconds(toStart: Self.openingMetres) }

    var seconds: Double {
        guard isShownWhole else {
            return Self.seconds(toStart: Self.openingMetres) + Self.seconds(toStart: Self.closingMetres)
        }
        // Too short to reach full pace, it eases straight from one to the other.
        return metres < Self.pace * Self.easeSeconds
            ? 2 * (metres * Self.easeSeconds / Self.pace).squareRoot() : metres / Self.pace + Self.easeSeconds
    }

    /// Where the last steps are shown from, so that the ground there can be made
    /// ready while the first are walked.
    var resumesAtMM: Int { isShownWhole ? fromMM : toMM - Int(Self.closingMetres * 1000) }

    func moment(at elapsed: Double) -> Moment {
        let now = min(max(elapsed, 0), seconds)
        let left = seconds - now
        let speed = Self.pace * min(1, now / Self.easeSeconds, left / Self.easeSeconds)
        guard let cut = cutSeconds else {
            let gone = now * 2 <= seconds ? Self.metres(after: now) : metres - Self.metres(after: left)
            return Moment(alongMM: along(gone), steppedMetres: gone, metresPerSecond: speed, veil: 0)
        }
        guard now >= cut else {
            let gone = Self.metres(after: now)
            return Moment(
                alongMM: along(gone), steppedMetres: gone, metresPerSecond: speed,
                veil: Self.eased((now - (cut - Self.veilSeconds)) / Self.veilSeconds))
        }
        let still = Self.metres(after: left)
        return Moment(
            alongMM: toMM - Int((still * 1000).rounded()), steppedMetres: Self.openingMetres + Self.closingMetres - still,
            metresPerSecond: speed, veil: 1 - Self.eased((now - cut) / Self.veilSeconds))
    }

    private func along(_ metres: Double) -> Int { min(toMM, fromMM + Int((metres * 1000).rounded())) }

    /// Metres covered from a stand in so many seconds.
    private static func metres(after seconds: Double) -> Double {
        seconds < easeSeconds ? pace * seconds * seconds / (2 * easeSeconds) : pace * (seconds - easeSeconds / 2)
    }

    /// The other way about, for a distance that reaches full pace.
    private static func seconds(toStart metres: Double) -> Double { metres / pace + easeSeconds / 2 }

    private static func eased(_ part: Double) -> Double {
        let t = min(max(part, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Where the traveller is shown, frame by frame. It is told only where they
/// have been confirmed to be; it can hurry there or be late, and can never
/// arrive anywhere else.
struct VistaTravel: Sendable, Equatable {
    private(set) var walk: VistaWalk?
    private(set) var elapsed = 0.0
    /// Where the traveller belongs once any walk is over.
    private(set) var destinationMM: Int
    /// Steps taken since the view opened, so that one walk's feet go on from the last's.
    private var steppedBefore = 0.0

    init(standingAtMM: Int) { destinationMM = standingAtMM }

    var moment: VistaWalk.Moment {
        guard let walk else {
            return .init(alongMM: destinationMM, steppedMetres: steppedBefore, metresPerSecond: 0, veil: 0)
        }
        let moment = walk.moment(at: elapsed)
        return .init(
            alongMM: moment.alongMM, steppedMetres: steppedBefore + moment.steppedMetres,
            metresPerSecond: moment.metresPerSecond, veil: moment.veil)
    }

    /// The traveller is now confirmed at a place. Hearing the same place twice
    /// does nothing. Being put back down the road, after a fall, is not walked.
    /// Returns whether the picture has to be made afresh at once.
    @discardableResult
    mutating func go(toMM place: Int) -> Bool {
        guard place != destinationMM else { return false }
        // The first steps look the same however far the walk goes, so a walk
        // that has only begun simply goes further.
        if let walk, let cut = walk.cutSeconds, elapsed < cut, let further = VistaWalk(fromMM: walk.fromMM, toMM: place),
           !further.isShownWhole {
            self.walk = further
            destinationMM = place
            return false
        }
        let here = moment
        steppedBefore = here.steppedMetres
        walk = VistaWalk(fromMM: here.alongMM, toMM: place)
        elapsed = 0
        destinationMM = place
        return walk == nil
    }

    /// Moves on. Until the far end is ready to be seen the picture waits in the
    /// dark. Returns whether it has just jumped ahead.
    @discardableResult
    mutating func advance(seconds: Double, farEndIsReady: Bool) -> Bool {
        guard let walk, seconds > 0 else { return false }
        let before = elapsed
        elapsed += seconds
        var jumped = false
        if let cut = walk.cutSeconds, before < cut, elapsed >= cut {
            if farEndIsReady { jumped = true } else { elapsed = cut.nextDown }
        }
        if elapsed >= walk.seconds { arrive() }
        return jumped
    }

    /// Straight to the end of the walk. Returns whether there was one.
    @discardableResult
    mutating func hurry() -> Bool {
        guard walk != nil else { return false }
        arrive()
        return true
    }

    private mutating func arrive() {
        guard let walk else { return }
        steppedBefore += walk.moment(at: walk.seconds).steppedMetres
        self.walk = nil
        elapsed = 0
    }
}
