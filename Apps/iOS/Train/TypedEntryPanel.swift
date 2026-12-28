import IronroadCore
import SwiftUI

/// A distance or a time, typed instead of run by the clock.
struct TypedEntryPanel: View {
    let field: TrainPlace.EntryField
    let set: LoggedSet
    let place: TrainPlace
    let isCard: Bool
    let keepDistance: (Double) -> Void
    let keepTime: (Double) -> Void

    static let cardSize = CGSize(width: 260, height: 96)

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            switch field {
            case .distance:
                TrainNumberField(place: place, shown: set.distanceMetres.map(WorkoutLogCopy.number) ?? "0", size: 46,
                                 keyboard: isCard ? .numbersAndPunctuation : .decimalPad, isTypedAtOnce: true) { DistanceEntry.metres($0).map(keepDistance) }
                    .accessibilityIdentifier("train.typed")
                Text(WorkoutLogCopy.metresHead)
                    .font(IronroadStyle.gameFont(size: 26))
                    .foregroundStyle(IronroadStyle.muted)
            case .time:
                TrainNumberField(place: place, shown: WorkoutLogCopy.clock(set.durationSeconds ?? 0), size: 46,
                                 keyboard: isCard ? .numbersAndPunctuation : .numberPad, isTypedAtOnce: true, format: DistanceEntry.shown) {
                    DistanceEntry.seconds($0).map(keepTime)
                }
                .accessibilityIdentifier("train.typed")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, isCard ? 24 : 22)
        .containerIdentifier("train.panel.entry")
    }
}
