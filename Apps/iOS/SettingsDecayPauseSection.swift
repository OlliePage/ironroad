import IronroadCore
import SwiftUI

/// Server-confirmed skill-decay pause. Imports and rewards continue.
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
        } header: {
            Text("Atrophy").font(IronroadStyle.gameFont(size: 17))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(
                    "Pausing stops every skill's decay clock, for injury, illness or a planned deload. Four weeks a year. Workouts and rewards continue."
                )
                if store.isLastKnown {
                    Text("Showing the last known pause. Connect to confirm its status.")
                        .foregroundStyle(IronroadStyle.muted)
                }
                if let error = store.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
            }
        }
        .listRowBackground(IronroadStyle.well)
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
