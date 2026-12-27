import IronroadCore
import SwiftUI

/// What the Energy page says when another of the player's devices keeps it.
enum EnergyFollowingCopy {
    static func asOf(_ date: Date) -> String {
        "From your other device, \(date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))"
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
