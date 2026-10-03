import SwiftUI

struct PhoneLampRitualFailureView: View {
    let failure: LampRitualFailure
    let isWorking: Bool
    let checkResult: () -> Void
    let reloadRecovery: () -> Void
    let tryAgain: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Text(failure.message).font(.body).multilineTextAlignment(.center)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 14)
                    .stroke(IronroadStyle.phoneBronze, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            switch failure {
            case .unconfirmed, .checkNeedsWriteKey:
                Button(LampRitualCopy.checkResult, action: checkResult)
                    .buttonStyle(PhoneLampRitualPrimaryButtonStyle()).disabled(isWorking)
                    .accessibilityIdentifier("phone.lamp.ritual.check-result")
            case .recoveryBlocked:
                Button(LampSpendPresentation.retryLevels, action: reloadRecovery)
                    .buttonStyle(PhoneLampRitualPrimaryButtonStyle())
                    .accessibilityIdentifier("phone.lamp.ritual.check-result")
            case .notSent, .refused, .writeKeyMissing:
                Button(LampRitualCopy.tryAgain, action: tryAgain)
                    .buttonStyle(PhoneLampRitualPrimaryButtonStyle())
                    .accessibilityIdentifier("phone.lamp.ritual.try-again")
            }
            if isWorking { ProgressView(LampRitualCopy.pending) }
        }
        .padding(.horizontal, 24).padding(.top, 160)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.lamp.ritual.failure")
    }
}
