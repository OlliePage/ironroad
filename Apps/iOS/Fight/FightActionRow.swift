import SwiftUI

/// End Turn, always; Flee, locked with its level below the escape threshold.
/// The button says FLEE because "run" is a banned display word; the mechanic
/// keeps the name Run.
struct FightActionRow: View {
    let session: FightSession
    let endTurn: () -> Void
    let flee: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: endTurn) {
                Text("END TURN")
                    .font(IronroadStyle.gameFont(size: 18))
                    .tracking(1)
                    .foregroundStyle(IronroadStyle.levelUp)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .contentShape(Rectangle())
                    .skillTileSurface(colour: IronroadStyle.phoneSelectedTile, seed: 7_500, cornerCut: 7)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End turn")
            .accessibilityHint("The enemy makes its move")
            .accessibilityIdentifier("phone.fight.end-turn")

            Button(action: flee) {
                VStack(spacing: 2) {
                    HStack(spacing: 6) {
                        if session.fleeLocked {
                            Image(systemName: "lock.fill")
                            Text("\(session.fleeLevel)")
                        } else {
                            Text("FLEE \(session.fleeChancePercent)%")
                        }
                    }
                    .font(IronroadStyle.gameFont(size: 15))
                    if !session.fleeLocked && session.fleeStaminaCost > 0 {
                        Text(session.canFlee
                             ? "\(session.fleeStaminaCost) Stamina"
                             : "Needs \(session.fleeStaminaCost) Stamina")
                            .font(.system(size: 10))
                    }
                }
                .foregroundStyle(session.canFlee ? IronroadStyle.cream : IronroadStyle.subdued)
                .frame(width: 92, height: 44)
                .contentShape(Rectangle())
                .skillTileSurface(colour: IronroadStyle.frame, seed: 7_501, cornerCut: 7)
            }
            .buttonStyle(.plain)
            .disabled(!session.canFlee)
            .accessibilityLabel(
                session.fleeLocked
                    ? "Flee, locked, needs escape \(session.fleeLevel)"
                    : "Flee, \(session.fleeChancePercent) percent"
            )
            .accessibilityHint(fleeHint)
            .accessibilityIdentifier("phone.fight.flee")
        }
    }

    private var fleeHint: String {
        if session.fleeLocked { return "" }
        if !session.canFlee { return "Needs \(session.fleeStaminaCost) Stamina before you can flee" }
        let cost = session.fleeStaminaCost > 0 ? "Spends \(session.fleeStaminaCost) Stamina. " : ""
        return cost + "Rolls to get away; a failed roll ends your turn"
    }
}
