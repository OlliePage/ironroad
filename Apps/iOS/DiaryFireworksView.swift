import SwiftUI

/// Draws one layer of a `FireworksScript` at an instant on the celebration
/// clock, exactly as the prototype's `drawLayer` does: square sparks on a
/// 2 pt grid, each opening as a white core frame, then its palette colour
/// with a bright centre while young; fading trails of earlier positions;
/// flickering twinkles; flipping confetti; burst flashes as radial
/// gradients; and white rocket heads. Everything is blended additively
/// (`.plusLighter`, the canvas `lighter` mode). No per-particle blur.
///
/// DESIGN.md §1 "Layering": the back layer sits above the dim and behind
/// the celebration's text; the front layer carries only the task-card pops.
/// The parent's single `TimelineView` supplies `elapsedMS`, so this view
/// owns no clock of its own.
struct DiaryFireworksLayer: View {
    let script: FireworksScript
    let elapsedMS: Double
    let front: Bool

    /// Low Power Mode draws every other spark and shorter trails
    /// (DESIGN.md "Budget and older phones").
    private var lowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    var body: some View {
        Canvas { context, _ in
            draw(into: &context)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func snap(_ v: Double) -> Double { (v / 2).rounded() * 2 }

    /// Buckets every square by colour and quantised alpha so a 2,000-spark
    /// finale is a hundred-odd fills rather than ten thousand.
    private struct BucketKey: Hashable { let colour: UInt32; let alpha: Int }
    private static let alphaLevels = 20.0

    private func draw(into context: inout GraphicsContext) {
        let now = elapsedMS
        guard now >= 0 else { return }
        context.blendMode = .plusLighter

        for flash in script.flashes where flash.front == front {
            let age = now - flash.t0
            guard age >= 0, age <= flash.life else { continue }
            let t = age / flash.life
            let a = pow(1 - t, 1.5) * 0.9
            let r = flash.radius * (0.55 + 0.45 * t)
            let centre = CGPoint(x: flash.x, y: flash.y)
            let gradient = Gradient(stops: [
                .init(color: Color(.sRGB, red: 1, green: 1, blue: 240 / 255, opacity: a), location: 0),
                .init(color: Color(.sRGB, red: 1, green: 220 / 255, blue: 120 / 255, opacity: a * 0.7), location: 0.25),
                .init(color: Color(.sRGB, red: 1, green: 160 / 255, blue: 40 / 255, opacity: a * 0.25), location: 0.6),
                .init(color: Color(.sRGB, red: 1, green: 140 / 255, blue: 30 / 255, opacity: 0), location: 1)
            ])
            context.fill(Path(CGRect(x: flash.x - r, y: flash.y - r, width: r * 2, height: r * 2)),
                         with: .radialGradient(gradient, center: centre, startRadius: 0, endRadius: r))
        }

        var buckets: [BucketKey: Path] = [:]
        func square(_ x: Double, _ y: Double, _ w: Double, _ h: Double, colour: UInt32, alpha: Double) {
            let level = Int((alpha * Self.alphaLevels).rounded())
            guard level > 0 else { return }
            buckets[BucketKey(colour: colour, alpha: level), default: Path()]
                .addRect(CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
        }

        let frame = Int(now / 16)
        for (index, p) in script.particles.enumerated() where p.front == front {
            if lowPower, index % 2 == 1 { continue }
            let age = now - p.t0
            guard age >= 0, age < p.life else { continue }
            let t = age / p.life
            var a = t < 0.7 ? 1 : 1 - (t - 0.7) / 0.3
            if p.twinkle, t > 0.35, Self.hash(index, frame) < 0.4 { a *= 0.25 }
            let s = p.size
            let trailCount = lowPower ? min(p.trail, 3) : p.trail
            if trailCount >= 2 {
                var points: [(Double, Double)] = []
                var j = trailCount
                while j >= 1 {
                    let trailAge = age - 16 * Double(j)
                    if trailAge >= 0 { points.append(p.position(age: trailAge)) }
                    j -= 1
                }
                if points.count >= 2 {
                    let ts = max(2, s - 2)
                    for (k, point) in points.enumerated() {
                        let trailAlpha = a * (0.12 + 0.5 * Double(k + 1) / Double(points.count))
                        square(Self.snap(point.0), Self.snap(point.1), ts, ts, colour: p.colour, alpha: trailAlpha)
                    }
                }
            }
            var (x, y) = p.position(age: age)
            if p.confetti {
                x += sin(age / 80 + p.phase) * 3
                let flip = sin(age / 60 + p.phase) > 0
                square(Self.snap(x), Self.snap(y), flip ? s : s - 3, flip ? s - 3 : s, colour: p.colour, alpha: a)
                continue
            }
            if t < 0.12 {
                square(Self.snap(x), Self.snap(y), s + 2, s + 2, colour: 0xFFFFFF, alpha: a)
                continue
            }
            square(Self.snap(x), Self.snap(y), s, s, colour: p.colour, alpha: a)
            if t < 0.5, s >= 5 { square(Self.snap(x), Self.snap(y), 2, 2, colour: 0xFFFBE6, alpha: a) }
        }

        if !front {
            for rocket in script.rockets {
                let age = now - rocket.t0
                guard age >= 0, age < rocket.duration else { continue }
                let (x, y) = rocket.position(age: age)
                square(Self.snap(x), Self.snap(y), 4, 10, colour: 0xFFFFFF, alpha: 1)
            }
        }

        for (key, path) in buckets {
            var layer = context
            layer.opacity = Double(key.alpha) / Self.alphaLevels
            layer.fill(path, with: .color(Color(celebrationHex: key.colour)))
        }
    }

    /// Stable per-spark, per-frame noise for the twinkle.
    private static func hash(_ index: Int, _ frame: Int) -> Double {
        var z = UInt64(truncatingIfNeeded: index &* 0x9E37_79B1 &+ frame &* 0x85EB_CA77)
        z = (z ^ (z >> 16)) &* 0x7FEB_352D
        z = (z ^ (z >> 15)) &* 0x846C_A68B
        z ^= z >> 16
        return Double(z & 0xFFFF) / 65_536
    }
}
