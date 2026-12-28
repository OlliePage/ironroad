import IronroadCore
import SwiftUI

/// TRAIN on an iPad with room for two columns: every routine at the left, the
/// chosen one at the right. A tap on the card opens that routine's own page.
struct PadTrainPage: View {
    let home: TrainHomePayload
    let newIDs: Set<String>
    let chosen: TrainRoutineCard?
    let snapshots: [SkillSnapshot]
    let layout: TrainPageLayout
    let start: (String) -> Void
    let choose: (String) -> Void
    let open: (String) -> Void
    let startEmpty: (() -> Void)?
    /// The page of all the routines. Nil on a server with no exercises to make one from.
    let openList: (() -> Void)?
    var openExercises: (() -> Void)?

    private let sizes = TrainSizes.pad

    var body: some View {
        HStack(alignment: .top, spacing: layout.work.minX - (layout.exercises?.maxX ?? 0)) {
            ScrollView {
                TrainRoutineList(routines: home.routines, newIDs: newIDs, chosenID: chosen?.routineID, isEmpty: home.routines.isEmpty,
                                 sizes: sizes, choose: choose)
            }
            .scrollIndicators(.hidden)
            .frame(width: layout.exercises?.width)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let startEmpty { EmptyWorkoutCard(sizes: sizes, start: startEmpty) }
                    if let chosen {
                        TrainRoutineBigCard(card: chosen, sizes: sizes, start: { start(chosen.routineID) },
                                            open: { open(chosen.routineID) })
                        TrainInReach(levels: chosen.inReach, record: chosen.recordInReach, snapshots: snapshots, sizes: sizes)
                    }
                    if openExercises != nil || openList != nil {
                        HStack(spacing: sizes.tileGap) {
                            if let openExercises { TrainExercisesTile(isPad: true, open: openExercises) }
                            if let openList { TrainRoutinesTile(isPad: true, open: openList) }
                        }
                        .padding(.top, chosen == nil ? 0 : sizes.tileGap)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}
