import Foundation
import IronroadCore

/// One square spark. Its position is closed-form in its own age (constant
/// drag and gravity, the same equations the prototype steps frame by
/// frame), so any instant can be drawn without simulating the ones before
/// it: pausing is free and review screenshots can freeze any beat.
struct FireworkParticle {
    var t0: Double
    var x0: Double
    var y0: Double
    var vx: Double
    var vy: Double
    var life: Double
    /// Per-millisecond velocity retention, as the prototype's `drag`.
    var drag: Double
    var gravity: Double
    var size: Double
    var colour: UInt32
    /// How many earlier positions the trail keeps (the prototype's
    /// `trailMax / 2`); 0 for none.
    var trail: Int
    var twinkle = false
    var confetti = false
    var phase = 0.0
    var front = false
    /// A crackle spark that splits into five small white sparks at 55% of
    /// its life.
    var splits = false

    func position(age: Double) -> (x: Double, y: Double) {
        let k = -log(drag)
        guard k > 1e-9 else {
            return (x0 + vx * age, y0 + vy * age + 0.5 * gravity * age * age)
        }
        let decay = (1 - exp(-k * age)) / k
        let terminal = gravity / k
        return (x0 + vx * decay, y0 + terminal * age + (vy - terminal) * decay)
    }
}

/// A burst's white-gold flash, drawn as a fading radial gradient.
struct FireworkFlash {
    var t0: Double
    var x: Double
    var y: Double
    var life: Double
    var radius: Double
    var front: Bool
}

/// A rocket rising from below the screen to its burst point.
struct FireworkRocket {
    var t0: Double
    var x0: Double
    var y0: Double
    var x1: Double
    var y1: Double
    var duration: Double

    func position(age: Double) -> (x: Double, y: Double) {
        let p = min(1, max(0, age / duration))
        let eased = 1 - pow(1 - p, 2.2)
        return (x0 + (x1 - x0) * eased, y0 + (y1 - y0) * eased)
    }
}

/// Every spark, flash and rocket of one celebration page, generated once
/// from a fixed seed and the page's anchor points.
final class FireworksScript {
    fileprivate(set) var particles: [FireworkParticle] = []
    fileprivate(set) var flashes: [FireworkFlash] = []
    fileprivate(set) var rockets: [FireworkRocket] = []

    var endMS: Double {
        max(particles.map { $0.t0 + $0.life }.max() ?? 0,
            flashes.map { $0.t0 + $0.life }.max() ?? 0,
            rockets.map { $0.t0 + $0.duration }.max() ?? 0)
    }
}

/// The burst recipes, ported from the prototype's `burst`, `emblemPop`,
/// `spark`, `rocket`, `rain` and ember code and its `beatsTask`,
/// `beatsTier` and `beatsDiary` beat sheets (DESIGN.md §1 and §3). Times
/// are milliseconds on the celebration clock (0 = the dim starts);
/// distances are points in the celebration's full-screen space.
enum DiaryFireworksPlan {
    /// The prototype's gravity, points per ms².
    static let gravity = 0.00040

    enum Palette {
        static let gold: [UInt32] = [0xFFE93F, 0xF2C94C, 0xFFF6C2, 0xFFD23F]
        static let orange: [UInt32] = [0xE08A1E, 0xFFB347, 0xFFE93F, 0xFF9A3C]
        static let green: [UInt32] = [0x2FA22F, 0x4CE887, 0xC8F7C8, 0x7CFF7C]
        static let cream: [UInt32] = [0xF2E6C9, 0xFFFFFF, 0xFFE93F]
        static let white: [UInt32] = [0xFFFFFF, 0xFFF6C2]
        static let mixed: [UInt32] = [0xFFE93F, 0xE08A1E, 0x4CE887, 0xF2E6C9, 0x2FA22F, 0xFFFFFF]
        static let confetti: [UInt32] = [0xFFE93F, 0xE08A1E, 0x4CE887, 0xF2E6C9, 0x2FA22F, 0xFF9A3C]
        static let rocketTrail: [UInt32] = [0xFFB347, 0xE08A1E, 0xFFE93F, 0xFFFFFF]
    }

    enum Kind { case ring, double, peony, crackle, willow }

    /// How large a show is drawn. An iPhone's is 1. An iPad's sparks fly
    /// further, in the same time and at the same size, so the show fills its
    /// window without looking like a smaller one enlarged.
    struct Reach {
        var scale = 1.0
        /// The crest stands in the left half of a wide window: the later
        /// bursts carry over to the right, where the words will come.
        var acrossWindow = false
    }

    struct Burst {
        var palette: [UInt32]
        var count: Int
        var kind: Kind
        var speed: Double
        var size: Double
        var life: Double
        var flash: Double = 130
        var front = false
    }

    // MARK: Pages

    /// A tier hero (DESIGN.md §3, "Tier complete"), on the paced timeline:
    /// the gold ring on the coin as the segment turns green, five more
    /// bursts around and above it, all spent before the headline; embers
    /// once it settles.
    static func tier(coin c: CGPoint, screen: CGSize, timeline: DiaryCelebrationHeroTimeline,
                     reach: Reach = Reach()) -> FireworksScript {
        var b = Builder(seed: 0x71E2, screen: screen, reach: reach)
        let t = timeline.bursts.map(Double.init)
        b.shot(at: t[0], coin: c, dx: 0, dy: 0, .init(palette: Palette.gold, count: 140, kind: .ring, speed: 0.5, size: 5, life: 1_700, flash: 190), duration: 700)
        b.shot(at: t[1], coin: c, dx: -112, dy: -58, across: (0.127, 0.247), .init(palette: Palette.orange, count: 120, kind: .peony, speed: 0.26, size: 5, life: 1_600), duration: 420)
        b.shot(at: t[2], coin: c, dx: 112, dy: -64, across: (0.476, 0.223), .init(palette: Palette.green, count: 120, kind: .ring, speed: 0.25, size: 5, life: 1_600), duration: 420)
        b.shot(at: t[3], coin: c, dx: 0, dy: -100, across: (0.298, 0.097), .init(palette: Palette.mixed, count: 120, kind: .crackle, speed: 0.27, size: 5, life: 1_600), duration: 420)
        b.shot(at: t[4], coin: c, dx: -92, dy: 30, across: (0.102, 0.806), .init(palette: Palette.gold, count: 110, kind: .peony, speed: 0.24, size: 5, life: 1_500), duration: 420)
        b.shot(at: t[5], coin: c, dx: 92, dy: 26, across: (0.752, 0.137), .init(palette: Palette.cream, count: 110, kind: .ring, speed: 0.24, size: 5, life: 1_500), duration: 420)
        b.embers(at: Double(timeline.settled), coin: c)
        return b.script
    }

    /// An Elite or whole-diary hero (DESIGN.md §3, "Elite and diary
    /// complete"): nine bursts, then the finale of gold rain, a huge double
    /// ring on the coin and three crackles, which now plays before the
    /// headline and chat rather than under them.
    static func eliteOrDiary(coin c: CGPoint, screen: CGSize, timeline: DiaryCelebrationHeroTimeline,
                             reach: Reach = Reach()) -> FireworksScript {
        var b = Builder(seed: 0xD1A2, screen: screen, reach: reach)
        let t = timeline.bursts.map(Double.init)
        let finale = Double(timeline.finale), rainMS = 2_200.0
        b.shot(at: t[0], coin: c, dx: 0, dy: 0, .init(palette: Palette.gold, count: 180, kind: .double, speed: 0.56, size: 6, life: 2_000, flash: 230), duration: 700)
        b.shot(at: t[1], coin: c, dx: -115, dy: -55, across: (0.127, 0.247), .init(palette: Palette.orange, count: 150, kind: .peony, speed: 0.3, size: 6, life: 1_800), duration: 420)
        b.shot(at: t[2], coin: c, dx: 115, dy: -62, across: (0.476, 0.223), .init(palette: Palette.green, count: 150, kind: .double, speed: 0.29, size: 6, life: 1_800), duration: 420)
        b.shot(at: t[3], coin: c, dx: 0, dy: -105, across: (0.298, 0.097), .init(palette: Palette.gold, count: 170, kind: .willow, speed: 0.3, size: 6, life: 1_800), duration: 420)
        b.shot(at: t[4], coin: c, dx: -95, dy: 28, across: (0.102, 0.806), .init(palette: Palette.mixed, count: 150, kind: .crackle, speed: 0.28, size: 6, life: 1_700), duration: 420)
        b.shot(at: t[5], coin: c, dx: 95, dy: 24, across: (0.752, 0.137), .init(palette: Palette.mixed, count: 150, kind: .crackle, speed: 0.28, size: 6, life: 1_700), duration: 420)
        b.shot(at: t[6], coin: c, dx: -45, dy: -85, across: (0.56, 0.7), .init(palette: Palette.cream, count: 140, kind: .ring, speed: 0.27, size: 6, life: 1_700), duration: 420)
        b.shot(at: t[7], coin: c, dx: 50, dy: -88, across: (0.905, 0.36), .init(palette: Palette.orange, count: 140, kind: .ring, speed: 0.27, size: 6, life: 1_700), duration: 420)
        b.rain(at: finale, durationMS: rainMS)
        b.burst(at: finale, x: c.x, y: c.y, .init(palette: Palette.gold, count: 210, kind: .double, speed: 0.62, size: 6, life: 2_100, flash: 260))
        b.burst(at: finale + 140, coin: c, dx: -105, dy: -40, across: (0.11, 0.33), .init(palette: Palette.mixed, count: 110, kind: .crackle, speed: 0.25, size: 6, life: 1_600))
        b.burst(at: finale + 290, coin: c, dx: 0, dy: -115, across: (0.55, 0.16), .init(palette: Palette.mixed, count: 110, kind: .crackle, speed: 0.25, size: 6, life: 1_600))
        b.burst(at: finale + 430, coin: c, dx: 105, dy: -40, across: (0.9, 0.8), .init(palette: Palette.mixed, count: 110, kind: .crackle, speed: 0.25, size: 6, life: 1_600))
        b.embers(at: Double(timeline.settled), coin: c)
        b.thickenRain(at: finale, durationMS: rainMS)
        return b.script
    }

    /// The catch-up page's single burst (DESIGN.md §2 rule 4).
    static func catchUp(centre: CGPoint, screen: CGSize, reach: Reach = Reach()) -> FireworksScript {
        var b = Builder(seed: 0xCA7C, screen: screen, reach: reach)
        b.shot(at: 700, coin: centre, dx: 0, dy: 0, .init(palette: Palette.gold, count: 140, kind: .ring, speed: 0.5, size: 5, life: 1_700, flash: 190), duration: 440)
        return b.script
    }

    /// How big a task pop is (`taskPopConfig`): a single task is smallest;
    /// each page of a session is a notch bigger than the one before.
    struct TaskPop {
        var ring: Int, confetti: Int, speed: Double, size: Double, r0: Double
        var lifeK: Double, confettiK: Double, flash: Double
    }

    static func taskPopConfig(rowIndex: Int, pageCount: Int) -> TaskPop {
        guard pageCount > 1 else {
            return .init(ring: 16, confetti: 12, speed: 0.12, size: 4, r0: 30, lifeK: 1, confettiK: 1, flash: 55)
        }
        let k = Double(rowIndex + 1)
        return .init(ring: 18 + 6 * (rowIndex + 1), confetti: 14 + 6 * (rowIndex + 1), speed: 0.12 + 0.015 * k,
                     size: rowIndex + 1 == 3 ? 5 : 4, r0: 30, lifeK: 1 + 0.08 * k, confettiK: 1 + 0.12 * k, flash: 55 + 12 * k)
    }

    /// A task page's pop (`beatsTask`): the ticked row's box pops at the
    /// timeline's pop beat, with a small ring at the coin;
    /// the session's last page adds a second ring and a crackle above the
    /// card.
    static func task(box: CGPoint, coin: CGPoint, rowIndex: Int, pageCount: Int, isLastOfSession: Bool,
                     isLaterPage: Bool, screen: CGSize, reach: Reach = Reach()) -> FireworksScript {
        var b = Builder(seed: 0x7A5C &+ UInt64(rowIndex), screen: screen, reach: reach)
        let at = Double(DiaryCelebrationTaskTimeline(isLaterPage: isLaterPage).pop)
        var cfg = taskPopConfig(rowIndex: rowIndex, pageCount: pageCount)
        cfg.r0 = 14
        b.emblemPop(at: at, x: box.x, y: box.y, cfg)
        b.emblemPop(at: at, x: coin.x, y: coin.y,
                    .init(ring: 12, confetti: 0, speed: 0.1, size: 3, r0: 30, lifeK: 0.8, confettiK: 1, flash: 35))
        if isLastOfSession {
            b.emblemPop(at: at + 150, x: box.x, y: box.y,
                        .init(ring: 30, confetti: 0, speed: 0.2, size: 5, r0: 16, lifeK: 1.2, confettiK: 1, flash: 90))
            b.burst(at: at + 220, x: coin.x, y: coin.y - 125 * reach.scale,
                    .init(palette: Palette.mixed, count: 70, kind: .crackle, speed: 0.19, size: 4, life: 1_000, flash: 90))
        }
        return b.script
    }

    // MARK: Builder

    private struct Builder {
        var random: SplitMix
        let screen: CGSize
        let reach: Reach
        let gravity: Double
        let script = FireworksScript()

        init(seed: UInt64, screen: CGSize, reach: Reach) {
            random = SplitMix(seed: seed)
            self.screen = screen
            self.reach = reach
            gravity = DiaryFireworksPlan.gravity * reach.scale
        }

        /// A burst's place from the coin, or its share of a wide window.
        func offset(_ dx: Double, _ dy: Double, across: (x: Double, y: Double)?, from c: CGPoint) -> (dx: Double, dy: Double) {
            guard reach.acrossWindow, let across else { return (dx * reach.scale, dy * reach.scale) }
            return (across.x * screen.width - c.x, across.y * screen.height - c.y)
        }

        mutating func rnd(_ a: Double, _ b: Double) -> Double { a + random.unit * (b - a) }
        mutating func pick(_ palette: [UInt32]) -> UInt32 { palette[min(palette.count - 1, Int(random.unit * Double(palette.count)))] }

        mutating func add(_ particle: FireworkParticle) {
            script.particles.append(particle)
            if particle.splits {
                let age = particle.life * 0.55
                let at = particle.position(age: age)
                spark(at: particle.t0 + age, x: at.x, y: at.y, count: 5, palette: Palette.white, speed: 0.08,
                      life: 260, size: 4, front: particle.front)
            }
        }

        /// A burst launched by a rocket from below the screen, aimed at a
        /// point relative to the coin (`shot`).
        mutating func shot(at t: Double, coin c: CGPoint, dx: Double, dy: Double, across: (x: Double, y: Double)? = nil,
                           _ burst: Burst, duration: Double = 300) {
            let (dx, dy) = offset(dx, dy, across: across, from: c)
            let rocket = FireworkRocket(t0: t - duration, x0: c.x + dx * 0.55, y0: screen.height + 26,
                                        x1: c.x + dx, y1: c.y + dy, duration: duration)
            script.rockets.append(rocket)
            var age = 12.0
            while age < duration {
                let at = rocket.position(age: age)
                add(FireworkParticle(t0: rocket.t0 + age, x0: at.x + rnd(-2, 2), y0: at.y + rnd(0, 6),
                                     vx: rnd(-0.015, 0.015), vy: rnd(0.02, 0.07), life: rnd(260, 420), drag: 0.99,
                                     gravity: DiaryFireworksPlan.gravity * 0.25, size: 4, colour: pick(Palette.rocketTrail), trail: 0))
                age += 12
            }
            self.burst(at: t, x: c.x + dx, y: c.y + dy, burst)
        }

        mutating func burst(at t: Double, coin c: CGPoint, dx: Double, dy: Double, across: (x: Double, y: Double),
                            _ burst: Burst) {
            let place = offset(dx, dy, across: across, from: c)
            self.burst(at: t, x: c.x + place.dx, y: c.y + place.dy, burst)
        }

        mutating func burst(at t: Double, x: Double, y: Double, _ o: Burst) {
            script.flashes.append(.init(t0: t, x: x, y: y, life: 320, radius: o.flash * reach.scale, front: o.front))
            let trail = 5
            func ring(_ builder: inout Builder, count: Int, speed: Double, colour: UInt32?, size: Double, life: Double) {
                for i in 0..<count {
                    let a = Double(i) / Double(count) * 2 * .pi + builder.rnd(-0.02, 0.02)
                    let sp = speed * builder.rnd(0.96, 1.03) * builder.reach.scale
                    let particleLife = life * builder.rnd(0.85, 1.1)
                    let particleColour = colour ?? builder.pick(o.palette)
                    builder.add(FireworkParticle(t0: t, x0: x, y0: y, vx: cos(a) * sp, vy: sin(a) * sp, life: particleLife,
                                                 drag: 0.9975, gravity: builder.gravity, size: size,
                                                 colour: particleColour, trail: trail, front: o.front))
                }
            }
            switch o.kind {
            case .ring, .double:
                ring(&self, count: o.count, speed: o.speed, colour: nil, size: o.size, life: o.life)
                ring(&self, count: Int((Double(o.count) * 0.35).rounded()), speed: o.speed * 0.48, colour: 0xFFF6C2,
                     size: o.size - 1, life: o.life * 0.7)
                if o.kind == .double {
                    ring(&self, count: Int((Double(o.count) * 0.7).rounded()), speed: o.speed * 0.74, colour: nil,
                         size: o.size, life: o.life * 0.9)
                }
            case .peony, .crackle, .willow:
                for _ in 0..<o.count {
                    let a = rnd(0, 2 * .pi)
                    let willow = o.kind == .willow
                    let sp = (willow ? o.speed * sqrt(random.unit) * 0.9 : o.speed * (0.3 + 0.7 * sqrt(random.unit)))
                        * reach.scale
                    let life = (willow ? o.life * 1.25 : o.life) * rnd(0.75, 1.15)
                    let colour = pick(o.palette)
                    let crackles = o.kind == .crackle && random.unit < 0.45
                    let twinkle = o.kind == .crackle || random.unit < 0.15
                    var particle = FireworkParticle(t0: t, x0: x, y0: y, vx: cos(a) * sp, vy: sin(a) * sp, life: life,
                                                    drag: willow ? 0.9966 : 0.9975,
                                                    gravity: willow ? gravity * 0.5 : gravity,
                                                    size: o.size, colour: colour, trail: willow ? trail + 3 : trail,
                                                    twinkle: twinkle, front: o.front)
                    particle.splits = crackles
                    add(particle)
                }
            }
        }

        mutating func emblemPop(at t: Double, x: Double, y: Double, _ o: TaskPop) {
            script.flashes.append(.init(t0: t, x: x, y: y, life: 240, radius: o.flash, front: true))
            for i in 0..<o.ring {
                let a = Double(i) / Double(o.ring) * 2 * .pi
                add(FireworkParticle(t0: t, x0: x + cos(a) * o.r0, y0: y + sin(a) * o.r0,
                                     vx: cos(a) * o.speed * reach.scale, vy: sin(a) * o.speed * reach.scale,
                                     life: rnd(420, 560) * o.lifeK, drag: 0.994, gravity: gravity * 0.2, size: o.size,
                                     colour: pick(i % 2 == 1 ? Palette.gold : Palette.cream), trail: 3, front: true))
            }
            for _ in 0..<o.confetti {
                let a = -Double.pi / 2 + rnd(-1.25, 1.25)
                let s = rnd(0.12, 0.26) * o.confettiK * reach.scale
                add(FireworkParticle(t0: t, x0: x + rnd(-o.r0, o.r0) * 0.6, y0: y + rnd(-o.r0, o.r0) * 0.4,
                                     vx: cos(a) * s, vy: sin(a) * s, life: rnd(560, 760) * o.lifeK, drag: 0.996,
                                     gravity: gravity * 1.5, size: o.size + 1,
                                     colour: pick(Palette.confetti), trail: 0, confetti: true, phase: rnd(0, 6.28), front: true))
            }
        }

        mutating func spark(at t: Double, x: Double, y: Double, count: Int, palette: [UInt32], speed: Double,
                            life: Double, size: Double, front: Bool) {
            let speed = speed * reach.scale
            for _ in 0..<count {
                let a = rnd(0, 2 * .pi)
                let sp = speed * rnd(0.4, 1)
                add(FireworkParticle(t0: t, x0: x, y0: y, vx: cos(a) * sp, vy: sin(a) * sp - speed * 0.4,
                                     life: life * rnd(0.7, 1.1), drag: 0.996, gravity: gravity * 0.9,
                                     size: size, colour: pick(palette), trail: 2, front: front))
            }
        }

        /// The finale's gold rain: a spark every 6 ms across the top of the
        /// screen for `durationMS`.
        mutating func rain(at t: Double, durationMS: Double) {
            var age = 6.0
            while age <= durationMS {
                drop(at: t + age)
                age += 6
            }
        }

        /// A wide window needs more drops for rain as thick as an iPhone's.
        /// They come last and from a seed of their own, so every other spark is
        /// the same one in every window: turning an iPad moves the show and
        /// changes nothing else in it.
        mutating func thickenRain(at t: Double, durationMS: Double) {
            let share = min(3, screen.width / 390) - 1
            guard reach.scale > 1, share > 0 else { return }
            random = SplitMix(seed: 0x6A1D)
            for _ in 0..<Int(durationMS / 6 * share) { drop(at: t + rnd(0, durationMS)) }
        }

        private mutating func drop(at t: Double) {
            let scale = reach.scale
            add(FireworkParticle(t0: t, x0: rnd(8, screen.width - 8), y0: rnd(-10, 60) * scale, vx: rnd(-0.01, 0.01) * scale,
                                 vy: rnd(0.05, 0.13) * scale, life: rnd(1_500, 2_200), drag: 0.999,
                                 gravity: gravity * 0.08, size: 5, colour: pick(Palette.gold),
                                 trail: 2, twinkle: true))
        }

        /// Embers drifting up from the coin for 6 s once the show settles.
        mutating func embers(at t: Double, coin c: CGPoint) {
            let scale = reach.scale
            var age = 150.0
            while age < 6_000 {
                add(FireworkParticle(t0: t + age, x0: c.x + rnd(-70, 70) * scale, y0: c.y + rnd(0, 50) * scale,
                                     vx: rnd(-0.01, 0.01) * scale, vy: rnd(-0.05, -0.025) * scale, life: rnd(1_200, 1_800), drag: 1, gravity: 0, size: 4,
                                     colour: pick(Palette.gold), trail: 0, twinkle: true))
                age += 150
            }
        }
    }
}

/// A small deterministic generator: the same seed always draws the same
/// show, so a frozen review frame is reproducible.
struct SplitMix {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    var unit: Double {
        mutating get {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53)
        }
    }
}
