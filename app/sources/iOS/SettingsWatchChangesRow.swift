import SwiftUI

/// Whether the Watch may act by itself. Shown only with a Watch paired, or a
/// key of its own still out there.
struct SettingsWatchChangesRow: View {
    @ObservedObject var keeper: WatchGrantKeeper

    var body: some View {
        if keeper.isShown {
            Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.25)).frame(height: 1).padding(.horizontal, 12)
            Toggle(isOn: Binding(get: { keeper.isOn }, set: keeper.setOn)) {
                SettingsPreferenceLabel(title: WatchChangesCopy.title, detail: detail, icon: "applewatch")
            }
            .padding(.horizontal, 14).padding(.vertical, 15)
            .tint(IronroadStyle.phoneBronze)
            .accessibilityIdentifier("settings.watch-changes")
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
