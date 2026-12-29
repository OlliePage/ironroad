import IronroadCore
import SwiftUI

/// The records of the workout just saved, by lift, where there is more than one, and in the same place and as large
/// each set that fell short of last time and what was left out.
struct FinishRecordList: View {
    let groups: [FinishRecordGroup]
    let sizes: FinishPrizes.Sizes

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 2) {
                    IronroadStyle.wordsText(group.name, size: sizes.name)
                        .font(IronroadStyle.gameFont(size: sizes.name))
                        .foregroundStyle(IronroadStyle.cream)
                    ForEach(group.records, id: \.kind) { record in
                        FinishRecordLine(note: WorkoutLogCopy.finishRecord(record.kind, weightKilograms: record.weightKilograms, load: record.load),
                                         figure: WorkoutLogCopy.finishRecordFigure(record.kind, record.figure, load: record.load),
                                         colour: IronroadStyle.figure, noteSize: sizes.note, figureSize: sizes.name, staysBeside: true)
                    }
                    ShortfallLines(group: group, noteSize: sizes.note, figureSize: sizes.name)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerIdentifier("train.finish.records")
    }
}

/// "Set 3" and "80 kg × 6, was 82.5 kg × 8", then "Left out" and "2 of 4 sets". The finish and the Log draw the same.
struct ShortfallLines: View {
    let group: FinishRecordGroup
    let noteSize: CGFloat
    let figureSize: CGFloat

    var body: some View {
        ForEach(group.worse.indices, id: \.self) { index in
            FinishRecordLine(note: WorkoutLogCopy.setName(group.worse[index].number), figure: WorkoutLogCopy.was(group.worse[index]),
                             colour: IronroadStyle.lagging, noteSize: noteSize, figureSize: figureSize)
        }
        if let leftOut = group.leftOut {
            FinishRecordLine(note: WorkoutLogCopy.leftOutHead, figure: WorkoutLogCopy.leftOut(leftOut), colour: IronroadStyle.lagging,
                             noteSize: noteSize, figureSize: figureSize)
        }
    }
}

/// Its figure at the right, or on a line of its own where the two have no room side by side. Neither shrinks or is cut.
struct FinishRecordLine: View {
    let note: String
    let figure: String
    let colour: Color
    let noteSize: CGFloat
    let figureSize: CGFloat
    /// A record's note is long and its figure short, so there the note takes the second line.
    var staysBeside = false

    var body: some View {
        if staysBeside { beside } else { either }
    }

    private var beside: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            label
            Spacer(minLength: 0)
            value.lineLimit(1).fixedSize()
        }
    }

    private var either: some View {
        ViewThatFits(in: .horizontal) {
            beside
            VStack(alignment: .leading, spacing: 2) {
                label
                value.multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private var label: some View {
        IronroadStyle.wordsText(note, size: noteSize)
            .font(IronroadStyle.gameFont(size: noteSize))
            .foregroundStyle(IronroadStyle.muted)
    }

    private var value: some View {
        IronroadStyle.wordsText(figure, size: figureSize)
            .font(IronroadStyle.gameFont(size: figureSize))
            .foregroundStyle(colour)
    }
}
