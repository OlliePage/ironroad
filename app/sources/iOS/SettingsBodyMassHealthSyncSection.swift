import IronroadCore
import SwiftUI

/// Weigh-ins from Apple Health, built like `SettingsCardioSection`: a toggle
/// and the connection state. Lives on the Body weight screen itself, beside
/// the manual field it never replaces — turning this on does not hide or
/// disable manual entry. Every reading, from either source, is simply
/// averaged into the same seven-day window; entering a weight adds another
/// reading rather than overriding a Health one, or vice versa.
struct SettingsBodyMassHealthSyncSection: View {
    @ObservedObject var store: BodyMassHealthSyncStore

    var body: some View {
        Section {
            Toggle(
                isOn: Binding(
                    get: { store.enabled },
                    set: { enabled in
                        Task { await store.setEnabled(enabled) }
                    }
                )
            ) {
                HStack(spacing: 10) {
                    Image(systemName: "scalemass")
                        .font(.system(size: 22))
                        .foregroundStyle(IronroadStyle.progress)
                        .frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(SettingsCopy.weighIns)
                            .foregroundStyle(IronroadStyle.cream)
                        Text(store.state.title)
                            .font(.system(size: 11))
                            .lineLimit(2, reservesSpace: true)
                            .foregroundStyle(IronroadStyle.muted)
                    }
                }
            }
            .tint(IronroadStyle.progress)
            .accessibilityIdentifier("phone.settings.body-mass-health.toggle")

            if store.enabled, let recordedAt = store.lastRecordedAt, let kilograms = store.lastRecordedKilograms {
                LabeledContent(SettingsCopy.lastSynced) {
                    Text("\(PhoneBodyMassScreen.weight(kilograms)) · \(PhoneBodyMassScreen.date(recordedAt))")
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityIdentifier("phone.settings.body-mass-health.last-synced")
            }
            if store.enabled, store.pendingSampleCount > 0 {
                Text(SettingsCopy.weighInsWaiting(store.pendingSampleCount))
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
                    .accessibilityIdentifier("phone.settings.body-mass-health.pending")
            }
        } header: {
            Text(SettingsCopy.fromAppleHealth).font(IronroadStyle.gameFont(size: 17))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                IronroadStyle.wordsText(SettingsCopy.weighInRule, size: 17)
                if let error = store.errorMessage {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }
        }
        .listRowBackground(IronroadStyle.well)
    }
}
