import IronroadCore
import SwiftUI

/// The player's routines as plain rows, the one done last at the top.
struct TrainRoutineList: View {
    let routines: [TrainRoutineCard]
    /// Those that came in with the last update.
    let newIDs: Set<String>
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
                ZStack(alignment: .leading) {
                    // As high as before it was chosen, or a long name's row would shrink and move those under it.
                    if isChosen { words(card, isChosen: false).hidden() }
                    words(card, isChosen: isChosen)
                }
                .padding(.vertical, sizes.rowInset.words)
                // Not a Spacer, whose own gap would take from the room a long name has.
                .frame(maxWidth: .infinity, alignment: .leading)
                if card.cameFromHevy { HevyMark() }
            }
            .padding(.leading, sizes.rowInset.leading)
            .padding(.trailing, sizes.rowInset.trailing)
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

    private func words(_ card: TrainRoutineCard, isChosen: Bool) -> some View {
        VStack(alignment: .leading, spacing: sizes.rowWordsGap) {
            IronroadStyle.wordsText(card.title, size: 26)
                .lineSpacing(1)
                .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
            if !isChosen {
                IronroadStyle.wordsText(WorkoutLogCopy.size(sets: card.setCount, minutes: card.minutes), size: sizes.rowFacts)
                    .foregroundStyle(IronroadStyle.muted)
            }
            RoutineUpdateMark(isNew: newIDs.contains(card.routineID), isNewer: card.isNewerInHevy == true, size: sizes.rowFacts)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func ground(_ colour: Color, edge: Color, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 8).fill(colour)
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(edge, lineWidth: width) }
    }
}

extension TrainRoutineCard {
    /// An older server says so only of one the player has not changed.
    var cameFromHevy: Bool { isFromHevy ?? (source == "hevy") }
}

/// The badge of a routine, or a workout, that came from Hevy.
struct HevyMark: View {
    var size: CGFloat = 34
    /// As small as a word on a line, where the square would be too tall.
    var isTag = false

    var body: some View {
        Text("Hevy")
            .font(.system(size: size * 9.5 / 34, weight: .bold))
            .foregroundStyle(Color(hex: 0x111111))
            .fixedSize()
            .padding(.horizontal, isTag ? 4 : 0)
            .frame(width: isTag ? nil : size, height: isTag ? 13 : size)
            .background(.white, in: RoundedRectangle(cornerRadius: isTag ? 4 : LogBadgeMark.radius(size)))
    }
}
