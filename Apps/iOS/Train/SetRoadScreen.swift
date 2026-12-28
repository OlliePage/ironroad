import IronroadCore
import SwiftUI

/// A run, a walk or a row done as a set of a workout, while its clock runs: the
/// road or the river goes by over the clock. On iPhone it has the whole screen, and on iPad the
/// place of the sets. Nothing measures it here, so nobody is raced and no
/// distance is shown but the one the set asks for.
struct SetRoadScreen<Foot: View>: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let page: LiveWorkoutPresentation
    let clock: LiveWorkout.DistanceClock
    let road: SetRoad
    let isPad: Bool
    let sizes: SetTableSizes
    /// Nothing on iPad, whose page is inside the safe area already.
    var insets = EdgeInsets()
    /// A figure being typed on iPhone, which takes the button's place.
    @ViewBuilder let foot: Foot

    var body: some View {
        // Typing takes the room of the large clock.
        let isLarge = !isPad && place.panel == nil
        VStack(spacing: 0) {
            SetRoadScene(road: road, startedAt: clock.startedAt)
                // On iPad it gives way to the figures, in a short window.
                .frame(minHeight: isPad ? 200 : 318, maxHeight: isPad ? 440 : 318)
                .clipShape(RoundedRectangle(cornerRadius: isPad ? 10 : 0))
                .contentShape(Rectangle())
                .onTapGesture { place.panel = nil }
                .overlay(alignment: .topLeading) { shrink }
                .overlay(alignment: .bottom) { IronroadStyle.phoneBronze.frame(height: isPad ? 0 : 4) }
                .layoutPriority(1)
            DistanceFigures(place: place, page: page, row: clock.row, sizes: sizes, name: isPad ? nil : name, isLarge: isLarge,
                            clockSize: isPad && sizes.clock == SetTableSizes.pad.clock ? 148 : nil)
                .padding(.horizontal, isPad ? 4 : 22)
                .padding(.top, isPad ? 24 : 20)
            Spacer(minLength: 12).frame(maxHeight: isLarge ? 12 : .infinity)
            // The iPad has it along the foot, as it has a hold's.
            if !isPad, place.panel == nil {
                Button(WorkoutLogCopy.done) {
                    place.panel = nil
                    store.logDistance(clock.row)
                }
                .buttonStyle(TrainStartButtonStyle(height: sizes.button, text: sizes.buttonText))
                .modifier(TapsOnceStill())
                .accessibilityIdentifier("train.done")
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
            }
            foot
        }
        .padding(.bottom, insets.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isPad ? .clear : IronroadStyle.background)
        // Nothing behind it is touched.
        .contentShape(Rectangle())
        .containerIdentifier("train.set-road")
    }

    private var name: String? { page.workout.block(clock.row.block).map(page.name) }

    private var shrink: some View {
        Button { place.shrinkSetRoad(clock) } label: {
            TrainChevron().stroke(IronroadStyle.cream, lineWidth: 2.5)
                .frame(width: 16, height: 8)
                .frame(width: 52, height: 38)
                .background(TrainPalette.pill, in: Capsule())
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.set-road.shrink")
        .padding(.leading, 16)
        .padding(.top, isPad ? 12 : max(34, insets.top - 4))
    }
}

/// The road by the set's own clock, thirty pictures a second.
private struct SetRoadScene: View {
    let road: SetRoad
    let startedAt: Date
    @State private var art: JourneyArt?
    @Environment(\.workoutInstant) private var still

    var body: some View {
        ZStack {
            IronroadStyle.background
            if let art {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: still != nil)) { timeline in
                    let now = still ?? timeline.date
                    JourneyScene(instant: road.instant(seconds: now.timeIntervalSince(startedAt)), kit: road.kit, art: art,
                                 second: now.timeIntervalSinceReferenceDate)
                }
            }
        }
        .task { if art == nil { art = await JourneyArt.load(road.kit) } }
    }
}
