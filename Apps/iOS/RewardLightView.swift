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
    @Environment(\.scenePhase) private var scenePhase
    @State private var openedAt: Date?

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
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isOpen || reduceMotion || scenePhase != .active)) { context in
                let elapsed = elapsedMS(now: context.date)
                let stage = RewardLightState.stage(isOpen: isOpen, elapsedMS: elapsed, reduceMotion: reduceMotion)
                ZStack {
                    if stage != .sealed {
                        glow(stage: stage, elapsed: elapsed, scale: scale)
                        if !reduceMotion {
                            column(stage: stage, elapsed: elapsed, scale: scale)
                            motes(elapsed: elapsed, scale: scale)
                        }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .onChange(of: isOpen) { _, open in
            guard open else { openedAt = nil; return }
            if openedAt == nil { openedAt = Date() }
        }
        .onAppear { if isOpen && openedAt == nil { openedAt = Date() } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func glow(stage: RewardLightStage, elapsed: Int, scale: CGFloat) -> some View {
        let flicker = reduceMotion ? 1.0 : 0.92 + 0.08 * sin(Double(elapsed) / 90.0)
        Ellipse()
            .fill(RadialGradient(colors: [IronroadStyle.levelUp.opacity(0.85 * flicker), IronroadStyle.levelUp.opacity(0.25), .clear],
                                 center: .center, startRadius: 2 * scale, endRadius: 130 * scale))
            .scaleEffect(x: 1, y: 0.72)
            .blendMode(.plusLighter)
    }

    @ViewBuilder
    private func column(stage: RewardLightStage, elapsed: Int, scale: CGFloat) -> some View {
        let flicker = 0.85 + 0.15 * sin(Double(elapsed) / 70.0)
        let fade = stage == .settled ? 0.35 : 1.0
        Rectangle()
            .fill(LinearGradient(colors: [IronroadStyle.levelUp.opacity(0), IronroadStyle.figure.opacity(0.6 * flicker * fade),
                                          IronroadStyle.levelUp.opacity(0)],
                                 startPoint: .bottom, endPoint: .top))
            .frame(width: 46 * scale, height: 150 * scale)
            .blendMode(.plusLighter)
            .offset(y: -60 * scale)
    }

    private func motes(elapsed: Int, scale: CGFloat) -> some View {
        Canvas { canvas, size in
            let time = Double(elapsed) / 1000.0
            let width = Double(size.width)
            let height = Double(size.height)
            for index in 0..<10 {
                let seed = Double(index)
                let x = width / 2 + (sin(seed * 2.3) * 26 * Double(scale))
                let travel = (time * 0.55 + seed * 0.11).truncatingRemainder(dividingBy: 1)
                let y = height * (1 - travel) * 0.6
                let radius = (1.4 + (seed.truncatingRemainder(dividingBy: 3)) * 0.3) * Double(scale)
                canvas.opacity = sin(travel * .pi) * 0.9
                canvas.fill(Path(ellipseIn: CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(radius * 2), height: CGFloat(radius * 2))),
                            with: .color(IronroadStyle.figure))
            }
        }
        .frame(width: 120 * scale, height: 130 * scale)
        .blendMode(.plusLighter)
        .offset(y: -20 * scale)
    }
}
