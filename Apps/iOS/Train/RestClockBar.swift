import IronroadCore
import SwiftUI

/// The rest between two sets, along the foot of the workout: what is left of
/// it, and fifteen seconds either way. It is worked out from when it began and
/// when it ends, so it is right after the app has been away.
struct RestClockBar: View {
    let rest: LiveWorkout.Rest
    /// How long it was to be. The line is a share of this, so a fifteen shows on it.
    let length: TimeInterval
    let isPad: Bool
    /// Under 760 points the iPad's two buttons are narrower.
    let isNarrow: Bool
    /// Said once, ever: why a locked phone will be quiet.
    let notice: String?
    /// The clock was tapped: back to the road.
    let openRoad: () -> Void
    let move: (TimeInterval) -> Void
    @Environment(\.workoutInstant) private var still

    static let padHeight: CGFloat = 104

    var body: some View {
        TimelineView(.periodic(from: rest.startedAt, by: 1)) { timeline in
            let left = max(0, rest.endsAt.timeIntervalSince(still ?? timeline.date)).rounded(.up)
            VStack(spacing: 0) {
                GeometryReader { proxy in
                    TrainPalette.rest
                        .frame(width: proxy.size.width * min(1, left / max(1, length)))
                        .animation(still == nil ? .linear(duration: 1) : nil, value: left)
                }
                .frame(height: isPad ? 5 : 4)
                if let notice {
                    IronroadStyle.wordsText(notice, size: isPad ? 22 : 17)
                        .font(IronroadStyle.gameFont(size: isPad ? 22 : 17))
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .accessibilityIdentifier("train.rest.alerts-off")
                }
                HStack(spacing: 8) {
                    button("−15", id: "train.rest.less", by: -15)
                    Text(left > 0 ? WorkoutLogCopy.clock(left) : WorkoutLogCopy.ready)
                        .font(IronroadStyle.gameFont(size: isPad ? 88 : 58))
                        .foregroundStyle(IronroadStyle.figure)
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                        .frame(height: isPad ? 76 : 52)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: openRoad)
                        .accessibilityIdentifier("train.rest")
                    button("+15", id: "train.rest.more", by: 15)
                }
                .padding(.horizontal, isPad ? 18 : 16)
                .padding(.top, isPad ? 11 : 13)
                .padding(.bottom, isPad ? 12 : 19)
            }
        }
        .containerIdentifier("train.rest-bar")
    }

    private func button(_ words: String, id: String, by seconds: TimeInterval) -> some View {
        let width: CGFloat = isPad ? isNarrow ? 170 : 196 : 74
        return Button(words) { move(seconds) }
            .buttonStyle(TrainQuietButtonStyle(width: width, height: isPad ? 76 : 52, text: isPad ? 38 : 18))
            .frame(width: width)
            .accessibilityIdentifier(id)
    }
}
