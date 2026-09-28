import SwiftUI

/// One rocket burst, timed against the same celebration clock as the
/// haptics (DESIGN.md §3 beat sheets, §1 "Layering"). Square particles on a
/// pixel grid, `.plusLighter` blended, no per-particle blur, matching the
/// forge and the casket's own particle style.
struct DiaryFireworksBurst: Identifiable, Equatable {
    enum Shape: Equatable { case ring, doubleRing, peony, crackle, willow, rain }

    let id: Int
    let atMS: Int
    let dx: CGFloat
    let dy: CGFloat
    let shape: Shape
    let particleCount: Int
    let color: Color
    let lifeMS: Int
    let particleSize: CGFloat
}

/// DESIGN.md "What a native SwiftUI build needs — Particles": one
/// `TimelineView(.animation)` driving a `Canvas`, every particle's position
/// a function of elapsed time and a fixed seed, so pausing is free and a
/// fixed `previewTime` renders any instant for review screenshots. Halves
/// particle counts and trail length in Low Power Mode (DESIGN.md's own
/// "Budget and older phones").
struct DiaryFireworksView: View {
    let bursts: [DiaryFireworksBurst]
    /// Center the bursts aim at/from, in this view's own coordinate space.
    var anchor: CGPoint
    var previewElapsedMS: Int? = nil
    @Environment(\.scenePhase) private var scenePhase
    @State private var began: Date?

    /// Halves the particle budget in Low Power Mode (DESIGN.md "Budget and
    /// older phones"). Trails are not drawn per particle — each particle is
    /// one 4–6 pt square, matching the forge's own no-blur, no-trail style
    /// closely enough for a first version; a trailed look is future work.
    private var budgetScale: Double { ProcessInfo.processInfo.isLowPowerModeEnabled ? 0.5 : 1 }

    private func elapsed(now: Date) -> Int {
        if let previewElapsedMS { return previewElapsedMS }
        guard let began else { return 0 }
        return max(0, Int(now.timeIntervalSince(began) * 1000))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: scenePhase != .active)) { context in
            let now = elapsed(now: context.date)
            Canvas { canvas, _ in
                for burst in bursts {
                    let age = now - burst.atMS
                    guard age >= 0, age <= burst.lifeMS else { continue }
                    draw(burst: burst, ageMS: age, into: &canvas)
                }
            }
            .blendMode(.plusLighter)
        }
        .onAppear { if began == nil { began = Date() } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(burst: DiaryFireworksBurst, ageMS: Int, into canvas: inout GraphicsContext) {
        let progress = Double(ageMS) / Double(burst.lifeMS)
        let count = max(4, Int(Double(burst.particleCount) * budgetScale))
        let originX = Double(anchor.x + burst.dx)
        let originY = Double(anchor.y + burst.dy)
        let fade = 1 - progress
        canvas.opacity = min(1, fade * 1.4)
        for index in 0..<count {
            let seed = Double(index)
            let angle = angle(for: burst.shape, index: index, count: count, seed: seed)
            let speed = speed(for: burst.shape, seed: seed)
            let gravity = burst.shape == .peony || burst.shape == .willow ? progress * progress * 34 : 0
            let travel = burst.shape == .rain ? progress : easedOut(progress)
            let radius = speed * travel * 70
            var x = originX + cos(angle) * radius
            var y = originY + sin(angle) * radius + gravity
            if burst.shape == .rain {
                x = originX + (seed.truncatingRemainder(dividingBy: 140) - 70)
                y = originY - 90 + progress * 220
            }
            let point = CGPoint(x: CGFloat(x), y: CGFloat(y))
            let flicker = burst.shape == .crackle ? (0.6 + 0.4 * sin(seed * 13 + Double(ageMS) / 40)) : 1
            canvas.fill(
                Path(CGRect(x: point.x - burst.particleSize / 2, y: point.y - burst.particleSize / 2,
                           width: burst.particleSize, height: burst.particleSize)),
                with: .color(burst.color.opacity(flicker)))
        }
    }

    private func angle(for shape: DiaryFireworksBurst.Shape, index: Int, count: Int, seed: Double) -> Double {
        switch shape {
        case .ring, .doubleRing: 2 * .pi * Double(index) / Double(max(1, count))
        case .peony, .willow: 2 * .pi * Double(index) / Double(max(1, count)) + sin(seed) * 0.15
        case .crackle: (seed * 2.399963).truncatingRemainder(dividingBy: 2 * .pi)
        case .rain: 0
        }
    }

    private func speed(for shape: DiaryFireworksBurst.Shape, seed: Double) -> Double {
        switch shape {
        case .ring: 1
        case .doubleRing: seed.truncatingRemainder(dividingBy: 2) < 1 ? 1 : 0.6
        case .peony, .willow: 0.7 + (seed.truncatingRemainder(dividingBy: 5)) / 10
        case .crackle: 0.4 + (seed.truncatingRemainder(dividingBy: 7)) / 10
        case .rain: 1
        }
    }

    private func easedOut(_ t: Double) -> Double { 1 - pow(1 - min(1, max(0, t)), 2) }
}
