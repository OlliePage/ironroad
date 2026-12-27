import IronroadCore
import SwiftUI

/// Motes drifting down the reward-light plate's stream, from under the lamp to the skill card.
/// The plate supplies the rays and the stream itself; this layer only adds the motion.
struct PhoneLampRitualMotes: View {
    let source: CGPoint
    let target: CGPoint
    var scale: CGFloat = 1

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, _ in
                for mote in 0..<30 {
                    let seed = Double(mote)
                    let phase = (t * 0.35 + seed / 30).truncatingRemainder(dividingBy: 1)
                    // The plate's stream bends right under the lamp and back left above the card.
                    let bend = (sin(phase * 2 * .pi) * 26 + sin(seed * 2.3) * 9) * scale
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
/// screen, or to the iPad's plate; sizes stay in render points on a phone.
struct PhoneLampRitualReveal: View {
    let outcome: LampRitualOutcome
    let grade: LampGrade
    let bar: LampRitualBar?
    let safeTop: CGFloat
    /// The light has finished but the server has not answered yet.
    let isAwaitingServer: Bool
    let session: LampRitualSession
    var pad: LampRitualPadLayout?
    let finish: () -> Void
    @State private var shownXP: Int
    @State private var showsWaiting = false
    @State private var finished = false
    @State private var player = DiaryCelebrationHapticPlayer()

    init(outcome: LampRitualOutcome, grade: LampGrade, bar: LampRitualBar?, safeTop: CGFloat, isAwaitingServer: Bool,
         session: LampRitualSession, pad: LampRitualPadLayout? = nil, finish: @escaping () -> Void) {
        self.outcome = outcome
        self.grade = grade
        self.bar = bar
        self.safeTop = safeTop
        self.isAwaitingServer = isAwaitingServer
        self.session = session
        self.pad = pad
        self.finish = finish
        // Drawn afresh by a change of layout, the gain does not count up from nothing again.
        _shownXP = State(initialValue: session.clock.hasBegun ? outcome.xp : 0)
    }

    private func complete() {
        guard !finished else { return }
        finished = true
        finish()
    }

    var body: some View {
        GeometryReader { proxy in
            let place = pad.map(LampRitualPlacement.pad) ?? .phone(size: proxy.size, safeTop: safeTop)
            let stage = LampRitualStage.reveal
            ZStack {
                PhoneLampRitualRewardLight(size: proxy.size, place: place)
                PhoneLampRitualLamp(grade: grade, scale: place.lampSize).position(place.at(stage.lamp.centre))
                PhoneLampRitualXPFigure(text: LampRitualCopy.gain(shownXP), numericValue: Double(shownXP), scale: place.size)
                    .position(place.xp)
                PhoneLampRitualSkillCard(skill: outcome.skill, levelBefore: outcome.levelBefore, bar: bar)
                    .scaleEffect(place.size)
                    .position(place.at(stage.card.centre))
                if showsWaiting {
                    waitingWords
                        .shadow(color: .black.opacity(0.6), radius: 3)
                        .position(place.waiting)
                        .transition(.opacity)
                        .accessibilityIdentifier("phone.lamp.ritual.pending")
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea(edges: pad == nil ? .all : [])
        .contentShape(Rectangle())
        .onTapGesture(perform: complete)
        .identifiedBackdrop("phone.lamp.ritual.reveal")
        .task {
            let elapsed = session.clock.elapsed(at: ProcessInfo.processInfo.systemUptime)
            if elapsed == 0 {
                player.start()
                player.playSingleTap(intensity: 1)
                withAnimation(.easeOut(duration: LampRitualStage.countUp)) { shownXP = outcome.xp }
            }
            #if DEBUG
            if session.reviewHoldsLight { return }
            #endif
            try? await Task.sleep(for: .seconds(LampRitualClock.remaining(after: elapsed)))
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

    @ViewBuilder private var waitingWords: some View {
        if pad != nil {
            Text(LampRitualCopy.pending).font(IronroadStyle.gameFont(size: PadPanes.Size.small)).foregroundStyle(IronroadStyle.cream)
        } else {
            Text(LampRitualCopy.pending).font(.system(size: 14)).foregroundStyle(IronroadStyle.cream)
        }
    }
}
