import IronroadCore
import SwiftUI

/// Mindful minutes from Apple Health, built like `SettingsCardioSection`:
/// a toggle, today's progress on decision 8's curve, the last recorded
/// award, and — only while sleep recovery is on — a note that sleep is
/// excluded (Assumption A3).
struct SettingsPrayerSection: View {
    @ObservedObject var store: PrayerAwardStore

    var body: some View {
        Section {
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
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 22))
                        .foregroundStyle(IronroadStyle.progress)
                        .frame(width: 30, height: 30)
                        .accessibilityHidden(true)
                    Text("Mindful minutes from Health")
                        .foregroundStyle(IronroadStyle.cream)
                }
            }
            .tint(IronroadStyle.progress)
            .accessibilityIdentifier("phone.settings.prayer.toggle")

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
                            "\(Skill.prayer.displayName) +\(Self.xp(last.xp)) base XP · \(Self.minutes(last.sessionMinutes)) min"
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
        } header: {
            Text("Prayer").font(IronroadStyle.gameFont(size: 17))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(
                    "The first 60 minutes a day count in full, the next 30 at half, nothing beyond 90. The server applies your Prayer level's multiplier."
                )
                if let error = store.lastError {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }
        }
        .listRowBackground(IronroadStyle.well)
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

    private static func xp(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value.rounded())) ?? "\(Int(value.rounded()))"
    }
}
