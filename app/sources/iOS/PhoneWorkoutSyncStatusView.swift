import IronroadCore
import SwiftUI

/// Source events come from the server snapshot. Reading this card successfully
/// is a different event from contacting Hevy or importing a workout.
struct PhoneWorkoutSyncStatusView: View {
    @ObservedObject var viewModel: PhoneWorkoutSyncStatusViewModel

    var body: some View {
        SourceStatusCard(badge: .hevy, title: Self.title) {
            if viewModel.isLastKnown { PadSettingsWords(Self.showingSaved) }
            if let snapshot = viewModel.snapshot {
                ForEach(Self.standing(snapshot), id: \.message) { PadSettingsWords($0.message, colour: $0.isFailure ? IronroadStyle.decayText : IronroadStyle.cream) }
                ForEach(Self.contacts(snapshot), id: \.name) { SourceStatusFact(name: $0.name, value: Self.formatted($0.time)) }
                if Self.awaitsFirstImport(snapshot) { PadSettingsWords(Self.noImport) }
                ForEach(Self.backlog(snapshot), id: \.self) { PadSettingsWords($0) }
            } else if viewModel.readFailure == nil {
                PadSettingsWords(Self.nothingYet)
            }
            if let message = viewModel.errorMessage { PadSettingsWords(message) }
            if let date = viewModel.lastSuccessfulUpdate {
                PadSettingsWords("\(Self.lastRead) \(Self.formatted(date))", size: 17, colour: IronroadStyle.muted)
            }
            PadSettingsWords(Self.readState(isLoading: viewModel.isLoading, hasSnapshot: viewModel.snapshot != nil), size: 17,
                             colour: IronroadStyle.muted)
            if let message = viewModel.cacheErrorMessage { PadSettingsWords(message) }
        }
        .containerIdentifier("phone.workout.source-status")
    }

    static let title = "Hevy"
    static let showingSaved = "Showing saved source status."
    static let nothingYet = "Waiting for source status."
    static let noImport = "No workout import recorded yet."
    static let lastRead = "Status last read"

    static func readState(isLoading: Bool, hasSnapshot: Bool) -> String {
        isLoading ? "Reading source status…" : hasSnapshot ? "Source status loaded" : "No source status loaded"
    }

    struct Standing { let message: String; var isFailure = false }
    struct Contact { let name: String; let time: Date }

    static func standing(_ snapshot: WorkoutSyncPayload) -> [Standing] {
        guard snapshot.configured else { return [Standing(message: "Hevy isn't connected.")] }
        var lines: [Standing] = []
        if let failure = snapshot.failureCode {
            lines.append(Standing(message: failure.message, isFailure: true))
        } else if !snapshot.scanPending {
            lines.append(Standing(message: snapshot.lastCompletedSourceCheckAt == nil
                                  ? "Waiting for the first Hevy check." : "Hevy check complete"))
        }
        if snapshot.scanPending { lines.append(Standing(message: "Checking for missed workouts.")) }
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
