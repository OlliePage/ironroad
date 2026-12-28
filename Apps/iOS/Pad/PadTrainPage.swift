import IronroadCore
import SwiftUI

/// TRAIN on an iPad with room for two columns: every routine at the left, the
/// chosen one at the right. A tap on the card opens that routine's own page.
struct PadTrainPage: View {
    let home: TrainHomePayload
    let chosen: TrainRoutineCard?
    let snapshots: [SkillSnapshot]
    let layout: TrainPageLayout
    let start: (String) -> Void
    let choose: (String) -> Void
    let open: (String) -> Void

    private let sizes = TrainSizes.pad

    var body: some View {
        HStack(alignment: .top, spacing: layout.work.minX - (layout.exercises?.maxX ?? 0)) {
            ScrollView {
                TrainRoutineList(routines: home.routines, chosenID: chosen?.routineID, isEmpty: home.routines.isEmpty,
                                 sizes: sizes, choose: choose)
            }
            .scrollIndicators(.hidden)
            .frame(width: layout.exercises?.width)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let chosen {
                        TrainRoutineBigCard(card: chosen, sizes: sizes, start: { start(chosen.routineID) },
                                            open: { open(chosen.routineID) })
                        TrainInReach(levels: chosen.inReach, snapshots: snapshots, sizes: sizes)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}
