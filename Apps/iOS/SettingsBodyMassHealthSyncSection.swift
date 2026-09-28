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
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Weigh-ins from Health")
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
                LabeledContent("Last synced") {
                    Text("\(kilograms.formatted(.number.precision(.fractionLength(0...3)))) kg · \(recordedAt.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityIdentifier("phone.settings.body-mass-health.last-synced")
            }
            if store.enabled, store.pendingSampleCount > 0 {
                Text("\(store.pendingSampleCount) weigh-in\(store.pendingSampleCount == 1 ? "" : "s") waiting to reach the server.")
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
                    .accessibilityIdentifier("phone.settings.body-mass-health.pending")
            }
        } header: {
            Text("From Apple Health").font(IronroadStyle.gameFont(size: 17))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Weigh-ins recorded in Apple Health are sent automatically, the same way a manual entry is. Enter a weight below any time to add another reading for the day.")
                if let error = store.errorMessage {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }
        }
        .listRowBackground(IronroadStyle.well)
    }
}
