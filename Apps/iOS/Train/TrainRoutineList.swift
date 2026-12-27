import IronroadCore
import SwiftUI

/// The player's routines as plain rows, the one done last at the top.
struct TrainRoutineList: View {
    let routines: [TrainRoutineCard]
    /// iPad: the row of the routine in the card, which says nothing the card does.
    let chosenID: String?
    /// The player has none at all, which is not the same as none left to list.
    let isEmpty: Bool
    let sizes: TrainSizes
    let choose: (String) -> Void

    var body: some View {
        VStack(spacing: sizes.rowGap) {
            if isEmpty {
                HStack(spacing: 12) {
                    HevyMark()
                    Text(WorkoutLogCopy.noRoutines)
                        .font(IronroadStyle.gameFont(size: 20))
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 58)
                .background { ground(TrainPalette.card, edge: TrainPalette.edge, width: 1) }
                .containerIdentifier("train.no-routines")
            }
            ForEach(routines, id: \.routineID) { row($0) }
        }
    }

    private func row(_ card: TrainRoutineCard) -> some View {
        let isChosen = card.routineID == chosenID
        return Button { choose(card.routineID) } label: {
            HStack(spacing: sizes.row > 60 ? 12 : 10) {
                TrainExerciseArt(templateID: card.templateIDs.first)
                    .frame(width: sizes.rowPicture, height: sizes.rowPicture)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title)
                        .font(IronroadStyle.gameFont(size: 26))
                        .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
                    if !isChosen {
                        Text(WorkoutLogCopy.size(sets: card.setCount, minutes: card.minutes))
                            .font(IronroadStyle.gameFont(size: sizes.rowFacts))
                            .foregroundStyle(IronroadStyle.muted)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if card.source == "hevy" { HevyMark() }
            }
            .padding(sizes.rowPadding)
            .frame(minHeight: sizes.row)
            .background {
                if isChosen { ground(TrainPalette.chosenRow, edge: IronroadStyle.figure, width: 2) }
                else { ground(sizes.row > 60 ? TrainPalette.row : TrainPalette.card, edge: TrainPalette.edge, width: 1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.routine.\(card.routineID)")
    }

    private func ground(_ colour: Color, edge: Color, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 8).fill(colour)
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(edge, lineWidth: width) }
    }
}

/// The badge of a routine that is kept in Hevy, or a workout that came from it.
struct HevyMark: View {
    var size: CGFloat = 34

    var body: some View {
        Text("Hevy")
            .font(.system(size: size * 9.5 / 34, weight: .bold))
            .foregroundStyle(Color(hex: 0x111111))
            .frame(width: size, height: size)
            .background(.white, in: RoundedRectangle(cornerRadius: LogBadgeMark.radius(size)))
    }
}
