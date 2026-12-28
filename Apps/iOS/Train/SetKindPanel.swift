import IronroadCore
import SwiftUI

/// What kind of set this is, and the way to take it out of the workout.
struct SetKindPanel: View {
    /// The kinds of the exercise's sets, and which of them this is.
    let kinds: [String]
    let index: Int
    let isCard: Bool
    let choose: (String) -> Void
    let remove: () -> Void

    static let cardSize = CGSize(width: 340, height: 5 * 62 + 8)

    var body: some View {
        VStack(spacing: 0) {
            if !isCard {
                Capsule().fill(TrainPalette.quietEdge).frame(width: 44, height: 5).padding(.top, 11)
                Text(WorkoutLogCopy.setType)
                    .font(IronroadStyle.gameFont(size: 26))
                    .foregroundStyle(IronroadStyle.muted)
                    .frame(height: 52)
            }
            row(mark("warmup"), "warmup", WorkoutLogCopy.warmUp)
            row(mark("normal"), "normal", WorkoutLogCopy.normalSet)
            row(mark("failure"), "failure", WorkoutLogCopy.failureSet)
            row(mark("dropset"), "dropset", WorkoutLogCopy.dropSet)
            row("×", nil, WorkoutLogCopy.removeSet)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, isCard ? 4 : 0)
        .containerIdentifier("train.panel.kind")
    }

    /// The number this set would have as that kind.
    private func mark(_ kind: String) -> String {
        var kinds = kinds
        kinds[index] = kind
        return SetComparison.marks(kinds)[index]
    }

    private func row(_ mark: String, _ kind: String?, _ words: String) -> some View {
        Button { kind.map(choose) ?? remove() } label: {
            HStack(spacing: isCard ? 14 : 24) {
                Text(mark)
                    .font(IronroadStyle.gameFont(size: isCard ? 32 : 23))
                    .foregroundStyle(kind.map(TrainPalette.mark) ?? TrainPalette.failure)
                    .frame(width: isCard ? 46 : 32, height: isCard ? 46 : 32)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: isCard ? 10 : 7)
                        shape.fill(TrainPalette.well).overlay { shape.strokeBorder(TrainPalette.blockEdge) }
                    }
                Text(words)
                    .font(IronroadStyle.gameFont(size: isCard ? 26 : 24))
                    .foregroundStyle(IronroadStyle.cream)
                Spacer(minLength: 0)
                if let kind, kind == kinds[index] {
                    TrainCheck().stroke(TrainPalette.good, lineWidth: isCard ? 4 : 3.7)
                        .frame(width: isCard ? 22 : 17, height: isCard ? 16 : 12)
                        .padding(.trailing, isCard ? 2 : 2.5)
                }
            }
            .frame(height: isCard ? 62 : 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { if !isCard || kind != "warmup" { TrainPalette.line.frame(height: 1) } }
        .accessibilityIdentifier("train.kind.\(kind ?? "remove")")
    }
}
