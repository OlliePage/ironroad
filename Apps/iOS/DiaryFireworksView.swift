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
    /// Set once every burst has finished, so the `TimelineView` stops
    /// ticking for the rest of the celebration's settled tail — reward
    /// slot, Claim now — instead of redrawing an empty `Canvas` at 60 fps
    /// (coordinator review 28 Sep, should-fix 9: "pause everything after
    /// the finale settles").
    @State private var finished = false

    /// Halves the particle budget in Low Power Mode (DESIGN.md "Budget and
    /// older phones"). Trails are not drawn per particle — each particle is
    /// one 4–6 pt square, matching the forge's own no-blur, no-trail style
    /// closely enough for a first version; a trailed look is future work.
    private var budgetScale: Double { ProcessInfo.processInfo.isLowPowerModeEnabled ? 0.5 : 1 }

    private var finishedAtMS: Int { bursts.map { $0.atMS + $0.lifeMS }.max() ?? 0 }

    private func elapsed(now: Date) -> Int {
        if let previewElapsedMS { return previewElapsedMS }
        guard let began else { return 0 }
        return max(0, Int(now.timeIntervalSince(began) * 1000))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: scenePhase != .active || finished)) { context in
            let now = elapsed(now: context.date)
            Canvas { canvas, _ in
                for burst in bursts {
                    let age = now - burst.atMS
                    guard age >= 0, age <= burst.lifeMS else { continue }
                    draw(burst: burst, ageMS: age, into: &canvas)
                }
            }
            .blendMode(.plusLighter)
            .onChange(of: now) { _, value in
                if previewElapsedMS == nil, value > finishedAtMS { finished = true }
            }
        }
        .onAppear {
            if began == nil { began = Date() }
            if let previewElapsedMS, previewElapsedMS > finishedAtMS { finished = true }
        }
        .onChange(of: bursts) { _, _ in began = Date(); finished = false }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// One `Path` holding every particle's square, filled once — not a
    /// separate `canvas.fill` per particle (coordinator review 28 Sep,
    /// should-fix 9: up to ~2,000 particles in the Elite finale, each its
    /// own fill, was the single biggest cost on an iPhone 12-class device).
    /// A crackle burst's per-particle flicker becomes one burst-level
    /// flicker instead, so the whole burst can share one colour and one
    /// `canvas.fill` call.
    private func draw(burst: DiaryFireworksBurst, ageMS: Int, into canvas: inout GraphicsContext) {
        let progress = Double(ageMS) / Double(burst.lifeMS)
        let count = max(4, Int(Double(burst.particleCount) * budgetScale))
        let originX = Double(anchor.x + burst.dx)
        let originY = Double(anchor.y + burst.dy)
        let fade = 1 - progress
        let flicker = burst.shape == .crackle ? (0.75 + 0.25 * sin(Double(ageMS) / 40)) : 1
        var path = Path()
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
            path.addRect(CGRect(x: CGFloat(x) - burst.particleSize / 2, y: CGFloat(y) - burst.particleSize / 2,
                                width: burst.particleSize, height: burst.particleSize))
        }
        canvas.opacity = min(1, fade * 1.4 * flicker)
        canvas.fill(path, with: .color(burst.color))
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
