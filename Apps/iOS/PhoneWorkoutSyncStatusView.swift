import IronroadCore
import SwiftUI

/// Source events come from the server snapshot. Reading this card successfully
/// is a different event from contacting Hevy or importing a workout.
struct PhoneWorkoutSyncStatusView: View {
    @ObservedObject var viewModel: PhoneWorkoutSyncStatusViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.title)
                .font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(IronroadStyle.figure)

            if viewModel.isLastKnown {
                Text(Self.showingSaved)
                    .foregroundStyle(IronroadStyle.cream)
            }

            if let snapshot = viewModel.snapshot {
                sourceFacts(snapshot)
            } else if viewModel.readFailure == nil {
                Text(Self.nothingYet)
            }

            if let message = viewModel.errorMessage {
                Text(message).foregroundStyle(IronroadStyle.cream)
            }
            if let date = viewModel.lastSuccessfulUpdate {
                Text("\(Self.lastRead) \(Self.formatted(date))")
                    .foregroundStyle(IronroadStyle.muted)
            }
            Text(Self.readState(isLoading: viewModel.isLoading, hasSnapshot: viewModel.snapshot != nil))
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
        .containerIdentifier("phone.workout.source-status")
    }

    @ViewBuilder
    private func sourceFacts(_ snapshot: WorkoutSyncPayload) -> some View {
        ForEach(Self.standing(snapshot), id: \.words) { line in
            Text(line.words).foregroundStyle(line.isFailure ? IronroadStyle.cream : IronroadStyle.header)
        }

        VStack(alignment: .leading, spacing: 4) {
            ForEach(Self.contacts(snapshot), id: \.name) { contact in
                Text("\(contact.name): \(Self.formatted(contact.time))")
            }
            if Self.awaitsFirstImport(snapshot) { Text(Self.noImport) }
        }

        ForEach(Self.backlog(snapshot), id: \.self) { Text($0) }
    }

    static let title = "HEVY STATUS"
    static let showingSaved = "Showing saved source status."
    static let nothingYet = "Waiting for source status."
    static let noImport = "No workout import recorded yet."
    static let lastRead = "Status last read"

    static func readState(isLoading: Bool, hasSnapshot: Bool) -> String {
        isLoading ? "Reading source status…" : hasSnapshot ? "Source status loaded" : "No source status loaded"
    }

    struct Standing { let words: String; var isFailure = false }
    struct Contact { let name: String; let time: Date }

    static func standing(_ snapshot: WorkoutSyncPayload) -> [Standing] {
        guard snapshot.configured else { return [Standing(words: "Hevy isn't connected to this server.")] }
        var lines: [Standing] = []
        if let failure = snapshot.failureCode {
            lines.append(Standing(words: failure.message, isFailure: true))
        } else if !snapshot.scanPending {
            lines.append(Standing(words: snapshot.lastCompletedSourceCheckAt == nil
                                  ? "Waiting for the first Hevy check." : "Hevy check complete"))
        }
        if snapshot.scanPending { lines.append(Standing(words: "Checking for missed workouts.")) }
        return lines
    }

    static func contacts(_ snapshot: WorkoutSyncPayload) -> [Contact] {
        [("Last source contact", snapshot.lastSourceContactAt),
         ("Last completed check", snapshot.lastCompletedSourceCheckAt),
         ("Last workout import", snapshot.lastSuccessfulImportAt)]
            .compactMap { name, time in time.map { Contact(name: name, time: $0) } }
    }

    static func awaitsFirstImport(_ snapshot: WorkoutSyncPayload) -> Bool {
        snapshot.configured && snapshot.lastSuccessfulImportAt == nil
    }

    static func backlog(_ snapshot: WorkoutSyncPayload) -> [String] {
        guard snapshot.queuedCount > 0 || snapshot.processingCount > 0 || snapshot.failedCount > 0 else { return [] }
        var lines = ["\(snapshot.queuedCount) queued · \(snapshot.processingCount) processing · \(snapshot.failedCount) waiting to retry"]
        if snapshot.failedCount > 0, snapshot.failureCode == nil {
            lines.append("Some workouts couldn't be imported. Ironroad will retry.")
        }
        return lines
    }

    static func formatted(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }
}
