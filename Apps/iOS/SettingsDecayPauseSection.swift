import IronroadCore
import SwiftUI

/// Server-confirmed skill-decay pause. Imports and rewards continue.
struct SettingsDecayPauseSection: View {
    @ObservedObject var store: PhoneDecayPauseStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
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
                SettingsPreferenceLabel(title: "Pause decay",
                                        detail: store.snapshot.map(Self.remainingDescription) ?? "Allowance not yet confirmed",
                                        icon: "pause.circle", detailIdentifier: "phone.settings.decay.remaining")
            }
            .tint(IronroadStyle.phoneBronze)
            .disabled(store.isSaving)
            .accessibilityIdentifier("phone.settings.decay.toggle")

            VStack(alignment: .leading, spacing: 6) {
                if let snapshot = store.snapshot {
                    if let active = snapshot.active {
                        (Text("Paused since ") + Text(active.startedAt, style: .date))
                            .font(.system(size: 11))
                            .foregroundStyle(IronroadStyle.muted)
                            .accessibilityIdentifier("phone.settings.decay.since")

                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let presentation = store.presentation(at: context.date)
                            if let deadline = presentation.deadline {
                                Text(pauseStatus(presentation, deadline: deadline))
                                    .font(.system(size: 11))
                                    .foregroundStyle(IronroadStyle.decayText)
                                    .accessibilityIdentifier("phone.settings.decay.ends")
                            }
                        }
                    }
                }
                DisclosureGroup("About decay pauses") {
                    Text("Pausing stops every skill's decay clock, for injury, illness or a planned deload. Four weeks a year. Workouts and rewards continue.")
                        .padding(.top, 4)
                }
                .tint(IronroadStyle.header)
                if store.isLastKnown {
                    Text("Showing the last known pause. Connect to confirm its status.")
                }
                if let error = store.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
            }
            .padding(.leading, 42)
        }
        .font(IronroadStyle.font(.body))
        .foregroundStyle(IronroadStyle.muted)
        .padding(.horizontal, 14).padding(.vertical, 15)
    }

    private func pauseStatus(_ presentation: DecayPausePresentation, deadline: Date) -> String {
        let date = deadline.formatted(.dateTime.day().month(.wide).hour().minute())
        if !presentation.isClosed { return "Pause protection ended at \(date). Connect to check your allowance." }
        return presentation.isConfirmed ? "Skill decay paused until \(date)." : "Last known pause until \(date)."
    }

    private static func remainingDescription(_ snapshot: DecayPauseStatePayload) -> String {
        let days = max(0, Int(snapshot.remainingSeconds / 86_400))
        return days == 1 ? "1 day left this year" : "\(days) days left this year"
    }
}
