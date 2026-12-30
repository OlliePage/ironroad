import IronroadCore
import SwiftUI

/// What the Energy page says when it is showing a reading it did not take. The
/// reading may be from the player's other device, or from this one before the
/// app was reinstalled, so the words never say which.
enum EnergyFollowingCopy {
    /// Said only when a night is missing. Otherwise the figure is complete, and
    /// where it came from is no use to the player.
    static func nightMissing(asOf date: Date) -> String {
        "\(asOf(date)). Last night's sleep isn't counted yet."
    }

    static func asOf(_ date: Date) -> String {
        "As of \(date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))"
    }

    static func title(_ kind: RecoveryEnergyPastRow.Kind) -> String {
        kind == .carriedOver ? "Carried on from your last reading" : "Updated from your latest reading"
    }

    static func balance(_ row: RecoveryEnergyPastRow) -> String {
        row.balanceBefore.map { "\($0) → \(row.balanceAfter)" } ?? "\(row.balanceAfter)"
    }
}

extension RecoveryEnergyStore {
    /// "Not enabled" and "no sleep data yet" would say too much while the
    /// reading being followed counts the player's real nights.
    private var sleepSpeaksForItself: Bool {
        !sleepCountsElsewhere || (sleepState != .notEnabled && sleepState != .enabledNoData)
    }
    /// Health works, but has shown no night lately.
    var sleepIsMissing: Bool { nightsAreMissing && (sleepState == .active || sleepState == .enabledNoData) }
    var sleepTitle: String {
        if sleepIsMissing { return "No sleep recorded lately" }
        return sleepSpeaksForItself ? sleepState.title : "In your latest reading"
    }
    var sleepDetail: String {
        if sleepIsMissing { return "A standard 8-hour night counts each morning until Apple Health shows your next real one." }
        return sleepSpeaksForItself ? sleepState.detail : "Your latest Energy reading counts real sleep. Each night counts once."
    }
    var sleepSwitchDetail: String {
        if sleepSwitchIsOn { return sleepIsMissing ? sleepTitle : SettingsCopy.sleepOn }
        return sleepCountsElsewhere ? SettingsCopy.sleepElsewhere : SettingsCopy.sleepOff
    }
}

/// Where the list of changes picks up another device's figure. It is not a
/// change the player made, so it carries no sign and no colour.
struct PhoneEnergyCarriedRow: View {
    let row: RecoveryEnergyPastRow

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(EnergyFollowingCopy.title(row.kind))
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Text(row.at.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                    .ironroadText(.label, size: 10)
                    .foregroundStyle(IronroadStyle.muted)
            }
            Spacer(minLength: 4)
            Text(verbatim: EnergyFollowingCopy.balance(row))
                .ironroadText(.label, size: 11)
                .foregroundStyle(IronroadStyle.muted)
        }
        .padding(11)
        .background(IronroadStyle.well)
        .accessibilityIdentifier("phone.energy.history.\(row.id)")
    }
}
