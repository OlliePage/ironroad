import SwiftUI

/// Which of the two lists is open. Each way in remembers its own until the app is closed.
enum ChooserList: String, CaseIterable { case routines, exercises }

/// Routines | Exercises, across the width of the page.
struct ChooserSwitch: View {
    @Binding var list: ChooserList

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        HStack(spacing: 0) {
            ForEach(ChooserList.allCases, id: \.self) { choice in
                let isChosen = choice == list
                Button { list = choice } label: {
                    Text(choice == .routines ? WorkoutLogCopy.routines : WorkoutLogCopy.exercisesHead)
                        .font(IronroadStyle.gameFont(size: 22))
                        .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.muted)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background { if isChosen { Color(hex: 0x77502B) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chooser.\(choice.rawValue)")
            }
        }
        .background(Color(hex: 0x1B160E))
        .clipShape(shape)
        .overlay { shape.strokeBorder(TrainPalette.edge) }
    }
}
