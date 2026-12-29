import SwiftUI

/// The switch for the Lock Screen's panel, in the list on either device.
struct SettingsLockScreenPanelRow: View {
    let panel: TrainPanelHost
    /// How high an iPad's rows are. Nil on an iPhone.
    var padHeight: CGFloat?
    @AppStorage(TrainPanelController.preferenceKey) private var isOn = true
    @State private var isAllowed = true
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let padHeight {
                PadSettingsRow(title: WorkoutLogCopy.lockScreenPanel, detail: detail, symbol: "lock", height: padHeight,
                               control: .init(isOn: $isOn, identifier: Self.identifier), open: nil)
            } else {
                Toggle(isOn: $isOn) {
                    SettingsPreferenceLabel(title: WorkoutLogCopy.lockScreenPanel, detail: detail, icon: "lock")
                }
                .padding(.horizontal, 14).padding(.vertical, 15)
                .tint(IronroadStyle.phoneBronze)
                .accessibilityIdentifier(Self.identifier)
            }
        }
        // The player may have been to iOS's own Settings and back.
        .onChange(of: scenePhase, initial: true) { isAllowed = panel.isAllowed }
        .onChange(of: isOn) { panel.follow() }
    }

    private static let identifier = "phone.settings.lock-screen-panel"

    private var detail: String { isAllowed ? WorkoutLogCopy.whileLocked : WorkoutLogCopy.liveActivitiesOff }
}
