import IronroadCore
import SwiftUI

/// Motes drifting down the reward-light plate's stream, from under the lamp to the skill card.
/// The plate supplies the rays and the stream itself; this layer only adds the motion.
struct PhoneLampRitualMotes: View {
    let source: CGPoint
    let target: CGPoint

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, _ in
                for mote in 0..<30 {
                    let seed = Double(mote)
                    let phase = (t * 0.35 + seed / 30).truncatingRemainder(dividingBy: 1)
                    // The plate's stream bends right under the lamp and back left above the card.
                    let bend = sin(phase * 2 * .pi) * 26 + sin(seed * 2.3) * 9
                    let point = CGPoint(x: source.x + (target.x - source.x) * phase + bend,
                                        y: source.y + (target.y - source.y) * phase)
                    let radius = 1 + 1.6 * (0.5 + 0.5 * sin(seed * 1.7 + t * 3))
                    canvas.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
                                with: .color(PhoneLampRitualPalette.revealMote.opacity(0.9 * sin(phase * .pi))))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Frame 4 of the approved render: two warm glows under the reward-light plate, the lamp tipped
/// high on the screen, the gain counting up in the middle and the chosen skill's framed card
/// near the bottom. Positions are the render's, scaled from its 402 x 874 pt canvas to the
/// screen; sizes stay in render points.
struct PhoneLampRitualReveal: View {
    let outcome: LampRitualOutcome
    let grade: LampGrade
    let bar: LampRitualBar?
    let safeTop: CGFloat
    /// The light has finished but the server has not answered yet.
    let isAwaitingServer: Bool
    let finish: () -> Void
    @State private var shownXP = 0
    @State private var showsWaiting = false
    @State private var finished = false
    @State private var player = DiaryCelebrationHapticPlayer()

    private func complete() {
        guard !finished else { return }
        finished = true
        finish()
    }

    var body: some View {
        GeometryReader { proxy in
            let sx = proxy.size.width / 402, sy = proxy.size.height / 874
            let at = { (x: CGFloat, y: CGFloat) in CGPoint(x: x * sx, y: y * sy) }
            ZStack {
                // The light starts where the stone plate does, leaving the status bar's band dark
                // as the render does.
                ZStack {
                    PhoneLampRitualGlow(color: PhoneLampRitualPalette.revealGlow, radius: 530, strength: 0.63)
                        .position(at(201, 380))
                    PhoneLampRitualGlow(color: PhoneLampRitualPalette.revealCoreGlow, radius: 286, strength: 0.74)
                        .position(at(201, 283))
                    Image("LampRitualRewardLight").resizable()
                        .frame(width: 478 * sx, height: 820 * sy)
                        .opacity(0.95)
                        .position(at(201, 434))
                }
                .mask(alignment: .top) {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: PhoneLampRitualStoneBackdrop.plate(screenHeight: proxy.size.height, safeTop: safeTop).top)
                        Rectangle()
                    }
                }
                PhoneLampRitualMotes(source: at(205, 335), target: at(201, 622))
                lamp.position(at(201, 255.5))
                // Dark ink with a white-gold halo rather than the render's cream: cream on the
                // brightest part of the plate was hard to read in the first build.
                Text(LampRitualCopy.gain(shownXP))
                    .font(IronroadStyle.gameFont(size: 59)).foregroundStyle(IronroadStyle.background)
                    .shadow(color: PhoneLampRitualPalette.revealHalo, radius: 10)
                    .shadow(color: PhoneLampRitualPalette.revealHalo, radius: 4)
                    .contentTransition(.numericText(value: Double(shownXP)))
                    .position(at(201, 451))
                card.position(at(201, 698.5))
                if showsWaiting {
                    Text(LampRitualCopy.pending).font(.system(size: 14)).foregroundStyle(IronroadStyle.cream)
                        .shadow(color: .black.opacity(0.6), radius: 3)
                        .position(at(201, 796))
                        .transition(.opacity)
                        .accessibilityIdentifier("phone.lamp.ritual.pending")
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: complete)
        .identifiedBackdrop("phone.lamp.ritual.reveal")
        .task {
            player.start()
            player.playSingleTap(intensity: 1)
            withAnimation(.easeOut(duration: 1.6)) { shownXP = outcome.xp }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            complete()
        }
        // The server's figure replaces the app's own if they ever differ.
        .onChange(of: outcome.xp) { _, xp in withAnimation(.easeOut(duration: 0.4)) { shownXP = xp } }
        // Words appear only when the answer is slow, never on an ordinary rub.
        .task(id: isAwaitingServer) {
            guard isAwaitingServer else { return }
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.3)) { showsWaiting = true }
        }
        .onDisappear { player.shutdown() }
    }

    @ViewBuilder private var lamp: some View {
        if let name = ItemArtworkAsset.name(for: grade.itemID, imageExists: { UIImage(named: $0) != nil }) {
            ItemTrimmedArtwork(assetName: name)
                .frame(width: 272, height: 179)
                .rotationEffect(.radians(-0.07))
        } else {
            ItemArtwork(itemID: grade.itemID).frame(width: 272, height: 179)
        }
    }

    // The render's selected panel at 212 x 145: icon left, name and the level before the rub on
    // the right, the bar along the bottom. The icon frame is enlarged by the art's transparent
    // margin (16 of 256 px top and bottom) so the visible pixels fill the render's 65 pt box.
    private var card: some View {
        ZStack(alignment: .topLeading) {
            SkillIcon(skill: outcome.skill).frame(width: 74, height: 74).position(x: 55, y: 57.5)
            Text(outcome.skill.displayName).font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                .lineLimit(1).minimumScaleFactor(0.6).frame(width: 110)
                .position(x: 149, y: 28)
            Text(String(outcome.levelBefore)).font(IronroadStyle.gameFont(size: 31)).foregroundStyle(IronroadStyle.figure)
                .position(x: 149, y: 66)
            if let bar {
                PhoneLampRitualBarView(bar: bar, height: 9).frame(width: 176).position(x: 106, y: 120.5)
            }
        }
        .frame(width: 212, height: 145)
        .lampRitualPanel(selected: true, cornerRadius: 10)
    }
}
