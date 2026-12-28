import ActivityKit
import IronroadCore
import SwiftUI
import WidgetKit

/// TRAIN's panel on the Lock Screen, and the same in the Dynamic Island.
struct TrainLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TrainActivityAttributes.self) { context in
            TrainPanelView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(TrainPanelPalette.panel)
                .activitySystemActionForegroundColor(TrainPanelPalette.gold)
                .widgetURL(TrainPanelLink.url)
        } dynamicIsland: { context in
            switch context.state.body {
            case .lift(let lift): Self.island(lift, clock: TrainPanelState.clock(lift.rest, isStale: context.isStale))
            }
        }
    }

    /// Open, it is the panel without its bar, which has no room under the camera.
    private static func island(_ lift: TrainPanelState.Lift, clock: TrainPanelState.Clock) -> DynamicIsland {
        DynamicIsland {
            DynamicIslandExpandedRegion(.leading) {
                TrainPanelPicture(asset: lift.picture, side: TrainPanelPicture.inIsland)
            }
            DynamicIslandExpandedRegion(.trailing) {
                if clock != .none { TrainPanelRest(clock: clock, size: 30) }
            }
            DynamicIslandExpandedRegion(.center) {
                TrainPanelWords(lift: lift, isClose: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            DynamicIslandExpandedRegion(.bottom) { TrainPanelButtons(lift: lift, clock: clock) }
        } compactLeading: {
            TrainPanelPicture(asset: lift.picture, side: TrainPanelPicture.compact)
        } compactTrailing: {
            if clock != .none {
                TrainPanelClock(clock: clock, size: 15, weight: .semibold)
            } else if let count = lift.next?.count {
                Text(count).font(.system(size: 15, weight: .semibold)).foregroundStyle(TrainPanelPalette.clock)
            }
        } minimal: {
            if clock != .none {
                TrainPanelClock(clock: clock, size: 12, weight: .semibold)
            } else {
                TrainPanelPicture(asset: lift.picture, side: TrainPanelPicture.compact)
            }
        }
        .widgetURL(TrainPanelLink.url)
    }
}
