import IronroadCore
import SwiftUI

/// Rest on iPad: the whole window is the road. The time left is by far the
/// largest thing on it, with the next set in words under it. A tap anywhere but
/// on −15 and +15 goes to the sets.
struct PadTrainRest: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let workout: LiveWorkout
    let rest: LiveWorkout.Rest
    @Environment(\.workoutInstant) private var still
    @Environment(\.watchBeside) private var beside

    var body: some View {
        GeometryReader { proxy in
            let isWide = proxy.size.width >= 1_000
            let box = CGSize(width: isWide ? 216 : 180, height: 160)
            TimelineView(.periodic(from: rest.startedAt, by: 1)) { timeline in
                // A fifteen counts at once, not at the next second.
                let now = still ?? max(timeline.date, .now)
                let turn = RookRestTurn(workout: workout, rest: rest, now: now)
                let aside = place.dialogue.restLine(rest, workout: workout, now: now)
                ZStack(alignment: .top) {
                    RestRoadScene(workout: workout, light: RestRoad.light(rest, now: now))
                        .animation(still == nil ? .easeInOut(duration: 0.5) : nil, value: rest.endsAt)
                        .contentShape(Rectangle())
                        .onTapGesture { place.leaveRoad(store) }
                    if turn != nil, let rival = workout.rivalBody {
                        let above: CGFloat = isWide ? 506 : 596
                        let below: CGFloat = aside == nil ? 82 : 188
                        if proxy.size.height - above - below >= 142 {
                            RookRestScene(rival: rival, light: RestRoad.light(rest, now: now),
                                          above: above, below: below)
                        }
                    }
                    ZStack(alignment: .top) {
                        HStack(spacing: 0) {
                            fifteen("−15", id: "train.rest.less", by: -15, box: box, isWide: isWide)
                            RestClockFigure(rest: rest, now: now, size: isWide ? 290 : 230, readySize: 230, edge: 4)
                                .padding(.horizontal, 12)
                                .frame(maxWidth: .infinity)
                                .allowsHitTesting(false)
                            fifteen("+15", id: "train.rest.more", by: 15, box: box, isWide: isWide)
                        }
                        .frame(height: 226)
                        .padding(.top, 30)
                        HStack {
                            Button { place.leaveRoad(store) } label: {
                                TrainChevron().stroke(IronroadStyle.cream, lineWidth: 6)
                                    .frame(width: 44, height: 22)
                                    .frame(width: box.width, height: 96)
                                    .background(TrainPalette.pill, in: RoundedRectangle(cornerRadius: 18))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("train.road.back")
                            Spacer(minLength: 0)
                            if let beside { HeartChip(beside: beside, now: now, look: .pad(box.width, isWide: isWide)) }
                        }
                        .padding(.top, 246)
                        next
                            .frame(maxWidth: isWide ? 594 : .infinity)
                            // An iPad held upright has no room between the two boxes.
                            .padding(.top, isWide ? 282 : 372)
                            .allowsHitTesting(false)
                    }
                    .padding(.horizontal, 30)
                }
                .overlay(alignment: .bottom) {
                    RestRivalLine(place: place, workout: workout, rest: rest, now: now, turn: turn, aside: aside,
                                  isPad: true, isWide: isWide)
                }
                .clipped()
            }
        }
        .containerIdentifier("train.rest-road")
    }

    /// "82.5 kg × 8", the exercise, and which set of it.
    @ViewBuilder
    private var next: some View {
        let page = LiveWorkoutPresentation(workout: workout, reading: nil, road: nil)
        if let current = workout.current, let block = workout.block(current.block), let set = workout.row(current)?.set {
            VStack(spacing: 0) {
                if let words = WorkoutLogCopy.next(set, aim: page.aim(current), kind: page.kind(block)) {
                    IronroadStyle.numberText(words, size: 92)
                        .font(IronroadStyle.gameFont(size: 92))
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(height: 80)
                        .darkEdge(4)
                        .padding(.bottom, 14)
                        .accessibilityIdentifier("train.road.set")
                }
                IronroadStyle.wordsText(page.name(block), size: 42)
                    .closeLines(42, size: 42)
                    .fixedSize(horizontal: false, vertical: true)
                    .darkEdge(3)
                    .accessibilityIdentifier("train.road.name")
                if let words = page.nextUp?.place {
                    Text(words)
                        .font(IronroadStyle.gameFont(size: 30))
                        .frame(height: 34)
                        .darkEdge(3)
                }
            }
            .foregroundStyle(IronroadStyle.cream)
            .multilineTextAlignment(.center)
        }
    }

    private func fifteen(_ words: String, id: String, by seconds: TimeInterval, box: CGSize, isWide: Bool) -> some View {
        Button(words) { store.moveRest(by: seconds) }
            .buttonStyle(RoadButtonStyle(size: box, text: isWide ? 72 : 64, corner: 18, edge: 2, colour: IronroadStyle.cream))
            .accessibilityIdentifier(id)
    }
}
