import CoreGraphics
import Foundation
import IronroadCore

/// Something the hand feels. With no duration it is a knock; with one it is a
/// rumble, which can swell or fade.
struct ForgeFeel: Equatable {
    enum Shape { case flat, swell, fade }
    var intensity: Double
    var sharpness: Double
    var duration = 0.0
    var delay = 0.0
    var shape = Shape.flat
}

enum ForgeSound: Hashable {
    case tick, whoosh, land(Int), clang(Int), coin(Int), shine, settled
}

@MainActor protocol ForgeSenses: AnyObject {
    func feel(_ feel: ForgeFeel)
    func play(_ sound: ForgeSound)
    func stop()
}

/// Where the player's things stand around the anvil, measured from the middle
/// of its face in the points of the iPhone picture the forge was drawn on.
struct ForgePlaces: Equatable {
    var skillSpot = CGPoint(x: -95, y: -358)
    var lastSkillSpot = CGPoint(x: -79, y: -354)
    var pouch = CGPoint(x: -109, y: 126)
}

/// The forge itself: what is where, moment by moment. It is stepped, so a blow
/// can stop time for a beat, slow it down, and wait for the player's finger.
/// It shows what the receipt already settled and changes nothing.
///
/// Ported from the prototype Ollie approved, and the numbers are its numbers:
/// `design/concepts/2026-12-28-forge-muscle-blows/prototype/forge.js`.
@MainActor
final class ForgeEngine: ObservableObject {
    enum Phase { case counting, ready, forging, done }

    struct Camera { var zoom = 1.0, y = 0.0, shake = 0.0, kick = 0.0, time = 0.0 }
    struct Spring { var value = 0.0, speed = 0.0 }
    struct Metal {
        var stage = 0
        var size = 0.0, alpha = 0.0
        var squash = Spring()
    }
    struct Hammer { var angle = 80.0, alpha = 0.0, speed = 0.0, x = 0.0 }
    struct Gauge { var alpha = 0.0, fill = 0.0, full = 0.0, xp = 0.0 }
    struct Pouch {
        var alpha = 0.0, pulse = 0.0
        var squash = Spring()
        var count: Int64
    }
    struct RisingCoin { var y = -1.0, radius = 20.0, tilt = 1.148, heat = 0.7, pop = 0.0 }
    struct Spark {
        var x: Double, y: Double, vx: Double, vy: Double
        var ground: Double?
        var age = 0.0
        var life: Double, size: Double
    }
    struct Puff {
        enum Kind { case hot, smoke, ember(phase: Double) }
        var kind: Kind
        var x, y, vx, vy, radius: Double
        var age = 0.0
        var life, alpha: Double
    }
    struct Nugget {
        var x, y: Double
        let x0, y0, radius, duration, side, spinSpeed: Double
        var age = 0.0, spin: Double
    }
    struct FlyingCoin {
        let x, y, duration, angle, spin, roll, side, up: Double
        let number: Int
        let value: Int64
        var age = 0.0
    }
    struct Ring { var age = 0.0; let power: Double }

    let blows: [ForgeBlow]
    let forged: Int64
    let isPreview: Bool
    var places = ForgePlaces()
    weak var senses: ForgeSenses?

    private(set) var phase = Phase.counting
    private(set) var realTime = 0.0
    private(set) var time = 0.0
    private(set) var camera = Camera()
    private(set) var room = 1.0
    private(set) var light = 0.0
    private(set) var flash = 0.0
    private(set) var metal = Metal()
    private(set) var hammer = Hammer()
    private(set) var gauge: Gauge
    private(set) var pouch: Pouch
    private(set) var rising: RisingCoin?
    private(set) var sparks: [Spark] = []
    private(set) var puffs: [Puff] = []
    private(set) var nuggets: [Nugget] = []
    private(set) var coins: [FlyingCoin] = []
    private(set) var rings: [Ring] = []
    /// The XP counting up before the forge starts, from 0 to 1.
    private(set) var counted = 0.0
    private(set) var effortAlpha = 1.0
    private(set) var rowAlpha = 0.0
    private(set) var skillAlpha = 1.0
    private(set) var resultAlpha = 0.0
    private(set) var resultPulse = 0.0
    private(set) var shownForged: Int64 = 0
    /// The blow being struck, when it began, and when it landed.
    private(set) var current: (blow: Int, began: Double, struck: Double?)?
    private(set) var strikes = 0
    private(set) var asksToHold = false
    private(set) var hasStruck = false
    var isHeld: Bool { pressed && asksToHold }
    var isStopped: Bool { stopLeft > 0 }

    private var pressed = false
    private var hurries = false
    private var held = 0.0
    private var nextHoldFeel = 0.0
    private var stepLength = 0.0
    private var slowness = 1.0
    private var stopLeft = 0.0
    private var landed = false
    private var recoiled = false
    private var pourSize = 0.0
    private var ticks = -1
    private var tracks: [Track] = []
    private var seed: UInt32 = 77
    private var lastDate: Date?

    /// - Parameter startsAtFirstBlow: the XP was counted on the page before, so it is not counted again.
    init(blows: [ForgeBlow], receipt: KineticsForgeReceipt, isPreview: Bool = false, startsAtFirstBlow: Bool = false) {
        self.blows = blows
        self.forged = receipt.forged
        self.isPreview = isPreview
        gauge = Gauge(fill: Double(receipt.remainderBefore) / Double(Kinetics.unitsPerCoin),
                      xp: Double(receipt.remainderBefore) / Double(Kinetics.unitsPerXP))
        pouch = Pouch(count: receipt.balanceAfter - receipt.forged)
        if startsAtFirstBlow {
            effortAlpha = 0
            phase = .ready
        } else {
            run(countUp())
        }
    }

    // MARK: The clock

    /// Time the app spends in the background is time the forge did not run.
    func pause() {
        lastDate = nil
        pressed = false
        senses?.stop()
    }

    func advance(to date: Date) {
        defer { lastDate = max(date, lastDate ?? date) }
        guard let lastDate, date > lastDate else { return }
        advance(by: min(0.25, date.timeIntervalSince(lastDate)))
    }

    func advance(by seconds: Double) {
        let steps = max(1, Int((seconds * 50).rounded(.up)))
        for _ in 0..<steps { step(seconds / Double(steps)) }
    }

    /// The forge as it stands this long after it opened, with the button pressed
    /// at three seconds.
    func show(at moment: Double) {
        while realTime < moment {
            if phase == .ready, realTime >= 3 { begin() }
            step(1.0 / 60)
        }
    }

    // MARK: What the player does

    func begin() {
        guard phase == .counting || phase == .ready else { return }
        tracks = []
        counted = 1
        phase = .forging
        run(performance())
    }

    func press() {
        guard phase == .forging else { return }
        pressed = true
        hurries = (current?.blow ?? 0) < blows.count - 1
    }

    func release() { pressed = false }

    // MARK: The performance

    private func countUp() -> [ForgeStep] {
        [.wait(0.25), .tween(1.7) { _ in { forge, p in
            forge.counted = ease(p)
            let tick = Int(p * 22)
            guard tick != forge.ticks else { return }
            forge.ticks = tick
            forge.senses?.play(.tick)
            if tick.isMultiple(of: 2) { forge.feel(0.18 + 0.012 * Double(tick), 0.75) }
        } }, .act { $0.phase = .ready }]
    }

    private func performance() -> [ForgeStep] {
        var steps: [ForgeStep] = [.act { forge in
            forge.feel(0.4, 0.3)
            forge.feel(0.22, 0.1, for: 0.55, after: 0.02, .swell)
            forge.hammer.angle = 62
            forge.hammer.x = 60
            forge.run([.wait(0.2), .tween(0.45) { _ in { forge, p in
                forge.hammer.alpha = 1
                forge.hammer.angle = mix(62, 32, ease(p))
                forge.hammer.x = 60 * (1 - ease(p))
            } }])
        }, .tween(0.65) { _ in { forge, p in
            let e = ease(p)
            forge.effortAlpha = 1 - e
            forge.camera.zoom = mix(1, 1.3, e)
            forge.camera.y = 10 * e
            forge.room = mix(1, 0.66, e)
            forge.pouch.alpha = ease((p - 0.3) / 0.7)
            forge.rowAlpha = e
            forge.gauge.alpha = e
        } }]
        for index in blows.indices { steps += index == blows.count - 1 ? lastBlow(index) : blow(index) }
        return steps + ending()
    }

    /// A workout of very many skills moves along faster, so that it never drags.
    private var pace: Double { min(1, 8 / Double(max(1, blows.count - 1))) }

    private func arrive(_ index: Int, isLast: Bool, duration: Double) -> ForgeStep {
        .act { forge in
            forge.current = (index, forge.time, nil)
            forge.hurries = false
            forge.landed = false
            guard !isLast else { return }
            forge.throwNugget(index, from: forge.places.skillSpot, duration: duration)
        }
    }

    private func blow(_ index: Int) -> [ForgeStep] {
        let blow = blows[index], strength = blow.strength, pace = pace
        return [
            arrive(index, isLast: false, duration: 0.21 * pace),
            raise(28 + strength * 12, 0.15 * pace),
            .until { $0.landed },
            swing(0.105, power: 0.3 + strength * 0.7),
            .act { forge in
                forge.strike(min(0.85, max(0.4, 0.34 + strength * 0.62)), stage: 1)
                forge.recoiled = false
                forge.run(ForgeEngine.recoil(23, 0.17 * pace) + [.act { $0.recoiled = true }])
            }
        ] + pour(blow, isLast: false, pace: pace) + [
            .until { forge in
                forge.recoiled && (forge.hurries || !forge.coins.contains { $0.age < $0.duration * 0.45 })
            },
            .wait(0.02)
        ]
    }

    /// The biggest skill: a slow lift, a strain the player can hold, and a full blow.
    private func lastBlow(_ index: Int) -> [ForgeStep] {
        let blow = blows[index], strength = blow.strength, strain = mix(0.65, 1, strength)
        return [
            arrive(index, isLast: true, duration: 0),
            .act { $0.run([.tween(0.5) { _ in { forge, p in
                forge.room = mix(0.66, 0.36, ease(p))
                forge.camera.zoom = mix(1.3, 1.46, ease(p))
                forge.camera.y = mix(10, 22, ease(p))
            } }]) },
            .wait(0.18),
            .act { $0.throwNugget(index, from: $0.places.lastSkillSpot, duration: 0.46) },
            raise(30, 0.34),
            .act { forge in
                forge.asksToHold = true
                forge.held = 0
                forge.feel(0.68, 0.18, for: strain - 0.1, after: 0.1, .swell)
                var at = 0.12
                while at < strain - 0.03 {
                    forge.feel(0.16 + 0.3 * at / strain, 0.35, after: at)
                    at += mix(0.2, 0.075, at / strain)
                }
            },
            .tween(strain) { _ in { forge, p in
                forge.hammer.angle = mix(30, 45, easeOut(p)) + sin(forge.realTime * 83) * 0.9 * p * p
                forge.camera.shake = max(forge.camera.shake, 1.9 * p * p)
                forge.room = min(forge.room, mix(0.5, 0.3, p))
                forge.light = max(forge.light, 0.45 + 0.35 * p)
            } },
            .until { $0.strikesNow() },
            .act { $0.asksToHold = false },
            .until { $0.landed },
            // The stillness before it falls is what makes it feel heavy.
            .wait(0.1),
            swing(0.13, power: 0.3 + strength * 0.7),
            .act { forge in
                forge.strike(mix(0.7, 1.15, strength), stage: 2)
                forge.slowness = 0.35
            },
            .wait(0.12),
            .act { $0.slowness = 1 },
            .wait(0.14),
            .act { $0.run(ForgeEngine.recoil(36, 0.4)) }
        ] + pour(blow, isLast: true, pace: 1)
    }

    /// Whether the last blow falls now. A finger on the screen holds it up, for
    /// two and a half seconds at most.
    private func strikesNow() -> Bool {
        guard pressed, held < 2.5 else { return true }
        held += stepLength
        if realTime >= nextHoldFeel {
            nextHoldFeel = realTime + 0.1
            feel(min(0.85, 0.62 + held * 0.1), 0.2, for: 0.11)
            feel(min(0.6, 0.4 + held * 0.08), 0.4)
        }
        hammer.angle = 45 + sin(realTime * 83) * (0.9 + held * 0.35)
        camera.shake = max(camera.shake, 1.9 + held * 0.7)
        return false
    }

    /// The effort runs along the channel. A coin is made only when it is full.
    private func pour(_ blow: ForgeBlow, isLast: Bool, pace: Double) -> [ForgeStep] {
        let whole = Double(Kinetics.unitsPerCoin)
        let lengths = blow.fills.map { (isLast ? 0.06 : 0.08) + (isLast ? 0.07 : 0.2) * Double($0.to - $0.from) / whole }
        // However much was earned, no pour takes longer than this.
        let hurry = min(1, (isLast ? 1.2 : 0.5) * pace / max(0.001, lengths.reduce(0, +)))
        let total = Double(max(1, blow.fills.reduce(0) { $0 + $1.to - $1.from }))
        let lastMade = blow.fills.lastIndex { $0.coins > 0 }
        var poured = 0.0
        var steps: [ForgeStep] = [.act { $0.pourSize = $0.metal.size }]
        for (index, fill) in blow.fills.enumerated() {
            let before = poured, amount = Double(fill.to - fill.from)
            poured += amount
            steps.append(.tween(lengths[index] * hurry) { _ in { forge, p in
                let units = mix(Double(fill.from), Double(fill.to), p)
                forge.gauge.fill = units / whole
                forge.gauge.xp = units / Double(Kinetics.unitsPerXP)
                forge.metal.size = forge.pourSize * (1 - 0.9 * (before + amount * p) / total)
            } })
            guard fill.coins > 0 else { continue }
            // The last coin of all does not fly. It rises.
            let rises = isLast && index == lastMade
            steps.append(.act { forge in
                forge.gauge.full = 1
                forge.gauge.fill = 0
                forge.gauge.xp = 0
                if !rises { forge.throwCoin(worth: fill.coins, number: index + forge.strikes) }
            })
        }
        return steps + [.tween(0.1) { _ in { forge, p in forge.metal.alpha = 1 - p } }, .act { $0.metal.size = 0 }]
    }

    private func ending() -> [ForgeStep] {
        let risingCoins = blows.last?.fills.last { $0.coins > 0 }?.coins ?? 0, forged = forged
        return [
            .act { $0.run([.tween(0.5) { forge in
                let angle = forge.hammer.angle
                return { forge, p in
                    forge.hammer.angle = mix(angle, 64, ease(p))
                    forge.hammer.x = 130 * ease(p)
                    forge.hammer.alpha = 1 - ease((p - 0.7) / 0.3)
                }
            }]) },
            .until { $0.coins.isEmpty },
            .act { forge in
                forge.shownForged = forged
                if risingCoins > 0 {
                    forge.rising = RisingCoin()
                    forge.senses?.play(.shine)
                    forge.feel(0.42, 0.45, for: 0.55, after: 0.14, .swell)
                    forge.feel(0.62, 0.7, after: 0.74)
                    forge.feel(0.95, 0.55, after: 0.86)
                    forge.feel(0.3, 0.3, for: 0.5, after: 0.88, .fade)
                } else {
                    // Nothing is lost, and the hand is told so softly.
                    forge.feel(0.3, 0.15, for: 0.6, after: 0.05, .swell)
                    forge.feel(0.4, 0.2, after: 0.68)
                }
            },
            .tween(0.75) { forge in
                let zoom = forge.camera.zoom, y = forge.camera.y, room = forge.room
                return { forge, p in
                    let e = ease(p)
                    forge.resultAlpha = e
                    forge.rowAlpha = 1 - e
                    forge.skillAlpha = 1 - e
                    forge.camera.zoom = mix(zoom, 1.16, e)
                    forge.camera.y = mix(y, -34, e)
                    forge.room = mix(room, 0.8, e)
                    forge.rising?.y = mix(-1, -158, easeOut(p))
                    forge.rising?.radius = mix(20, 60, e)
                    forge.rising?.tilt = mix(1.148, .pi * 2, e)
                    forge.rising?.heat = mix(0.7, 0.12, e)
                }
            },
            .act { forge in
                forge.current = nil
                // It is counted as it arrives.
                guard risingCoins > 0 else { return }
                forge.rising?.pop = 1
                forge.pouch.count += risingCoins
                forge.pouch.pulse = 1
                forge.resultPulse = 1
                forge.senses?.play(.coin(6))
            },
            .wait(0.1),
            .act { $0.senses?.play(.settled) },
            .tween(0.6) { _ in { forge, p in forge.light = mix(0.55, 0.32, p) } },
            .act { $0.phase = .done }
        ]
    }

    // MARK: Its parts

    private func raise(_ angle: Double, _ duration: Double) -> ForgeStep {
        .tween(duration) { forge in
            let from = forge.hammer.angle
            forge.hammer.alpha = 1
            return { forge, p in forge.hammer.angle = mix(from, angle, ease(p)) }
        }
    }

    private func swing(_ duration: Double, power: Double) -> ForgeStep {
        .tween(duration) { forge in
            let from = forge.hammer.angle
            forge.senses?.play(.whoosh)
            return { forge, p in forge.hammer.angle = from * (1 - pow(p, 2.7)) }
        }
    }

    private static func recoil(_ angle: Double, _ duration: Double) -> [ForgeStep] {
        [.wait(0.05), .tween(duration) { _ in { forge, p in forge.hammer.angle = angle * easeOut(p) } }]
    }

    private func throwNugget(_ index: Int, from place: CGPoint, duration: Double) {
        let strength = blows[index].strength
        let x = place.x / camera.zoom, y = (place.y - 8 - camera.y) / camera.zoom
        nuggets.append(Nugget(x: x, y: y, x0: x, y0: y, radius: mix(9, 25, strength), duration: duration,
                              side: 8 + random() * 14, spinSpeed: (random() - 0.5) * 9, spin: random() * 6))
    }

    private func land() {
        guard let current else { return }
        let strength = blows[current.blow].strength
        landed = true
        metal.alpha = 1
        metal.squash = Spring(value: -0.16 - 0.16 * strength)
        metal.stage = 0
        metal.size = min(1.06, 0.5 + strength * 0.62)
        light = max(light, 0.45 + 0.5 * strength)
        camera.shake = max(camera.shake, 1.2 + strength * 2.5)
        throwSparks(10 + Int(strength * 26), 0.42 + 0.3 * strength, y: -8)
        senses?.play(.land(Int(strength * 3)))
        feel(0.22 + 0.3 * strength, 0.12)
    }

    private func strike(_ power: Double, stage: Int) {
        // The picture still follows the XP. Sound and touch build together even
        // when the skills paid the same, with the full impact saved for the finish.
        let last = strikes == blows.count - 1
        let progress = Double(strikes) / Double(max(1, blows.count - 1))
        let weight = last ? 1 : 0.85 * progress + 0.15 * blows[strikes].strength
        senses?.play(.clang(last ? 4 : min(3, Int(weight * 5))))
        feelBlow(weight, last: last)
        flash = power
        light = 0.9 + power * 0.9
        camera.shake = 3 + power * 9
        camera.kick = 0.035 + 0.05 * power
        metal.squash = Spring(value: -0.34 * power)
        metal.stage = stage
        throwSparks(Int(50 + power * 170), 0.62 + power * 0.8, y: -2)
        rings.append(Ring(power: power))
        // Everything stops for a beat, as a camera would remember it.
        stopLeft = 0.045 + 0.06 * power
        hasStruck = true
        strikes += 1
        current?.struck = time
        for _ in 0..<Int(5 + power * 8) {
            puffs.append(Puff(kind: .smoke, x: (random() - 0.5) * 90, y: 4 + random() * 8,
                              vx: (random() - 0.5) * 150 * power, vy: -8 - random() * 18,
                              radius: 12 + random() * 20, life: 0.7 + random() * 0.7, alpha: 0.5))
        }
    }

    private func throwSparks(_ count: Int, _ speed: Double, y: Double) {
        for _ in 0..<count {
            let side = random() < 0.5 ? -1.0 : 1.0, angle = pow(random(), 1.7) * 1.35 + 0.04
            let v = (150 + pow(random(), 2) * 620) * speed, depth = random() - 0.5
            sparks.append(Spark(x: side * random() * 30, y: y + depth * 14, vx: side * cos(angle) * v, vy: -sin(angle) * v,
                                ground: depth * 50 + 4, life: 0.35 + random() * 0.95 * min(1.1, speed),
                                size: random() < 0.2 ? 2 : 1.25))
        }
    }

    private func throwCoin(worth value: Int64, number: Int) {
        coins.append(FlyingCoin(x: (random() - 0.5) * 18, y: -8, duration: 0.56, angle: random() * 6,
                                spin: 11 + random() * 8, roll: (random() - 0.5) * 0.9, side: (random() - 0.5) * 150,
                                up: 150 + random() * 90, number: number, value: value))
    }

    private func bank(_ coin: FlyingCoin) {
        pouch.count += coin.value
        pouch.squash = Spring(value: -0.12)
        pouch.pulse = 1
        shownForged += coin.value
        senses?.play(.coin(Int(shownForged % 14)))
        feel(min(0.78, 0.42 + 0.03 * Double(shownForged)), 1)
        let x = places.pouch.x / camera.zoom, y = (places.pouch.y - 50 - camera.y) / camera.zoom
        for _ in 0..<7 {
            sparks.append(Spark(x: x + (random() - 0.5) * 16, y: y, vx: (random() - 0.5) * 150, vy: -60 - random() * 130,
                                ground: nil, life: 0.25 + random() * 0.3, size: 1.25))
        }
    }

    // MARK: What the hand feels

    private func feel(_ intensity: Double, _ sharpness: Double, for duration: Double = 0, after delay: Double = 0,
                      _ shape: ForgeFeel.Shape = .flat) {
        senses?.feel(ForgeFeel(intensity: min(1, intensity), sharpness: sharpness, duration: duration, delay: delay, shape: shape))
    }

    /// A heavy tap at contact, then the vibration through the anvil. The
    /// last blow has a second knock and a longer, softer aftershock.
    private func feelBlow(_ weight: Double, last: Bool) {
        feel(mix(0.66, 1, weight), 0.35)
        feel(mix(0.65, 1, weight), 0.08, for: mix(0.16, 0.46, weight), after: 0.012, .fade)
        if last {
            feel(0.9, 0.25, after: 0.065)
            feel(0.5, 0.06, for: 0.85, after: 0.12, .fade)
        }
    }

    // MARK: One step

    private func step(_ seconds: Double) {
        let frames = Int((realTime + seconds) * 60) - Int(realTime * 60)
        realTime += seconds
        stepLength = seconds
        if stopLeft > 0 {
            stopLeft -= seconds
            camera.time += seconds
            return
        }
        let d = seconds * slowness * (hurries ? 2 : 1)
        time += d
        let angle = hammer.angle
        var index = 0
        while index < tracks.count {
            tracks[index].advance(self)
            index += 1
        }
        tracks.removeAll(where: \.isFinished)
        hammer.speed = (angle - hammer.angle) / (seconds * 60)

        var floor = phase == .forging ? 0.42 * metal.alpha * metal.size : 0
        if rising != nil { floor = 0.6 }
        light = max(floor, light - d * (light > 1 ? 3.4 : 1.5))
        flash = max(0, flash - d * 7)
        camera.shake *= pow(0.0009, d)
        camera.kick *= pow(0.0016, d)
        camera.time += d
        settle(&metal.squash, 900, 26, d)
        settle(&pouch.squash, 520, 15, d)
        if let pop = rising?.pop { rising?.pop = max(0, pop - d * 2.2) }
        pouch.pulse = max(0, pouch.pulse - d * 4)
        resultPulse = max(0, resultPulse - d * 4.5)
        gauge.full = max(0, gauge.full - d * 4)
        moveSparks(d)
        moveNuggets(d, frames: frames)
        for index in puffs.indices {
            puffs[index].age += d
            puffs[index].x += puffs[index].vx * d
            puffs[index].y += puffs[index].vy * d
            puffs[index].vx *= 1 - 1.6 * d
        }
        puffs.removeAll { $0.age > $0.life }
        for index in rings.indices { rings[index].age += d }
        rings.removeAll { $0.age > 0.5 }
        for index in coins.indices { coins[index].age += d }
        for coin in coins where coin.age >= coin.duration { bank(coin) }
        coins.removeAll { $0.age >= $0.duration }
        // Embers drift up out of the dark.
        if random() < d * 9 {
            puffs.append(Puff(kind: .ember(phase: random() * 6), x: (random() - 0.5) * 300, y: 60 + random() * 120,
                              vx: (random() - 0.5) * 18, vy: -26 - random() * 34, radius: 1 + random() * 0.8,
                              life: 3 + random() * 3, alpha: 0.8))
        }
    }

    private func settle(_ spring: inout Spring, _ stiffness: Double, _ drag: Double, _ d: Double) {
        spring.speed += (-spring.value * stiffness - spring.speed * drag) * d
        spring.value += spring.speed * d
    }

    private func moveSparks(_ d: Double) {
        for index in sparks.indices {
            var spark = sparks[index]
            spark.age += d
            spark.vy += 900 * d
            spark.vx *= 1 - 1.3 * d
            spark.x += spark.vx * d
            spark.y += spark.vy * d
            // They bounce on the anvil's face and fall past its edge.
            if let ground = spark.ground, abs(spark.x) < 104, spark.y > ground, spark.vy > 0, spark.y < ground + 30 {
                spark.y = ground
                spark.vy *= -0.38
                spark.vx *= 0.7
            }
            sparks[index] = spark
        }
        sparks.removeAll { $0.age > $0.life }
    }

    private func moveNuggets(_ d: Double, frames: Int) {
        var landings = 0
        for index in nuggets.indices {
            var nugget = nuggets[index]
            nugget.age += d
            let u = min(1, nugget.age / nugget.duration), fall = u * u * (1.7 - 0.7 * u)
            nugget.x = mix(nugget.x0, 0, ease(u)) + sin(u * .pi) * nugget.side
            nugget.y = mix(nugget.y0, -14, fall) - sin(u * .pi) * 16
            nugget.spin += nugget.spinSpeed * d
            nuggets[index] = nugget
            for _ in 0..<(2 * frames) {
                puffs.append(Puff(kind: .hot, x: nugget.x + (random() - 0.5) * nugget.radius * 0.8,
                                  y: nugget.y + (random() - 0.5) * nugget.radius * 0.8, vx: (random() - 0.5) * 18,
                                  vy: -20 * random(), radius: nugget.radius * (0.75 + random() * 0.55),
                                  life: 0.22 + random() * 0.24, alpha: 0.62))
            }
            for _ in 0..<frames where random() < 0.7 {
                sparks.append(Spark(x: nugget.x, y: nugget.y, vx: (random() - 0.5) * 90, vy: -30 - random() * 80,
                                    ground: 6, life: 0.25 + random() * 0.4, size: 1.25))
            }
            if u >= 1 { landings += 1 }
        }
        nuggets.removeAll { $0.age >= $0.duration }
        for _ in 0..<landings { land() }
    }

    private func run(_ steps: [ForgeStep]) {
        let track = Track(steps)
        tracks.append(track)
        track.advance(self)
    }

    /// The same sparks every time, so that a moment can be photographed twice.
    private func random() -> Double {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Double(seed) / 4_294_967_296
    }

    private final class Track {
        private var steps: ArraySlice<ForgeStep>
        private var current: ((ForgeEngine, Double) -> Bool)?
        private var began = 0.0
        private(set) var isFinished = false

        init(_ steps: [ForgeStep]) { self.steps = steps[...] }

        @MainActor func advance(_ forge: ForgeEngine) {
            while !isFinished {
                if current == nil {
                    guard let next = steps.popFirst() else { isFinished = true; return }
                    began = forge.time
                    current = next.begin(forge)
                }
                guard let current, current(forge, forge.time - began) else { return }
                self.current = nil
            }
        }
    }
}

/// One line of the performance. Each waits for the one before it, in the
/// forge's own time, so a blow that stops the hammer stops everything.
@MainActor
struct ForgeStep {
    /// Called once when it is reached; what it returns is asked every step
    /// whether it has finished.
    let begin: (ForgeEngine) -> (ForgeEngine, Double) -> Bool

    static func wait(_ seconds: Double) -> Self { .init { _ in { _, elapsed in elapsed >= seconds } } }
    static func act(_ action: @escaping (ForgeEngine) -> Void) -> Self {
        .init { action($0); return { _, _ in true } }
    }
    static func until(_ condition: @escaping (ForgeEngine) -> Bool) -> Self { .init { _ in { forge, _ in condition(forge) } } }
    static func tween(_ seconds: Double, _ make: @escaping (ForgeEngine) -> (ForgeEngine, Double) -> Void) -> Self {
        .init { forge in
            let move = make(forge)
            return { forge, elapsed in
                let p = min(1, max(0, elapsed / max(0.0001, seconds)))
                move(forge, p)
                return p >= 1
            }
        }
    }
}

func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }
func ease(_ value: Double) -> Double { let p = min(1, max(0, value)); return p * p * (3 - 2 * p) }
func easeOut(_ value: Double) -> Double { 1 - pow(1 - min(1, max(0, value)), 3) }
