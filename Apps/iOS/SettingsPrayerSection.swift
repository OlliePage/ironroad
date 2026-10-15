import IronroadCore
import SwiftUI

/// Mindful minutes from Apple Health, built like `SettingsCardioSection`:
/// a toggle, today's progress on decision 8's curve, the last recorded
/// award, and — only while sleep recovery is on — a note that sleep is
/// excluded (Assumption A3).
struct SettingsPrayerSection: View {
    @ObservedObject var store: PrayerAwardStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(
                isOn: Binding(
                    get: { store.isEnabled },
                    set: { enabled in
                        Task {
                            if enabled {
                                await store.enable()
                            } else {
                                await store.disable()
                            }
                        }
                    }
                )
            ) {
                SettingsPreferenceLabel(title: "Mindfulness from Health", detail: "Apple Health & Prayer XP", icon: "sparkles")
            }
            .tint(IronroadStyle.phoneBronze)
            .accessibilityIdentifier("phone.settings.prayer.toggle")

            VStack(alignment: .leading, spacing: 6) {
                if store.isEnabled {
                    LabeledContent("Today") {
                        Text(
                            "\(Self.minutes(store.todayCreditedMinutes)) of \(Self.minutes(Self.dailyCeilingMinutes)) minutes credited"
                        )
                        .foregroundStyle(IronroadStyle.cream)
                    }
                    .accessibilityIdentifier("phone.settings.prayer.today")

                    if let last = store.lastAward {
                        LabeledContent("Last recorded") {
                            Text(
                                "\(Skill.prayer.displayName) +\(XPFormat.whole(last.xp)) base XP · \(Self.minutes(last.sessionMinutes)) min"
                            )
                            .foregroundStyle(IronroadStyle.cream)
                        }
                        .accessibilityIdentifier("phone.settings.prayer.last")
                    }

                    if HealthKitSleepClient.isRecoveryEnabledInPreferences {
                        Text("Minutes asleep are not credited")
                            .font(.system(size: 11))
                            .foregroundStyle(IronroadStyle.muted)
                            .accessibilityIdentifier("phone.settings.prayer.sleep-note")
                    }
                }
                DisclosureGroup("How Prayer XP is counted") {
                    Text("The first 60 minutes a day count in full, the next 30 at half, nothing beyond 90. The server applies your Prayer level's multiplier.")
                        .padding(.top, 4)
                }
                .tint(IronroadStyle.header)
                if let error = store.lastError {
                    Text(error).foregroundStyle(.red)
                }
            }
            .padding(.leading, 42)
        }
        .font(IronroadStyle.font(.body))
        .foregroundStyle(IronroadStyle.muted)
        .padding(.horizontal, 14).padding(.vertical, 15)
    }

    /// The most minutes a day can ever show as credited: the full-rate cap
    /// plus half of the half-rate minutes (75 under v5).
    private static var dailyCeilingMinutes: Double {
        let constants = ScoringVersion.current.cardio
        return constants.prayerDailyMinuteCap + constants.prayerHalfRateMinutes / 2
    }

    private static func minutes(_ value: Double) -> String {
        "\(Int(value.rounded()))"
    }
}
