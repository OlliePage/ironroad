import IronroadCore
import SwiftUI

/// Press and hold for one second. `onLongPressGesture` only reports the finger,
/// and goes on reporting one that has slid off, so a drag watches for that.
/// `LampHoldGate` counts the hold and latches, so the spend is requested once
/// and a tap during a freeze is no hold.
struct PhoneLampHoldButton: View {
    /// How far outside the button a finger may slide before the hold is off.
    private static let slack: CGFloat = 24

    let skillName: String
    let quantity: Int
    let onSubmit: () -> Void
    let onProgress: (Double) -> Void
    @State private var gate = LampHoldGate()
    @State private var pressing = false
    @State private var looks = 0
    @State private var size = CGSize.zero
    @State private var haptics: Task<Void, Never>?
    @State private var player = DiaryCelebrationHapticPlayer()

    private func holdLabel(_ colour: Color) -> some View {
        Text(LampRitualCopy.holdToRub).font(IronroadStyle.gameFont(size: 21))
            .foregroundStyle(colour)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var body: some View {
        #if DEBUG
        let _ = LampHoldGate.drawSlowlyForReview(whileHeld: pressing)
        #endif
        let progress = gate.progress(at: ProcessInfo.processInfo.systemUptime)
        ZStack(alignment: .leading) {
            PhoneLampRitualHoldTrack(progress: progress)
            GeometryReader { proxy in
                // Two copies of the label so each part reads against what is behind it:
                // cream over the dark track, dark over the gold fill.
                holdLabel(IronroadStyle.cream).accessibilityIdentifier("phone.lamp.ritual.hold")
                holdLabel(PhoneLampRitualPalette.primaryText)
                    .mask(alignment: .leading) { Rectangle().frame(width: proxy.size.width * progress) }
            }
        }
        .frame(height: 51)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onChange(of: looks) { _, _ in
            let now = ProcessInfo.processInfo.systemUptime
            onProgress(gate.progress(at: now))
            if gate.shouldSubmit(at: now) { finish() }
        }
        .task(id: pressing) { if pressing { await LampHoldGate.keepLooking { looks += 1 } } }
        .contentShape(Capsule())
        .onLongPressGesture(minimumDuration: LampHoldGate.gestureDuration, maximumDistance: .infinity) {
            // Nothing to do here: the gate says when the hold is full.
        } onPressingChanged: { isPressing in
            pressing = isPressing
            let now = ProcessInfo.processInfo.systemUptime
            if isPressing {
                gate.begin(at: now)
                #if DEBUG
                LampHoldGate.freezeForReview { pressing }
                #endif
                player.start()
                haptics = Task { @MainActor in
                    for step in 1...3 {
                        try? await Task.sleep(for: .milliseconds(250))
                        guard !Task.isCancelled else { return }
                        player.playSingleTap(intensity: 0.3 + 0.2 * Float(step))
                    }
                }
            } else if gate.shouldSubmit(at: now) {
                // The hold filled up between the last look and the release.
                finish()
            } else {
                letGo()
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: Self.slack).onChanged { drag in
            if LampHoldGate.hasLeft(size, finger: drag.location, slack: Self.slack) { letGo() }
        })
        .onDisappear { letGo(); player.shutdown() }
    }

    /// Lifted too early, slid off or gone from the screen: nothing is spent.
    private func letGo() {
        haptics?.cancel()
        pressing = false
        gate.cancel()
        onProgress(0)
    }

    private func finish() {
        haptics?.cancel()
        pressing = false
        onSubmit()
    }
}

/// The selected skill's sheet, laid out as frame 3 of the approved render:
/// a radius-19 panel with a grab handle, the 45 pt icon beside the name in
/// gold, the gain in SF, a 10 pt bar, level captions (the reached level in
/// gold with a drawn star) and the hold-to-rub control.
struct PhoneLampRitualDrawer: View {
    let option: LampSpendPresentation.SkillOption
    let bar: LampRitualBar
    let grade: LampGrade
    let quantity: Int
    let onSubmit: () -> Void
    let onProgress: (Double) -> Void
    let onClose: () -> Void

    // The render breaks the gain line after its comma, so the reached level starts the second line.
    // Without a gain the skill cannot take this many lamps, and its own line says why.
    private func gainText(_ preview: LampSpend.Outcome?) -> String {
        guard let preview else { return option.detail }
        return Self.gainLines(preview, grade: grade, quantity: quantity)
    }

    static func gainLines(_ preview: LampSpend.Outcome, grade: LampGrade, quantity: Int) -> String {
        let line = LampRitualCopy.drawerLine(grade: grade, quantity: quantity, outcome: preview)
        guard let comma = line.range(of: ", ") else { return line }
        return line.replacingCharacters(in: comma, with: ",\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule().fill(PhoneLampRitualPalette.grabHandle).frame(width: 40, height: 3)
                .frame(maxWidth: .infinity).padding(.top, 11)
            HStack(spacing: 18) {
                SkillIcon(skill: option.skill).frame(width: 45, height: 45)
                Text(option.skill.displayName).font(IronroadStyle.gameFont(size: 27)).foregroundStyle(IronroadStyle.figure)
                    .accessibilityIdentifier("phone.lamp.ritual.drawer.skill")
            }
            .padding(.top, 19)
            let preview = option.preview
            Text(gainText(preview)).font(.system(size: 15)).lineSpacing(3).foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            PhoneLampRitualBarView(bar: bar, height: 10).padding(.top, 23)
            HStack(spacing: 0) {
                Text(LampRitualCopy.levelCaption(option.level ?? 0)).foregroundStyle(IronroadStyle.muted)
                Spacer()
                if let next = LampRitualCopy.nextLevelCaption(after: option.level ?? 0) {
                    Text(next).foregroundStyle(bar.crossesLevel ? IronroadStyle.figure : IronroadStyle.muted)
                }
                if bar.crossesLevel {
                    PhoneLampRitualStar().fill(IronroadStyle.figure).frame(width: 14, height: 14).padding(.leading, 2)
                }
            }
            .font(IronroadStyle.gameFont(size: 16))
            .padding(.top, 8)
            PhoneLampHoldButton(skillName: option.skill.displayName, quantity: quantity, onSubmit: onSubmit,
                                onProgress: onProgress)
                .id("\(option.skill.rawValue)-\(quantity)")
                .opacity(option.isAvailable ? 1 : 0.45)
                .allowsHitTesting(option.isAvailable)
                .padding(.top, 21)
        }
        .padding(.horizontal, 21)
        .padding(.bottom, 16)
        .lampRitualPanel(cornerRadius: 19)
        // On a short iPhone the chosen row lies behind the drawer, and the panel lets a touch through.
        .background { Color.clear.contentShape(Rectangle()) }
        .overlay(alignment: .top) {
            // Round the handle, down to the skill's name. On that short iPhone it is also the only way
            // to another skill, and the number chips take touches 4 points into the drawer.
            Color.clear.frame(width: 140, height: 37).contentShape(Rectangle())
                .onTapGesture(perform: onClose)
                .gesture(DragGesture().onEnded { if $0.translation.height > 30 { onClose() } })
                .padding(.top, 4)
        }
        .identifiedBackdrop("phone.lamp.ritual.drawer")
    }
}
