import IronroadCore
import SwiftUI

/// The fight inside the map well, band by band as the reference frame has it.
struct FightScreen: View {
    let session: FightSession
    let play: (CardID) -> Void
    let setPrayer: (PrayerID, Bool) -> Void
    let endTurn: () -> Void
    let flee: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            FightEnemyPlate(session: session)
            FightStageView(session: session)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .top) {
                    Text("TURN \(session.turn)")
                        .font(IronroadStyle.gameFont(size: 12))
                        .tracking(1)
                        .foregroundStyle(IronroadStyle.cream)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 3, seed: 7_700)
                        .padding(.top, 4)
                        .accessibilityLabel("Turn \(session.turn)")
                        .accessibilityIdentifier("phone.fight.turn")
                }
            FightTellLine(text: session.tellLine)
            FightHandView(entries: session.hand, play: play)
            FightActionRow(session: session, endTurn: endTurn, flee: flee)
            FightLoadoutStrip(session: session, setPrayer: setPrayer)
        }
        .padding(6)
        .background(IronroadStyle.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.fight.screen")
    }
}

#Preview("Fight") {
    FightScreen(session: .preview(), play: { _ in }, setPrayer: { _, _ in }, endTurn: {}, flee: {})
        .frame(width: 348, height: 675)
}
