import IronroadCore
import SwiftUI

/// Frame 5 of the approved render, amended on 10 October 2026 (decision 14): the lamp and the
/// gain stay where the reveal drew them, the skill's card shrinks into a small card to the left of
/// the gain, and the headline, the fresh bar and level captions in a 334 pt panel, and the buttons
/// fade in below. Duplicate and small-gain results keep the same layout; only a new level is in
/// gold. A duplicate never played the light, so it appears settled with a plain fade.
struct PhoneLampRitualResult: View {
    let outcome: LampRitualOutcome
    let grade: LampGrade
    /// The bar the reveal's card showed, so the card is identical in the first frame.
    let revealBar: LampRitualBar?
    let safeTop: CGFloat
    let safeBottom: CGFloat
    let railClearance: CGFloat
    let freshBar: LampRitualBar?
    let left: Int?
    let offersRubAnother: Bool
    let session: LampRitualSession
    var pad: LampRitualPadLayout?
    let rubAnother: () -> Void
    let back: () -> Void
    @State private var settledAfterReveal: Bool
    @State private var fadedIn: Bool

    init(outcome: LampRitualOutcome, grade: LampGrade, revealBar: LampRitualBar?, safeTop: CGFloat, safeBottom: CGFloat,
         railClearance: CGFloat, freshBar: LampRitualBar?, left: Int?, offersRubAnother: Bool, session: LampRitualSession,
         pad: LampRitualPadLayout? = nil, rubAnother: @escaping () -> Void, back: @escaping () -> Void) {
        self.outcome = outcome
        self.grade = grade
        self.revealBar = revealBar
        self.safeTop = safeTop
        self.safeBottom = safeBottom
        self.railClearance = railClearance
        self.freshBar = freshBar
        self.left = left
        self.offersRubAnother = offersRubAnother
        self.session = session
        self.pad = pad
        self.rubAnother = rubAnother
        self.back = back
        // Drawn afresh by a change of layout, a settled result does not settle twice.
        _settledAfterReveal = State(initialValue: session.clock.hasSettled)
        _fadedIn = State(initialValue: session.clock.hasSettled)
    }

    private var celebrates: Bool { outcome.crossedLevel && !outcome.duplicate }
    private var fromReveal: Bool { !outcome.duplicate }
    private var settled: Bool { fromReveal ? settledAfterReveal : true }

    var body: some View {
        GeometryReader { proxy in
            let place = pad.map(LampRitualPlacement.pad) ?? .phone(size: proxy.size, safeTop: safeTop)
            let reveal = LampRitualStage.reveal, result = LampRitualStage.result
            let lamp = settled ? place.settledLamp ?? place.at(reveal.lamp.centre) : place.at(reveal.lamp.centre)
            // Fixed-size card, scaled centre: the row's bottom edge on this screen.
            let rowBottom = place.settledCard.y + CGFloat(result.card.height) / 2
            ZStack {
                if pad == nil { PhoneLampRitualPalette.resultShade.opacity(settled ? 1 : 0).ignoresSafeArea() }
                if fromReveal {
                    PhoneLampRitualRewardLight(size: proxy.size, place: place)
                        .opacity(settled ? 0 : 1)
                        .animation(.easeOut(duration: LampRitualStage.lightFade), value: settled)
                }
                ZStack {
                    PhoneLampRitualGlow(color: PhoneLampRitualPalette.resultGlow, radius: 215 * place.lampSize, strength: 0.49)
                        .offset(y: 30 * place.lampSize)
                    PhoneLampRitualGlow(color: PhoneLampRitualPalette.resultCoreGlow, radius: 98 * place.lampSize, strength: 0.33)
                        .offset(y: 6 * place.lampSize)
                }
                .opacity(settled ? 1 : 0)
                .position(lamp)
                PhoneLampRitualLamp(grade: grade, scale: place.lampSize)
                    .scaleEffect(settled ? place.settledLampSize : 1)
                    .position(lamp)
                PhoneLampRitualXPFigure(text: LampRitualCopy.gain(outcome.xp), settled: settled, numericValue: Double(outcome.xp),
                                        scale: settled ? place.settledXPSize : place.size)
                    .position(settled ? place.settledXP : place.xp)
                PhoneLampRitualSkillCard(skill: outcome.skill, levelBefore: outcome.levelBefore, bar: revealBar, settled: settled)
                    .scaleEffect(settled ? place.settledCardSize : place.size)
                    .position(settled ? place.settledCard : place.at(reveal.card.centre))
                    .accessibilityIdentifier("phone.lamp.ritual.result.skill-card")
                resultWords(top: rowBottom + 8)
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                    .opacity(settled ? 1 : 0)
                    .offset(y: settled ? 0 : 8)
                    .animation(.easeOut(duration: 0.35).delay(LampRitualStage.textDelay + 0.25), value: settled)
                    .allowsHitTesting(settled)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .animation(.easeInOut(duration: LampRitualStage.settle), value: settled)
        }
        .ignoresSafeArea(edges: pad == nil ? .all : [])
        .opacity(fromReveal || fadedIn ? 1 : 0)
        .animation(.easeOut(duration: 0.3), value: fadedIn)
        .identifiedBackdrop("phone.lamp.ritual.result")
        .onAppear {
            fadedIn = true
            settledAfterReveal = true
            session.clock.settle()
        }
    }

    @ViewBuilder private func resultWords(top: CGFloat) -> some View {
        if let pad {
            PadLampResultWords(layout: pad, outcome: outcome, celebrates: celebrates, freshBar: freshBar,
                               left: offersRubAnother ? left : nil, rubAnother: rubAnother, back: back)
        } else {
            words(top: top)
        }
    }

    // Everything under the row: the headline, the fresh bar and the buttons.
    private func words(top: CGFloat) -> some View {
        VStack(spacing: 0) {
            if outcome.duplicate {
                Text(LampRitualCopy.earlierRubConfirmed)
                    .font(.subheadline).foregroundStyle(IronroadStyle.muted)
                    .frame(height: 22)
            }
            Text(LampRitualCopy.resultHeadline(skill: outcome.skill, levelBefore: outcome.levelBefore, levelAfter: outcome.levelAfter, duplicate: outcome.duplicate, isRegained: outcome.isRegained))
                .font(IronroadStyle.gameFont(size: 34)).foregroundStyle(celebrates ? IronroadStyle.figure : IronroadStyle.cream)
                .frame(height: 38)
            if let freshBar {
                VStack(alignment: .leading, spacing: 0) {
                    PhoneLampRitualBarView(bar: freshBar, height: 10).padding(.top, 22)
                    HStack {
                        Text(LampRitualCopy.levelCaption(outcome.levelAfter)).foregroundStyle(IronroadStyle.cream)
                        Spacer()
                        if let next = LampRitualCopy.nextLevelCaption(after: outcome.levelAfter) {
                            Text(next).foregroundStyle(IronroadStyle.muted)
                        }
                    }
                    .font(IronroadStyle.gameFont(size: 19)).padding(.top, 14)
                }
                .padding(.horizontal, 19)
                .frame(width: 334, height: 96, alignment: .top)
                .lampRitualPanel()
                .padding(.top, 10)
            }
            if celebrates, !outcome.isRegained {
                Text(PhoneLevelUpSequence.Gain(skill: outcome.skill, before: outcome.levelBefore, after: outcome.levelAfter).congratulations)
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(IronroadStyle.muted)
                    .frame(width: 334).padding(.top, 8)
            }
            Spacer(minLength: 8)
            VStack(spacing: 9) {
                if offersRubAnother, let left {
                    Button(LampRitualCopy.rubAnother(left: left), action: rubAnother)
                        .buttonStyle(PhoneLampRitualPrimaryButtonStyle())
                        .frame(height: 53)
                        .accessibilityIdentifier("phone.lamp.ritual.rub-another")
                }
                Button(LampRitualCopy.backToInventory, action: back)
                    .buttonStyle(PhoneLampRitualSecondaryButtonStyle())
                    .accessibilityIdentifier("phone.lamp.ritual.back")
            }
            .frame(width: 342)
            // Above the stone plate's painted bottom rail, not across it.
            .padding(.bottom, railClearance + safeBottom)
        }
        .padding(.top, top)
    }
}
