import IronroadCore
import SwiftUI

/// Every routine, to open one or to make another: `Routines` and, for a player
/// with none, `RoutineFirst` on iPhone, and `PadRoutineList` on iPad.
struct RoutineListPage: View {
    let routines: [TrainRoutineCard]
    /// Those that came in with the last update.
    let newIDs: Set<String>
    /// There is a list of exercises to make one from.
    let canMake: Bool
    /// The shell's own title has the name there.
    var isPad = false
    let open: (String) -> Void
    let make: () -> Void
    let close: () -> Void

    /// The ready-made ones, which are there until the player has one of any kind.
    private var isFirst: Bool { routines.allSatisfy { $0.source == "starter" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !isPad { RoutineListTitle(size: 30, back: close).padding(.horizontal, 16) }
            GeometryReader { proxy in
                let columns = isPad ? max(1, Int(proxy.size.width / 330)) : 1
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if isFirst, !routines.isEmpty {
                            IronroadStyle.wordsText(routines.count == 3 ? "\(WorkoutLogCopy.threeToStart) \(WorkoutLogCopy.changeAnything)"
                                                        : WorkoutLogCopy.changeAnything, size: 26)
                                .foregroundStyle(IronroadStyle.cream)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: isPad ? 12 : 10, alignment: .top), count: columns),
                                  spacing: isPad ? 12 : 10) {
                            ForEach(routines, id: \.routineID, content: card)
                            if isPad, canMake { newCard }
                        }
                    }
                    .padding(EdgeInsets(top: 4, leading: isPad ? 0 : 16, bottom: isPad ? 20 : 130, trailing: isPad ? 0 : 16))
                }
                .scrollIndicators(.hidden)
            }
        }
        .overlay(alignment: .bottom) {
            if !isPad, canMake {
                Button(isFirst ? WorkoutLogCopy.makeYourOwn : WorkoutLogCopy.newRoutine, action: make)
                    .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
                    .accessibilityIdentifier("train.routines.new")
                    .padding(EdgeInsets(top: 20, leading: 16, bottom: 8, trailing: 16))
                    .background {
                        LinearGradient(stops: [.init(color: IronroadStyle.background.opacity(0), location: 0),
                                               .init(color: IronroadStyle.background, location: 0.26)], startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea(edges: .bottom)
                    }
            }
        }
        .containerIdentifier("train.routines")
    }

    private func card(_ routine: TrainRoutineCard) -> some View {
        Button { open(routine.routineID) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top, spacing: 10) {
                    IronroadStyle.wordsText(routine.title, size: routine.title.count > 24 ? 22 : 28)
                        .foregroundStyle(IronroadStyle.figure)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if routine.cameFromHevy { HevyMark() }
                }
                IronroadStyle.wordsText(WorkoutLogCopy.size(sets: routine.setCount, minutes: routine.minutes), size: 20)
                    .foregroundStyle(IronroadStyle.muted)
                RoutineUpdateMark(isNew: newIDs.contains(routine.routineID), isNewer: routine.isNewerInHevy == true, size: 18)
                HStack(spacing: 7) {
                    ForEach(Array(routine.templateIDs.prefix(5).enumerated()), id: \.offset) { _, id in
                        let shape = RoundedRectangle(cornerRadius: 7)
                        TrainExerciseArt(templateID: id, staysInside: true)
                            .frame(width: 48, height: 48)
                            // Five of them have to fit across an upright iPad's card.
                            .frame(maxWidth: 56, minHeight: 50, maxHeight: 50)
                            .background(TrainPalette.plainSet, in: shape)
                            .overlay { shape.strokeBorder(Color(hex: 0x3A3020)) }
                    }
                }
                .padding(.top, 6)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 10, trailing: 14))
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .background {
                let shape = RoundedRectangle(cornerRadius: 10)
                shape.fill(TrainPalette.card).overlay { shape.strokeBorder(TrainPalette.edge) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.routines.card")
    }

    private var newCard: some View {
        Button(action: make) {
            HStack(spacing: 12) {
                TrainPlus().stroke(lineWidth: 3).frame(width: 16, height: 16)
                Text(WorkoutLogCopy.anotherRoutine).font(IronroadStyle.gameFont(size: 24))
            }
            .foregroundStyle(IronroadStyle.figure)
            .frame(maxWidth: .infinity, minHeight: 136)
            .overlay {
                RoundedRectangle(cornerRadius: 10).strokeBorder(TrainPalette.currentEdge, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.routines.new")
    }
}

/// "Routines", with the way back before it.
struct RoutineListTitle: View {
    let size: CGFloat
    let back: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            RoutineBackButton(action: back)
            Text(WorkoutLogCopy.routines)
                .font(IronroadStyle.gameFont(size: size))
                .foregroundStyle(IronroadStyle.figure)
                .fixedSize()
        }
        .frame(minHeight: 46)
    }
}

/// The way to every routine, from TRAIN.
struct TrainRoutinesTile: View {
    let isPad: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(spacing: 4) {
                Image("NavLog").resizable().interpolation(.none).scaledToFit().frame(width: isPad ? 76 : 58, height: isPad ? 76 : 58)
                Text(WorkoutLogCopy.routines).font(IronroadStyle.gameFont(size: isPad ? 24 : 20)).foregroundStyle(IronroadStyle.cream)
            }
            .frame(maxWidth: .infinity)
            .frame(height: isPad ? 140 : 112)
            .background {
                let shape = RoundedRectangle(cornerRadius: 8)
                shape.fill(TrainPalette.card.opacity(0.93)).overlay { shape.strokeBorder(TrainPalette.edge) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.routines.open")
    }
}
