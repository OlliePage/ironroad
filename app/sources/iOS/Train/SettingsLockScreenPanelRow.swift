import SwiftUI

/// The switch for the Lock Screen's panel, in the list on either device.
struct SettingsLockScreenPanelRow: View {
    let panel: TrainPanelHost
    let height: CGFloat
    @AppStorage(TrainPanelController.preferenceKey) private var isOn = true
    @State private var isAllowed = true
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        SettingsSwitchRow(title: WorkoutLogCopy.lockScreenPanel, detail: isAllowed ? WorkoutLogCopy.whileLocked : WorkoutLogCopy.liveActivitiesOff,
                          symbol: "lock", identifier: "phone.settings.lock-screen-panel", height: height, isOn: $isOn)
        // The player may have been to iOS's own Settings and back.
        .onChange(of: scenePhase, initial: true) { isAllowed = panel.isAllowed }
        .onChange(of: isOn) { panel.follow() }
    }
}
