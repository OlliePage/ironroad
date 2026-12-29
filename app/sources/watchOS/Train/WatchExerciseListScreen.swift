import IronroadCore
import SwiftUI

/// Every exercise, to swap the one in hand for or to add: the same list, order
/// and words as on the iPhone (`ExerciseListPresentation`), without a search.
/// One tap does it.
struct WatchExerciseListScreen: View {
    let train: WatchTrain
    /// A swap opens on what is like the one that leaves.
    @State private var showsAll = false

    var body: some View {
        if let list = train.list {
            let isAlike = list.leaving != nil && !showsAll && !list.alike.isEmpty
            WatchTrainPage { scale in
                ScrollView {
                    LazyVStack(spacing: scale(5)) {
                        head(list, scale)
                        if isAlike { alike(list, scale) }
                        ForEach(isAlike ? list.alike : list.matching("", skill: nil)) { row($0, list, scale) }
                        if list.exercises.isEmpty {
                            Text(train.homeWords).font(IronroadStyle.gameFont(size: scale(16))).foregroundStyle(WatchTrainColour.quiet)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, scale(16)).padding(.vertical, scale(6))
                        }
                        if isAlike {
                            Button(WorkoutLogCopy.allExercises) { showsAll = true }
                                .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 184, height: 43))
                                .accessibilityIdentifier("watch.train.list.all")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, scale(24))
                }
                .scrollIndicators(.hidden)
                // The whole list begins at its own top.
                .id(showsAll)
            }
            .containerIdentifier("watch.train.list")
            .task { await train.store.exerciseList.refresh() }
        }
    }

    private func head(_ list: ExerciseListPresentation, _ scale: WatchBoardScale) -> some View {
        VStack(alignment: .leading, spacing: scale(5)) {
            Button { train.closeList() } label: {
                WatchTrainArrow(isForward: false).stroke(Color(hex: 0xFFE7B0), lineWidth: scale(2.8)).frame(width: scale(5.4), height: scale(10.5))
            }
            .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 30, height: 30, corner: 15))
            .accessibilityIdentifier("watch.train.list.back")
            Text(list.leaving == nil ? WorkoutLogCopy.addExercise : WorkoutLogCopy.swapExercise)
                .font(IronroadStyle.gameFont(size: scale(20)))
                .foregroundStyle(WatchTrainColour.heading)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, scale(14)).padding(.top, scale(9))
    }

    /// Why these come first: the muscles they share with the one that leaves.
    private func alike(_ list: ExerciseListPresentation, _ scale: WatchBoardScale) -> some View {
        HStack(spacing: scale(3)) {
            Text(WorkoutLogCopy.sameMuscles).font(IronroadStyle.gameFont(size: scale(13))).foregroundStyle(WatchTrainColour.quiet)
                .lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            ForEach(list.skills, id: \.self) { SkillIcon(skill: $0).frame(width: scale(16), height: scale(16)) }
        }
        .padding(.horizontal, scale(14))
    }

    private func row(_ listing: TrainExerciseListing, _ list: ExerciseListPresentation, _ scale: WatchBoardScale) -> some View {
        let isHere = list.state(listing) == .alreadyHere, name = listing.shortName ?? listing.title
        return Button { train.choose(listing) } label: {
            HStack(spacing: scale(9)) {
                WatchTrainFrame(scale: scale) { WatchExerciseArt(templateID: listing.id) }
                VStack(alignment: .leading, spacing: scale(2)) {
                    IronroadStyle.wordsText(name, size: scale(name.count > 14 ? 16 : 18)).foregroundStyle(WatchTrainColour.cream)
                    IronroadStyle.wordsText(list.line(listing), size: scale(14)).foregroundStyle(WatchTrainColour.quiet)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, scale(5))
            }
            .modifier(WatchTrainCard(scale: scale, isFirst: false))
        }
        .buttonStyle(WatchCardButtonStyle())
        // It has sets to do here already.
        .disabled(isHere).opacity(isHere ? 0.5 : 1)
        .accessibilityIdentifier("watch.train.list.exercise")
    }
}
