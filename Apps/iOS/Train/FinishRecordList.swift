import IronroadCore
import SwiftUI

/// The records of the workout just saved, by lift, where there is more than one.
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
                    ForEach(group.records, id: \.kind) { line($0) }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerIdentifier("train.finish.records")
    }

    private func line(_ record: FinishRecordGroup.Record) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            IronroadStyle.numberText(WorkoutLogCopy.finishRecord(record.kind, weightKilograms: record.weightKilograms, load: record.load), size: sizes.note)
                .font(IronroadStyle.gameFont(size: sizes.note))
                .foregroundStyle(IronroadStyle.muted)
            Spacer(minLength: 0)
            IronroadStyle.numberText(WorkoutLogCopy.finishRecordFigure(record.kind, record.figure, load: record.load), size: sizes.name)
                .font(IronroadStyle.gameFont(size: sizes.name))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .fixedSize()
        }
    }
}
