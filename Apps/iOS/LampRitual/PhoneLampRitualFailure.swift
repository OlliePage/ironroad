import IronroadCore
import SwiftUI

/// Frame 6's error panel (render.cjs, `lamp-ritual-iphone-6-edge`): the message wrapped left in a
/// 334 pt bordered box, the action as the primary button at the bottom. The lamp, still safe, takes
/// the hero's place above, as on the chooser.
struct PhoneLampRitualFailureView: View {
    let failure: LampRitualFailure
    let grade: LampGrade
    let isWorking: Bool
    let railClearance: CGFloat
    let checkResult: () -> Void
    let reloadRecovery: () -> Void
    let tryAgain: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            PhoneLampRitualHero(grade: grade).padding(.top, 91)
            Spacer(minLength: 24)
            messageBox
            PhoneLampRitualFailureAction(failure: failure, isWorking: isWorking, checkResult: checkResult,
                                         reloadRecovery: reloadRecovery, tryAgain: tryAgain)
                .frame(width: 342, height: 53).padding(.top, 32).padding(.bottom, railClearance)
        }
        .frame(maxWidth: .infinity)
        .identifiedBackdrop("phone.lamp.ritual.failure")
    }

    // The render's box: fill #151811 at 80%, a 1 pt #716044 rim, radius 9, cream 16 pt text on
    // 24 pt lines, 19 pt in from the left.
    private var messageBox: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(failure.message).font(.system(size: 16)).lineSpacing(5)
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
            if isWorking {
                ProgressView(LampRitualCopy.pending).tint(IronroadStyle.figure)
                    .font(.system(size: 14)).foregroundStyle(IronroadStyle.muted)
            }
        }
        .padding(.horizontal, 19).padding(.top, 15).padding(.bottom, 15)
        .frame(width: 334, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(PhoneLampRitualPalette.messageFill))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(PhoneLampRitualPalette.secondaryBorder, lineWidth: 1))
    }
}

/// The one thing to do about each failure.
struct PhoneLampRitualFailureAction: View {
    let failure: LampRitualFailure
    let isWorking: Bool
    let checkResult: () -> Void
    let reloadRecovery: () -> Void
    let tryAgain: () -> Void

    var body: some View {
        switch failure {
        case .unconfirmed, .checkNeedsWriteKey:
            Button(LampRitualCopy.checkResult, action: checkResult)
                .buttonStyle(PhoneLampRitualPrimaryButtonStyle()).disabled(isWorking)
                .accessibilityIdentifier("phone.lamp.ritual.check-result")
        case .recoveryBlocked:
            Button(LampRitualCopy.reloadRecovery, action: reloadRecovery)
                .buttonStyle(PhoneLampRitualPrimaryButtonStyle())
                .accessibilityIdentifier("phone.lamp.ritual.reload-recovery")
        case .notSent, .refused, .writeKeyMissing:
            Button(LampRitualCopy.tryAgain, action: tryAgain)
                .buttonStyle(PhoneLampRitualPrimaryButtonStyle())
                .accessibilityIdentifier("phone.lamp.ritual.try-again")
        }
    }
}
