import IronroadCore
import SwiftUI

/// Mindful minutes from Apple Health, built like `SettingsCardioSection`:
/// a toggle, today's progress on decision 8's curve, the last recorded
/// award, and — only while sleep recovery is on — a note that sleep is
/// excluded (Assumption A3).
struct SettingsPrayerSection: View {
    @ObservedObject var store: PrayerAwardStore
    let settings: ConnectionSettings
    /// Run once the server has deleted something.
    let refresh: () async -> Void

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
                SettingsPreferenceLabel(title: SettingsPage.mindfulness.title, detail: SettingsCopy.mindfulnessDetail,
                                        icon: SettingsPage.mindfulness.symbol)
            }
            .tint(IronroadStyle.phoneBronze)
            .accessibilityIdentifier("phone.settings.prayer.toggle")

            VStack(alignment: .leading, spacing: 6) {
                if store.isEnabled {
                    LabeledContent(SettingsCopy.today) {
                        Text(Self.today(store.todayCreditedMinutes))
                        .foregroundStyle(IronroadStyle.cream)
                    }
                    .accessibilityIdentifier("phone.settings.prayer.today")

                    if let last = store.lastAward {
                        LabeledContent(SettingsCopy.lastRecorded) {
                            Text(Self.award(last))
                            .foregroundStyle(IronroadStyle.cream)
                        }
                        .accessibilityIdentifier("phone.settings.prayer.last")
                    }

                    if HealthKitSleepClient.isRecoveryEnabledInPreferences {
                        Text(SettingsCopy.asleepNotCredited)
                            .font(.system(size: 11))
                            .foregroundStyle(IronroadStyle.muted)
                            .accessibilityIdentifier("phone.settings.prayer.sleep-note")
                    }
                }
                DisclosureGroup(SettingsCopy.howPrayerCounts) {
                    IronroadStyle.wordsText(SettingsCopy.prayerRule, size: IronroadStyle.TypeStyle.body.size)
                        .padding(.top, 4)
                }
                .tint(IronroadStyle.header)
                if let error = store.lastError {
                    Text(error).foregroundStyle(.red)
                }
                DataDeletionControl(.mindfulness, settings: settings, deleted: refresh)
            }
            .padding(.leading, 42)
        }
        .font(IronroadStyle.font(.body))
        .foregroundStyle(IronroadStyle.muted)
        .padding(.horizontal, 14).padding(.vertical, 15)
    }

    static func today(_ credited: Double) -> String {
        "\(minutes(credited)) of \(minutes(dailyCeilingMinutes)) minutes credited"
    }

    static func award(_ last: PrayerAwardRecordedSummary) -> String {
        "\(Skill.prayer.displayName) +\(XPFormat.whole(last.xp)) base XP · \(minutes(last.sessionMinutes)) min"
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
