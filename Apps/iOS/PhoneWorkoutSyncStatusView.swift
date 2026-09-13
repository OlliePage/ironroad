import IronroadCore
import SwiftUI

/// Source events come from the server snapshot. Reading this card successfully
/// is a different event from contacting Hevy or importing a workout.
struct PhoneWorkoutSyncStatusView: View {
    @ObservedObject var viewModel: PhoneWorkoutSyncStatusViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("HEVY STATUS")
                .font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(IronroadStyle.figure)

            if viewModel.isLastKnown {
                Text("Showing saved source status.")
                    .foregroundStyle(IronroadStyle.cream)
            }

            if let snapshot = viewModel.snapshot {
                sourceFacts(snapshot)
            } else if viewModel.readFailure == nil {
                Text("Waiting for source status.")
            }

            if let message = viewModel.errorMessage {
                Text(message).foregroundStyle(IronroadStyle.cream)
            }
            if let date = viewModel.lastSuccessfulUpdate {
                Text("Status last read \(formatted(date))")
                    .foregroundStyle(IronroadStyle.muted)
            }
            Text(viewModel.isLoading ? "Reading source status…" : viewModel.snapshot == nil ? "No source status loaded" : "Source status loaded")
            if let message = viewModel.cacheErrorMessage {
                Text(message).foregroundStyle(IronroadStyle.cream)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(IronroadStyle.header)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze,
                      cornerRadius: 5, seed: 3_010, shadow: false)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.workout.source-status")
    }

    @ViewBuilder
    private func sourceFacts(_ snapshot: WorkoutSyncPayload) -> some View {
        if !snapshot.configured {
            Text("Hevy isn't connected to this server.")
        } else {
            if let failure = snapshot.failureCode {
                Text(failure.message).foregroundStyle(IronroadStyle.cream)
            } else if !snapshot.scanPending {
                Text(snapshot.lastCompletedSourceCheckAt == nil
                     ? "Waiting for the first Hevy check." : "Hevy check complete")
            }
            if snapshot.scanPending { Text("Checking for missed workouts.") }
        }

        VStack(alignment: .leading, spacing: 4) {
            if let date = snapshot.lastSourceContactAt {
                Text("Last source contact: \(formatted(date))")
            }
            if let date = snapshot.lastCompletedSourceCheckAt {
                Text("Last completed check: \(formatted(date))")
            }
            if let date = snapshot.lastSuccessfulImportAt {
                Text("Last workout import: \(formatted(date))")
            } else if snapshot.configured {
                Text("No workout import recorded yet.")
            }
        }

        if snapshot.queuedCount > 0 || snapshot.processingCount > 0 || snapshot.failedCount > 0 {
            Text("\(snapshot.queuedCount) queued · \(snapshot.processingCount) processing · \(snapshot.failedCount) waiting to retry")
            if snapshot.failedCount > 0, snapshot.failureCode == nil {
                Text("Some workouts couldn't be imported. Ironroad will retry.")
            }
        }
    }

    private func formatted(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }
}
