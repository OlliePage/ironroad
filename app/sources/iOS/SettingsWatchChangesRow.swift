import SwiftUI

/// Whether the Watch may act by itself. Shown only with a Watch paired, or a
/// key of its own still out there.
struct SettingsWatchChangesRow: View {
    @ObservedObject var keeper: WatchGrantKeeper

    var body: some View {
        if keeper.isShown {
            SettingsCard {
                SettingsSwitchRow(title: WatchChangesCopy.title, detail: detail, symbol: "applewatch", identifier: "settings.watch-changes",
                                  height: 62, isOn: Binding(get: { keeper.isOn }, set: keeper.setOn))
            }
        }
    }

    private var detail: String {
        if keeper.isOn { return keeper.obstacle.map(WatchChangesCopy.message) ?? WatchChangesCopy.on }
        return keeper.isTurningOff ? WatchChangesCopy.turningOff : WatchChangesCopy.off
    }
}

extension EnvironmentValues {
    /// Nil on the review screens, which have no Watch.
    @Entry var watchGrantKeeper: WatchGrantKeeper?
}
