import IronroadCore
import SwiftUI

/// Atrophy's manual pause: a toggle plus its detail rows, built like
/// `SettingsCardioSection` in `SettingsScreen.swift`. Not wired there yet --
/// the integrator adds the "Atrophy" / "Pause decay" link (id "decay") once
/// both builds land.
struct SettingsDecayPauseSection: View {
    @ObservedObject var store: PhoneDecayPauseStore

    var body: some View {
        Section {
            Toggle(
                isOn: Binding(
                    get: { store.snapshot?.active != nil },
                    set: { paused in
                        Task {
                            if paused { await store.start() } else { await store.end() }
                        }
                    }
                )
            ) {
                HStack(spacing: 10) {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(IronroadStyle.decayText)
                        .frame(width: 30, height: 30)
                        .accessibilityHidden(true)
                    Text("Pause decay")
                        .foregroundStyle(IronroadStyle.cream)
                }
            }
            .tint(IronroadStyle.progress)
            .disabled(store.isSaving)
            .accessibilityIdentifier("phone.settings.decay.toggle")

            if let snapshot = store.snapshot {
                Text(Self.remainingDescription(snapshot))
                    .foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("phone.settings.decay.remaining")

                if let active = snapshot.active {
                    (Text("Paused since ") + Text(active.startedAt, style: .date))
                        .font(.system(size: 11))
                        .foregroundStyle(IronroadStyle.muted)
                        .accessibilityIdentifier("phone.settings.decay.since")

                    if let endsByAllowanceAt = active.endsByAllowanceAt {
                        (Text("Ends automatically ") + Text(endsByAllowanceAt, style: .date))
                            .font(.system(size: 11))
                            .foregroundStyle(IronroadStyle.decayText)
                            .accessibilityIdentifier("phone.settings.decay.ends")
                    }
                }
            }
        } header: {
            Text("Atrophy").font(IronroadStyle.gameFont(size: 17))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(
                    "Pausing stops every skill's decay clock, for injury, illness or a planned deload. Four weeks a year."
                )
                if let error = store.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
            }
        }
        .listRowBackground(IronroadStyle.well)
    }

    private static func remainingDescription(_ snapshot: DecayPauseStatePayload) -> String {
        let days = max(0, Int(snapshot.remainingSeconds / 86_400))
        return days == 1 ? "1 day left this year" : "\(days) days left this year"
    }
}
