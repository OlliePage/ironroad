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

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isOpen || reduceMotion || scenePhase != .active)) { context in
            let elapsed = elapsedMS(now: context.date)
            let stage = RewardLightState.stage(isOpen: isOpen, elapsedMS: elapsed, reduceMotion: reduceMotion)
            ZStack {
                if stage != .sealed {
                    glow(stage: stage, elapsed: elapsed)
                    if !reduceMotion {
                        column(stage: stage, elapsed: elapsed)
                        motes(elapsed: elapsed)
                    }
                }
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
    private func glow(stage: RewardLightStage, elapsed: Int) -> some View {
        let flicker = reduceMotion ? 1.0 : 0.92 + 0.08 * sin(Double(elapsed) / 90.0)
        Ellipse()
            .fill(RadialGradient(colors: [IronroadStyle.levelUp.opacity(0.85 * flicker), IronroadStyle.levelUp.opacity(0.25), .clear],
                                 center: .center, startRadius: 2, endRadius: 130))
            .scaleEffect(x: 1, y: 0.72)
            .blendMode(.plusLighter)
    }

    @ViewBuilder
    private func column(stage: RewardLightStage, elapsed: Int) -> some View {
        let flicker = 0.85 + 0.15 * sin(Double(elapsed) / 70.0)
        let fade = stage == .settled ? 0.35 : 1.0
        Rectangle()
            .fill(LinearGradient(colors: [IronroadStyle.levelUp.opacity(0), IronroadStyle.figure.opacity(0.6 * flicker * fade),
                                          IronroadStyle.levelUp.opacity(0)],
                                 startPoint: .bottom, endPoint: .top))
            .frame(width: 46, height: 150)
            .blendMode(.plusLighter)
            .offset(y: -60)
    }

    private func motes(elapsed: Int) -> some View {
        Canvas { canvas, size in
            let time = Double(elapsed) / 1000.0
            let width = Double(size.width)
            let height = Double(size.height)
            for index in 0..<10 {
                let seed = Double(index)
                let x = width / 2 + (sin(seed * 2.3) * 26)
                let travel = (time * 0.55 + seed * 0.11).truncatingRemainder(dividingBy: 1)
                let y = height * (1 - travel) * 0.6
                let radius = 1.4 + (seed.truncatingRemainder(dividingBy: 3)) * 0.3
                canvas.opacity = sin(travel * .pi) * 0.9
                canvas.fill(Path(ellipseIn: CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(radius * 2), height: CGFloat(radius * 2))),
                            with: .color(IronroadStyle.figure))
            }
        }
        .frame(width: 120, height: 130)
        .blendMode(.plusLighter)
        .offset(y: -20)
    }
}
