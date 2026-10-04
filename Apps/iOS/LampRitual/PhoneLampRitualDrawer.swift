import IronroadCore
import SwiftUI

/// Press and hold for one second. `onLongPressGesture` cancels on release or
/// drag-off; `LampHoldGate` latches so the spend is requested once.
struct PhoneLampHoldButton: View {
    let skillName: String
    let quantity: Int
    let onSubmit: () -> Void
    let onProgress: (Double) -> Void
    @State private var gate = LampHoldGate()
    @State private var pressing = false
    @State private var haptics: Task<Void, Never>?
    @State private var confirmsAccessibly = false
    @State private var player = DiaryCelebrationHapticPlayer()

    private func holdLabel(_ colour: Color) -> some View {
        Text(LampRitualCopy.holdToRub).font(IronroadStyle.gameFont(size: 20))
            .foregroundStyle(colour)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(true)
    }

    var body: some View {
        TimelineView(.animation(paused: !pressing)) { context in
            let progress = gate.progress(at: ProcessInfo.processInfo.systemUptime)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(red: 0.23, green: 0.18, blue: 0.10))
                GeometryReader { proxy in
                    Capsule().fill(LinearGradient(colors: [Color(red: 0.95, green: 0.66, blue: 0.23), IronroadStyle.figure],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(width: proxy.size.width * progress)
                    // Two copies of the label so each part reads against what is behind it:
                    // cream over the dark track, dark over the gold fill.
                    holdLabel(IronroadStyle.cream)
                    holdLabel(IronroadStyle.background)
                        .mask(alignment: .leading) { Rectangle().frame(width: proxy.size.width * progress) }
                }
            }
            .frame(height: 56)
            .clipShape(Capsule())
            .onChange(of: context.date) { _, _ in
                let now = ProcessInfo.processInfo.systemUptime
                onProgress(gate.progress(at: now))
                if gate.shouldSubmit(at: now) { finish() }
            }
        }
        .contentShape(Capsule())
        .onLongPressGesture(minimumDuration: LampHoldGate.duration, maximumDistance: 24, perform: {
            if gate.confirm() { finish() }
        }, onPressingChanged: { isPressing in
            pressing = isPressing
            if isPressing {
                gate.begin(at: ProcessInfo.processInfo.systemUptime)
                player.start()
                haptics = Task { @MainActor in
                    for step in 1...3 {
                        try? await Task.sleep(for: .milliseconds(250))
                        guard !Task.isCancelled else { return }
                        player.playSingleTap(intensity: 0.3 + 0.2 * Float(step))
                    }
                }
            } else {
                haptics?.cancel()
                gate.cancel()
                onProgress(0)
            }
        })
        .accessibilityElement()
        .accessibilityLabel(LampRitualCopy.holdToRub)
        .accessibilityHint(LampRitualCopy.holdHint(quantity: quantity, skillName: skillName))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { confirmsAccessibly = true }
        .accessibilityAction(named: LampRitualCopy.accessibleRub) { confirmsAccessibly = true }
        .confirmationDialog(LampRitualCopy.accessibleConfirmTitle(quantity: quantity, skillName: skillName),
                            isPresented: $confirmsAccessibly, titleVisibility: .visible) {
            Button(LampRitualCopy.accessibleRub) { if gate.confirm() { finish() } }
            Button("Cancel", role: .cancel) {}
        }
        .accessibilityIdentifier("phone.lamp.ritual.hold")
        .onDisappear { haptics?.cancel(); gate.cancel(); onProgress(0); player.shutdown() }
    }

    private func finish() {
        haptics?.cancel()
        pressing = false
        onSubmit()
    }
}

struct PhoneLampRitualDrawer: View {
    let option: LampSpendPresentation.SkillOption
    let bar: LampRitualBar
    let grade: LampGrade
    let quantity: Int
    let onSubmit: () -> Void
    let onProgress: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                SkillIcon(skill: option.skill).frame(width: 30, height: 30)
                Text(option.skill.displayName).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure)
            }
            if let preview = option.preview {
                Text(LampRitualCopy.drawerLine(grade: grade, quantity: quantity, outcome: preview)).font(.subheadline)
            }
            PhoneLampRitualBarView(bar: bar, height: 12)
            HStack {
                Text(LampRitualCopy.levelCaption(option.level ?? 0))
                Spacer()
                Text(LampRitualCopy.levelCaption((option.level ?? 0) + 1) + (bar.crossesLevel ? " ✦" : ""))
                    .foregroundStyle(bar.crossesLevel ? IronroadStyle.figure : IronroadStyle.muted)
            }
            .font(.caption).foregroundStyle(IronroadStyle.muted)
            PhoneLampHoldButton(skillName: option.skill.displayName, quantity: quantity, onSubmit: onSubmit,
                                onProgress: onProgress)
                .id("\(option.skill.rawValue)-\(quantity)")
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.13, green: 0.11, blue: 0.07).opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(IronroadStyle.phoneBronze))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.lamp.ritual.drawer")
    }
}
