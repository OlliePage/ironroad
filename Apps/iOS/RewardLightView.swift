import IronroadCore
import SwiftUI

/// The shared gold-light reward reveal (nt-diary-celebration, owner request
/// 28 Sep 2026): a warm gold glow floods the container's interior, a soft
/// column of light rises from the opening with a slight flicker, and gold
/// motes drift up through it — so an open casket or claimed lamp slot never
/// reads as an empty box (reference: an open chest brimming with light,
/// never a dark hole). One view, reused by the Roadwarden casket
/// (`RoadwardenCasketRig`), the workout's sealed casket
/// (`PhoneDropCasketIcon`/`PhoneSealedRewardView`) and the diary tier Claim
/// moment. Reduce Motion shows a static gold glow only — no column, no
/// flicker, no motes (`RewardLightState.stage`).
struct RewardLightView: View {
    var isOpen: Bool
    var reduceMotion: Bool
    /// A fixed instant for previews/screenshots; nil drives from real time.
    var previewElapsedMS: Int? = nil
    /// Where the container's own opening actually sits, in normalized
    /// (0–1) unit-square coordinates — coordinator review 28 Sep, point C:
    /// Ollie's "the lights are going the wrong way" traced to the rays and
    /// motes rising from a generic screen-fraction point rather than the
    /// casket art's real opening. The lid is already drawn after (in front
    /// of) this view in `RoadwardenCasketRig`, so anchoring correctly and
    /// letting the rays rise freely is what keeps them behind the lid where
    /// the lid covers them and visible only where it does not, rather than
    /// needing a second, independent clip. Nil keeps the previous default
    /// fraction for simple containers (the diary tier reward slot's own
    /// rounded square).
    var openingCenterUnit: UnitPoint? = nil
    @Environment(\.scenePhase) private var scenePhase
    @State private var openedAt: Date?
    /// Set once the reveal reaches `RewardLightTiming.settledAtMS`, so the
    /// `TimelineView` stops ticking for the rest of the container's life —
    /// column and motes are gone by then anyway (coordinator review 28
    /// Sep, should-fix 8/9: "stop its TimelineView and motes once settled,
    /// leaving a static glow").
    @State private var settled = false

    private func elapsedMS(now: Date) -> Int {
        if let previewElapsedMS { return previewElapsedMS }
        guard let openedAt else { return 0 }
        return max(0, Int(now.timeIntervalSince(openedAt) * 1000))
    }

    /// The point sizes below (glow radius, column, mote spread) were tuned
    /// against a roughly 260 pt container (the Roadwarden casket). Reused
    /// at the sealed casket's 54 pt icon size, the same absolute numbers
    /// spilled far outside the box into neighbouring rows — every measure
    /// scales against the container's own size instead, so the light stays
    /// inside whatever it is lighting.
    private static let referenceSpan: CGFloat = 260

    var body: some View {
        GeometryReader { proxy in
            let scale = max(0.18, min(proxy.size.width, proxy.size.height) / Self.referenceSpan)
            let unit = openingCenterUnit ?? UnitPoint(x: 0.5, y: 0.52)
            let origin = CGPoint(x: proxy.size.width * unit.x, y: proxy.size.height * unit.y)
            TimelineView(.animation(minimumInterval: 1.0 / 30.0,
                                    paused: !isOpen || reduceMotion || scenePhase != .active || (settled && previewElapsedMS == nil))) { context in
                let elapsed = elapsedMS(now: context.date)
                let stage = RewardLightState.stage(isOpen: isOpen, elapsedMS: elapsed, reduceMotion: reduceMotion)
                ZStack {
                    if stage != .sealed {
                        glow(stage: stage, elapsed: elapsed, scale: scale, origin: origin)
                        if !reduceMotion, stage != .settled {
                            rayFan(elapsed: elapsed, scale: scale, size: proxy.size, origin: origin)
                            motes(elapsed: elapsed, scale: scale, size: proxy.size, origin: origin)
                        }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .onChange(of: stage) { _, value in if value == .settled { settled = true } }
            }
        }
        .onChange(of: isOpen) { _, open in
            guard open else { openedAt = nil; settled = false; return }
            if openedAt == nil { openedAt = Date() }
        }
        .onAppear {
            if isOpen && openedAt == nil { openedAt = Date() }
            if let previewElapsedMS, previewElapsedMS >= RewardLightTiming.settledAtMS { settled = true }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func glow(stage: RewardLightStage, elapsed: Int, scale: CGFloat, origin: CGPoint) -> some View {
        let flicker = reduceMotion || stage == .settled ? 1.0 : 0.92 + 0.08 * sin(Double(elapsed) / 90.0)
        let strength = stage == .settled ? 0.55 : 0.85
        Ellipse()
            .fill(RadialGradient(colors: [IronroadStyle.levelUp.opacity(strength * flicker), IronroadStyle.levelUp.opacity(0.25), .clear],
                                 center: .center, startRadius: 2 * scale, endRadius: 130 * scale))
            .scaleEffect(x: 1, y: 0.72)
            .position(origin)
            .blendMode(.plusLighter)
    }

    /// Light spilling up and out of the opening as a soft fan of rays — not
    /// two flat rectangle stripes (Ollie, 28 Sep: "the lights are going the
    /// wrong way ... still looks completely empty"). Each ray is a triangle
    /// filled with its own linear gradient from bright at the opening to
    /// fully transparent at its tip, so every edge fades rather than
    /// cutting off, and the fan as a whole reads as one soft blur of light
    /// rather than a hard beam. Rises freely above `origin` rather than
    /// being clipped to a fixed box — `RoadwardenCasketRig` already draws
    /// the lid after (in front of) this view, so the rise is naturally
    /// hidden wherever the lid actually covers it and visible only in the
    /// open air beside/above it, which is what "spill up and out" means for
    /// a 2D composite with no true depth.
    private func rayFan(elapsed: Int, scale: CGFloat, size: CGSize, origin: CGPoint) -> some View {
        let flicker = 0.85 + 0.15 * sin(Double(elapsed) / 70.0)
        let rayCount = 9
        return Canvas { canvas, _ in
            for index in 0..<rayCount {
                let t = Double(index) / Double(rayCount - 1) - 0.5
                let angle = -Double.pi / 2 + t * 1.05
                let length = (120 + 46 * cos(t * 2.4)) * Double(scale) * (0.88 + 0.22 * flicker)
                let halfWidth = 20 * Double(scale) * (1 - abs(t) * 0.35)
                let tip = CGPoint(x: origin.x + cos(angle) * length, y: origin.y + sin(angle) * length)
                let perpX = -sin(angle) * halfWidth
                let perpY = cos(angle) * halfWidth
                var path = Path()
                path.move(to: CGPoint(x: origin.x + perpX, y: origin.y + perpY))
                path.addLine(to: tip)
                path.addLine(to: CGPoint(x: origin.x - perpX, y: origin.y - perpY))
                path.closeSubpath()
                canvas.fill(path, with: .linearGradient(
                    Gradient(colors: [IronroadStyle.levelUp.opacity(0.5), IronroadStyle.figure.opacity(0.2), .clear]),
                    startPoint: origin, endPoint: tip))
            }
        }
        .frame(width: size.width, height: size.height)
        .blendMode(.plusLighter)
    }

    private func motes(elapsed: Int, scale: CGFloat, size: CGSize, origin: CGPoint) -> some View {
        Canvas { canvas, _ in
            let time = Double(elapsed) / 1000.0
            for index in 0..<16 {
                let seed = Double(index)
                let x = Double(origin.x) + (sin(seed * 2.3) * 34 * Double(scale))
                let travel = (time * 0.45 + seed * 0.08).truncatingRemainder(dividingBy: 1)
                let y = Double(origin.y) - travel * Double(size.height) * 0.6
                let radius = (1.6 + (seed.truncatingRemainder(dividingBy: 3)) * 0.35) * Double(scale)
                canvas.opacity = sin(travel * .pi) * 0.95
                canvas.fill(Path(ellipseIn: CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(radius * 2), height: CGFloat(radius * 2))),
                            with: .color(IronroadStyle.figure))
            }
        }
        .frame(width: size.width, height: size.height)
        .blendMode(.plusLighter)
    }
}
