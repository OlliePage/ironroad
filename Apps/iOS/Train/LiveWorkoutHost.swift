import IronroadCore
import SwiftUI

/// The one place a workout is drawn. It is in front, or shrunk to a bar with
/// the app behind it. It stands at one place in the tree for a page and for a
/// whole window, because two would lose the scroll and the open panel when an
/// iPad's window changes.
struct LiveWorkoutHost: ViewModifier {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let layout: ShellLayout
    let isInFront: Bool

    private var isPad: Bool { layout.style == .pad }

    func body(content: Content) -> some View {
        content
            .overlay {
                if let workout = store.workout {
                    GeometryReader { proxy in
                        let frame = layout.workoutFrame(.page, in: proxy.size)
                        LiveWorkoutOutline(workout: workout, isInFront: isInFront, isPad: isPad, contentPadding: layout.contentPadding,
                                           shrink: { place.isWorkoutOpen = false })
                            .frame(width: frame.width, height: frame.height)
                            .background { if !isPad { IronroadStyle.background.ignoresSafeArea() } }
                            // On iPhone it slides down behind its bar. On iPad it is a page, and pages change in place.
                            .offset(x: frame.minX, y: frame.minY + (isInFront || isPad ? 0 : proxy.size.height * 0.5))
                            .opacity(isInFront ? 1 : 0)
                            .allowsHitTesting(isInFront)
                        if let bar = layout.liveBar {
                            LiveWorkoutBar(workout: workout, isPad: isPad, open: { place.isWorkoutOpen = true })
                                .frame(width: bar.width)
                                .fixedSize(horizontal: false, vertical: true)
                                .onGeometryChange(for: CGFloat.self, of: \.size.height) { place.barHeight = $0 }
                                // The shell stands this far in from the window.
                                .offset(x: bar.minX + ShellLayout.outerMargin, y: bar.minY)
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.28), value: isInFront)
                    .animation(nil, value: layout.style)
                }
            }
    }
}

/// The workout until its set table is in (`sh-train-set-table`): what is in it,
/// in order, and how long it has gone on.
private struct LiveWorkoutOutline: View {
    let workout: LiveWorkout
    let isInFront: Bool
    let isPad: Bool
    let contentPadding: CGFloat
    let shrink: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // On iPad the page's own title says both, and any tab leaves.
            if !isPad { header }
            GeometryReader { proxy in
                let layout = TrainPageLayout.make(size: proxy.size)
                ScrollView {
                    VStack(spacing: 8) { ForEach(workout.blocks) { row($0) } }
                        .padding(.vertical, isPad ? 8 : 12)
                }
                .scrollIndicators(.hidden)
                .frame(width: layout.exercises?.width)
            }
            .padding(.horizontal, isPad ? contentPadding : 16)
        }
        // Shrunk, it is still there to come back to, so it must not be found as open.
        .containerIdentifier(isInFront ? "train.workout" : "train.workout.shrunk")
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: shrink) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 0))
                    path.addLine(to: CGPoint(x: 8, y: 8))
                    path.addLine(to: CGPoint(x: 16, y: 0))
                }
                .stroke(IronroadStyle.cream, lineWidth: 2.5)
                .frame(width: 16, height: 8)
                .padding(.leading, 8)
                .frame(width: 44, height: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.shrink")
            Spacer(minLength: 0)
            Text(workout.title)
                .font(IronroadStyle.gameFont(size: 26))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
            WorkoutClock(startedAt: workout.startedAt)
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize()
            Spacer(minLength: 0)
            // As wide as the chevron, so the title stands in the middle.
            Color.clear.frame(width: 44, height: 1)
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 16)
    }

    private func row(_ block: LiveWorkout.Block) -> some View {
        let isCurrent = workout.current?.block == block.id
        return HStack(spacing: isPad ? 8 : 10) {
            TrainExerciseArt(templateID: block.templateID).frame(width: 48, height: 48)
            Text(block.title)
                .font(IronroadStyle.gameFont(size: isPad ? 19 : 20))
                .foregroundStyle(isCurrent ? IronroadStyle.figure : IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 10))
        .frame(minHeight: isPad ? 84 : 64)
        .background {
            RoundedRectangle(cornerRadius: 8).fill(isCurrent ? TrainPalette.chosenRow : TrainPalette.row)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(isCurrent ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isCurrent ? 2 : 1)
                }
        }
    }
}
