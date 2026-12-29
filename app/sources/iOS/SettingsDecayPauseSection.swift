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
                SettingsPreferenceLabel(title: SettingsPage.decay.title,
                                        detail: Self.allowance(store.snapshot),
                                        icon: SettingsPage.decay.symbol, detailIdentifier: "phone.settings.decay.remaining")
            }
            .tint(IronroadStyle.phoneBronze)
            .disabled(store.isSaving)
            .accessibilityIdentifier("phone.settings.decay.toggle")

            VStack(alignment: .leading, spacing: 6) {
                if let snapshot = store.snapshot {
                    if let active = snapshot.active {
                        Self.pausedSince(active.startedAt)
                            .font(.system(size: 11))
                            .foregroundStyle(IronroadStyle.muted)
                            .accessibilityIdentifier("phone.settings.decay.since")

                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let presentation = store.presentation(at: context.date)
                            if let deadline = presentation.deadline {
                                Text(Self.status(presentation, deadline: deadline))
                                    .font(.system(size: 11))
                                    .foregroundStyle(IronroadStyle.decayText)
                                    .accessibilityIdentifier("phone.settings.decay.ends")
                            }
                        }
                    }
                }
                DisclosureGroup(SettingsCopy.aboutDecay) {
                    IronroadStyle.wordsText(SettingsCopy.decayRule, size: IronroadStyle.TypeStyle.body.size)
                        .padding(.top, 4)
                }
                .tint(IronroadStyle.header)
                if store.isLastKnown {
                    Text(SettingsCopy.lastKnownPause)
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

    static func pausedSince(_ start: Date) -> Text { Text("Paused since ") + Text(start, style: .date) }

    static func status(_ presentation: DecayPausePresentation, deadline: Date) -> String {
        let date = deadline.formatted(.dateTime.day().month(.wide).hour().minute())
        if !presentation.isClosed { return "Pause protection ended at \(date). Connect to check your allowance." }
        return presentation.isConfirmed ? "Atrophy paused until \(date)." : "Last known pause until \(date)."
    }

    static func allowance(_ snapshot: DecayPauseStatePayload?) -> String {
        snapshot.map { SettingsCopy.allowance(remainingSeconds: $0.remainingSeconds) } ?? SettingsCopy.allowanceUnknown
    }
}
