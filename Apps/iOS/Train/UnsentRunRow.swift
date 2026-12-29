import IronroadCore
import SwiftUI

/// The runs that are saved and not with the server yet, in the Log beside the
/// lifts that wait. They go by themselves, and one the server will never take
/// is the player's to remove.
struct UnsentRunRows: View {
    var insets = EdgeInsets()
    @Environment(LiveRun.self) private var run: LiveRun?

    var body: some View {
        if let run {
            // The newest first, as the Log is. One still on its finish is not told twice.
            ForEach(run.unsent.filter { $0.runID != run.ending?.runID }.reversed(), id: \.runID) { waiting in
                UnsentRunRow(run: waiting) { run.removeUnsent(waiting.runID) }.listRowInsets(insets)
            }
        }
    }
}

private struct UnsentRunRow: View {
    let run: RunBody
    let remove: () -> Void
    /// Asks once more, in the row itself, because no other copy of it exists.
    @State private var isRemoving = false
    @Environment(\.logLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            row
            if run.setAsideReason != nil { RemoveUnsentButtons(name: "train.unsent-run", isRemoving: $isRemoving, remove: remove) }
        }
        .padding(look.isPad && !look.isCompact ? 14 : 12)
        .phoneLogSurface(colour: IronroadStyle.phoneRail,
                         border: look.isPad ? IronroadStyle.phoneBevelDark : IronroadStyle.phoneBronze.opacity(0.82),
                         seed: PhoneLogSeed.value(for: run.runID.uuidString, base: 3_100))
        .containerIdentifier("train.unsent-run")
    }

    private var row: some View {
        HStack(alignment: look.isPad ? .center : .top, spacing: 10) {
            PhoneLogIcon.journal.frame(width: look.isPad ? 40 : 42, height: look.isPad ? 40 : 42)
            VStack(alignment: .leading, spacing: 3) {
                IronroadStyle.wordsText(run.kind.name, size: look.isPad ? 21 : 20)
                    .font(IronroadStyle.gameFont(size: look.isPad ? 21 : 20))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .accessibilityIdentifier("train.unsent-run.title")
                Text(PhoneLogFormat.workoutDate(run.end(at: .now)))
                    .font(IronroadStyle.font(.label))
                    .tracking(0.3)
                    .foregroundStyle(IronroadStyle.header)
                if let far = run.distance {
                    IronroadStyle.numberText("\(RunCopy.distance(far)) \(RunCopy.kilometresHead)", size: look.isPad ? 16 : 15)
                        .foregroundStyle(IronroadStyle.muted)
                }
                IronroadStyle.wordsText(words, size: 17)
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(TrainPalette.rest)
                    .padding(.top, 5)
                    .accessibilityIdentifier("train.unsent-run.words")
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            LogBadgeMark(badge: .ironroad)
            PhoneLinkChevron().padding(.top, look.isPad ? 0 : 15).padding(.leading, look.isPad ? 3 : 0).hidden()
        }
    }

    private var words: String {
        if isRemoving { return WorkoutLogCopy.cannotBeBroughtBack(1) }
        return switch run.setAsideReason {
        case nil: WorkoutLogCopy.waitingToBeSent
        case RunSender.conflict?: WorkoutLogCopy.refusedAsConflict
        default: WorkoutLogCopy.refusedAsInvalid
        }
    }
}
