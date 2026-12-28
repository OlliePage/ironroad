import IronroadCore
import SwiftUI

/// After five minutes without the player, somebody is on the machine again
/// (`MachineTurn`). The workout stands still behind it, and nothing that came
/// since is counted until they have said that it was them.
struct MachineQuestion: View {
    /// That came on the machine since. 0 where it tells no distance.
    let metres: Double
    let answer: (_ isOurs: Bool) -> Void

    private var tellsHowFar: Bool { metres >= 1 }

    var body: some View {
        VStack(spacing: 0) {
            IronroadStyle.wordsText(MachineCopy.more(metres), size: 28)
                .font(IronroadStyle.gameFont(size: 28))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 18)
                .accessibilityIdentifier("train.machine.whose")
            VStack(spacing: 12) {
                Button(tellsHowFar ? MachineCopy.countThem : MachineCopy.itIsMe) { answer(true) }
                    .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
                    .accessibilityIdentifier("train.machine.ours")
                Button(tellsHowFar ? MachineCopy.leaveOut : MachineCopy.somebodyElse) { answer(false) }
                    .buttonStyle(TrainQuietButtonStyle(height: 60, text: 24))
                    .accessibilityIdentifier("train.machine.not-ours")
            }
            .padding(.top, 24)
        }
        .containerIdentifier("train.panel.whose")
    }
}
