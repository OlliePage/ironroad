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
                HStack(spacing: 6) {
                    if let glyph = fleeCue.glyph { Image(systemName: glyph) }
                    Text(fleeCue.text ?? "")
                }
                .font(IronroadStyle.gameFont(size: 15))
                .foregroundStyle(IronroadStyle.colour(for: fleeCue.tone))
                .frame(width: 92, height: 44)
                .contentShape(Rectangle())
                .skillTileSurface(colour: IronroadStyle.frame, seed: 7_501, cornerCut: 7)
            }
            .buttonStyle(.plain)
            .disabled(session.fleeLocked)
            .accessibilityLabel(FightAccessibility.fleeLabel(locked: session.fleeLocked, level: session.fleeLevel))
            .accessibilityHint(session.fleeLocked ? "" : "Rolls to get away; a failed roll ends your turn")
            .accessibilityIdentifier("phone.fight.flee")
        }
    }

    private var fleeCue: StateCue { FightAccessibility.flee(locked: session.fleeLocked, level: session.fleeLevel) }
}
