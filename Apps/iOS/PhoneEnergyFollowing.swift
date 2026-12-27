import IronroadCore
import SwiftUI

/// What the Energy page says when another of the player's devices keeps it.
enum EnergyFollowingCopy {
    /// Said only when a night is missing. Otherwise the figure is complete, and
    /// where it came from is no use to the player.
    static func nightMissing(asOf date: Date) -> String {
        "\(asOf(date)). Last night's sleep hasn't arrived yet."
    }

    static func asOf(_ date: Date) -> String {
        "As of \(date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))"
    }

    static func title(_ kind: RecoveryEnergyPastRow.Kind) -> String {
        kind == .carriedOver ? "Carried on from your other device" : "Updated from your other device"
    }

    static func balance(_ row: RecoveryEnergyPastRow) -> String {
        row.balanceBefore.map { "\($0) → \(row.balanceAfter)" } ?? "\(row.balanceAfter)"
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
