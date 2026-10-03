import IronroadCore
import SwiftUI

/// White-gold light with amber falloff, the colours of the approved casket
/// reveal. Reduce Motion gets a separate static glow, not a frozen frame of
/// the animated one.
struct PhoneLampRitualLight: View {
    let reduceMotion: Bool

    var body: some View {
        if reduceMotion {
            RadialGradient(colors: [Color(red: 1, green: 0.96, blue: 0.84), Color(red: 1, green: 0.84, blue: 0.42),
                                    Color(red: 0.69, green: 0.42, blue: 0.11), .clear],
                           center: UnitPoint(x: 0.5, y: 0.3), startRadius: 0, endRadius: 520)
        } else {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                Canvas { canvas, size in
                    let source = CGPoint(x: size.width / 2, y: size.height * 0.29)
                    let target = CGPoint(x: size.width / 2, y: size.height * 0.78)
                    canvas.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                        Gradient(colors: [Color(red: 1, green: 0.96, blue: 0.84), Color(red: 1, green: 0.84, blue: 0.42),
                                          Color(red: 0.69, green: 0.42, blue: 0.11).opacity(0.8), .clear]),
                        center: source, startRadius: 0, endRadius: size.height * 0.6))
                    for ray in 0..<14 {
                        let angle = Double(ray) / 14 * 2 * .pi + t * 0.15
                        var path = Path()
                        path.move(to: source)
                        path.addLine(to: CGPoint(x: source.x + cos(angle - 0.05) * 700, y: source.y + sin(angle - 0.05) * 700))
                        path.addLine(to: CGPoint(x: source.x + cos(angle + 0.05) * 700, y: source.y + sin(angle + 0.05) * 700))
                        canvas.fill(path, with: .color(Color(red: 1, green: 0.96, blue: 0.84).opacity(0.12)))
                    }
                    for mote in 0..<24 {
                        let phase = (t * 0.45 + Double(mote) / 24).truncatingRemainder(dividingBy: 1)
                        let sway = sin(Double(mote) * 1.7 + t) * 30 * (1 - phase)
                        let point = CGPoint(x: source.x + (target.x - source.x) * phase + sway,
                                            y: source.y + (target.y - source.y) * phase)
                        let radius = 4 * (1 - phase * 0.6)
                        canvas.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
                                    with: .color(Color(red: 1, green: 0.97, blue: 0.86).opacity(1 - phase * 0.7)))
                    }
                }
            }
        }
    }
}

struct PhoneLampRitualReveal: View {
    let outcome: LampRitualOutcome
    let grade: LampGrade
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shownXP = 0
    @State private var finished = false
    @State private var player = DiaryCelebrationHapticPlayer()

    private func complete() {
        guard !finished else { return }
        finished = true
        finish()
    }

    var body: some View {
        ZStack {
            PhoneLampRitualLight(reduceMotion: reduceMotion).ignoresSafeArea()
            VStack(spacing: 24) {
                ItemArtwork(itemID: grade.itemID, fit: .slot).frame(width: 220, height: 150).padding(.top, 120)
                Text(LampRitualCopy.gain(reduceMotion ? outcome.xp : shownXP))
                    .font(IronroadStyle.gameFont(size: 48)).foregroundStyle(IronroadStyle.background)
                    .shadow(color: Color(red: 1, green: 0.96, blue: 0.84), radius: 10)
                    .contentTransition(.numericText(value: Double(shownXP)))
                Spacer()
                SkillIcon(skill: outcome.skill).frame(width: 56, height: 56).padding(.bottom, 90)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: complete)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(outcome.skill.displayName) \(LampRitualCopy.gain(outcome.xp))")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("phone.lamp.ritual.reveal")
        .task {
            player.start()
            player.playSingleTap(intensity: 1)
            if !reduceMotion { withAnimation(.easeOut(duration: 1.6)) { shownXP = outcome.xp } }
            try? await Task.sleep(for: .seconds(reduceMotion ? 1 : 2))
            guard !Task.isCancelled else { return }
            complete()
        }
        .onDisappear { player.shutdown() }
    }
}
