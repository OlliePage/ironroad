import SwiftUI
import UIKit

/// The iPhone's one switch for everything the app does to the hand. It is on until the player turns it off.
enum Vibration {
    static let enabledKey = "ironroad.vibration.enabled"

    static func isOn(_ defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: enabledKey) as? Bool ?? true }

    @MainActor
    static func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat = 1) {
        if isOn() { UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: intensity) }
    }
}

/// The switch in Settings. Turned on, it lands one blow of the forge, so the player knows whether their iPhone lets it be felt.
struct VibrationRow: View {
    @AppStorage(Vibration.enabledKey) private var isOn = true
    @State private var haptics = ForgeHaptics()

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 13) {
                Image(systemName: "iphone.radiowaves.left.and.right").font(.system(size: 21, weight: .regular))
                    .foregroundStyle(IronroadStyle.header).frame(width: 29)
                VStack(alignment: .leading, spacing: 4) {
                    Text(SettingsCopy.vibrationTitle).font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                    Text(isOn ? SettingsCopy.vibrationOn : SettingsCopy.vibrationOff).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.muted)
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 15)
        .tint(IronroadStyle.phoneBronze)
        .onChange(of: isOn) { _, isOn in
            guard isOn else { return haptics.shutdown() }
            haptics.start()
            haptics.play(ForgeFeel(intensity: 1, sharpness: 0.6))
            haptics.play(ForgeFeel(intensity: 0.9, sharpness: 0.05, duration: 0.3, delay: 0.02, shape: .fade))
        }
        .onDisappear { haptics.shutdown() }
        .accessibilityIdentifier("phone.settings.vibration")
    }
}
