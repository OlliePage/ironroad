import IronroadCore
import SwiftUI

/// The fight inside the map well, band by band as the reference frame has it.
///
/// `session` is where the fight is, decided the moment a card is played. The
/// stage plays that out, and everything else follows the stage: a bar drops when
/// the blow lands on it, not when the card is touched, and nothing on the screen
/// changes early enough to say who is about to win.
struct FightScreen: View {
    let session: FightSession
    let play: (CardID) -> Void
    let setPrayer: (PrayerID, Bool) -> Void
    let endTurn: () -> Void
    let flee: () -> Void

    @State private var reel: FightReel
    @State private var cue: FightPassage.Cue
    /// The fight as it was when a card could last be played: the hand, and what
    /// it is paid for with.
    @State private var dealt: FightSession
    /// The number of the last passage that has been played to its end.
    @State private var played: Int?

    init(
        session: FightSession, play: @escaping (CardID) -> Void, setPrayer: @escaping (PrayerID, Bool) -> Void,
        endTurn: @escaping () -> Void, flee: @escaping () -> Void
    ) {
        self.session = session
        self.play = play
        self.setPrayer = setPrayer
        self.endTurn = endTurn
        self.flee = flee
        let reel = FightReel(opening: session, at: .now)
        _reel = State(initialValue: reel)
        _cue = State(initialValue: reel.passage.cues[0])
        _dealt = State(initialValue: session)
    }

    var body: some View {
        VStack(spacing: 6) {
            FightEnemyPlate(session: dealt, board: cue.board)
            FightStageView(species: session.species, reel: reel, isStill: played == reel.number)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .top) {
                    Text("TURN \(cue.board.turn)")
                        .font(IronroadStyle.gameFont(size: 12))
                        .tracking(1)
                        .foregroundStyle(IronroadStyle.cream)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 3, seed: 7_700)
                        .padding(.top, 4)
                        .accessibilityIdentifier("phone.fight.turn")
                }
                .overlay(alignment: .topLeading) {
                    FightConditions(session: dealt, block: cue.board.block).padding(8)
                }
                .overlay(alignment: .topTrailing) {
                    if let intent = cue.board.intent { FightIntentPanel(panel: intent).padding(6) }
                }
            FightYourPlate(session: dealt, hitPoints: cue.board.hitPoints)
            FightTellLine(text: cue.board.line)
            Group {
                FightHandView(entries: dealt.hand, play: play)
                FightActionRow(session: dealt, endTurn: endTurn, flee: flee)
                FightLoadoutStrip(session: dealt, setPrayer: setPrayer)
            }
            // Not disabled: a hand that turned grey at every blow would flicker.
            .allowsHitTesting(cue.takesPlays)
        }
        .padding(6)
        .onChange(of: session) { _, session in
            reel.take(session, at: .now)
            show(reel.passage.cues[0], of: reel)
        }
        .task(id: reel.number) { await follow(reel) }
        .background(IronroadStyle.background)
        .containerIdentifier("phone.fight.screen")
    }

    private func show(_ next: FightPassage.Cue, of reel: FightReel) {
        cue = next
        if next.takesPlays { dealt = reel.session }
    }

    /// Keeps the plates beside the stage. After a while away it goes straight to
    /// whatever is due by now.
    private func follow(_ reel: FightReel) async {
        for next in reel.passage.cues {
            guard await reached(next.at, of: reel) else { return }
            show(next, of: reel)
        }
        guard await reached(reel.passage.seconds, of: reel) else { return }
        played = reel.number
    }

    /// False once another passage has taken this one's place.
    private func reached(_ time: Double, of reel: FightReel) async -> Bool {
        let wait = reel.began.addingTimeInterval(time).timeIntervalSinceNow
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        return !Task.isCancelled
    }
}

#Preview("Fight") {
    FightScreen(session: .preview(), play: { _ in }, setPrayer: { _, _ in }, endTurn: {}, flee: {})
        .frame(width: 348, height: 675)
}
